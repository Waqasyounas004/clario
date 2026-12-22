"""
Production lock-down (K2): authentication + simple rate limits. Both are OFF locally (development)
and ON with APP_ENV=production (see core/config.py), so nothing changes while developing.

Authentication - every endpoint except /health accepts EITHER:
  * X-Internal-Token: <FASTAPI_INTERNAL_TOKEN>   (Edge Functions, the scheduled fetch-news job)
  * Authorization: Bearer <Supabase user access token>
    Verified locally with the project's PUBLIC signing keys (JWKS at /auth/v1/.well-known/jwks.json),
    which is what Supabase recommends for the new asymmetric JWT signing keys: signature (ES256/RS256),
    exp, iss = <SUPABASE_URL>/auth/v1, aud = "authenticated", role = "authenticated".
    No secret is needed on the server for this, and no network call per request (keys are cached).

Rate limits (per user id, or per client IP when there is no user; internal calls are not limited):
  /classify, /clickbait, /category  RATE_LIMIT_ML_PER_MINUTE   (default 90 / minute; one feed = 30 calls)
  /news                             RATE_LIMIT_NEWS_PER_MINUTE (default 20 / minute)
In-memory sliding window per server instance (enough for one small instance; see AUDIT.md Step 10a).
"""
import hmac
import logging
import threading
import time
from collections import defaultdict, deque

import jwt
from fastapi import HTTPException, Request

from . import config

log = logging.getLogger("clario.security")

INTERNAL_HEADER = "x-internal-token"
OPEN_PATHS = {"/health"}
ALGORITHMS = ["ES256", "RS256"]

JWKS_MAX_AGE_S = 600       # keys are re-read every 10 minutes (key rotation)
JWKS_MIN_REFRESH_S = 60    # an unknown key id triggers at most one re-read per minute (no request amplification)

_keys: dict = {}           # kid -> public key
_keys_loaded = 0.0
_jwks_lock = threading.Lock()


def _load_keys():
    global _keys, _keys_loaded
    jwk_set = jwt.PyJWKClient(f"{config.SUPABASE_URL}/auth/v1/.well-known/jwks.json", cache_keys=False,
                              cache_jwk_set=False, timeout=10).get_jwk_set()
    _keys = {k.key_id: k.key for k in jwk_set.keys if k.key_id and k.public_key_use in (None, "sig")}
    _keys_loaded = time.monotonic()


def _signing_key(token: str):
    kid = jwt.get_unverified_header(token).get("kid")
    if not kid:
        raise jwt.InvalidTokenError("no kid")
    with _jwks_lock:
        age = time.monotonic() - _keys_loaded
        if age > JWKS_MAX_AGE_S or (kid not in _keys and age > JWKS_MIN_REFRESH_S):
            _load_keys()
        key = _keys.get(kid)
    if key is None:
        raise jwt.InvalidTokenError("unknown kid")
    return key


def _unauthorized():
    # Same text as core/errors.py; the app maps any 401 to its "session expired" handling.
    return HTTPException(status_code=401, detail="Your session has expired. Please log in again.",
                         headers={"WWW-Authenticate": "Bearer"})


def verify_user_token(token: str) -> dict:
    """Claims of a valid Supabase user access token, else HTTP 401. Never logs the token."""
    if not config.SUPABASE_URL:
        raise _unauthorized()
    try:
        key = _signing_key(token)
        claims = jwt.decode(token, key, algorithms=ALGORITHMS, audience="authenticated",
                            issuer=f"{config.SUPABASE_URL}/auth/v1",
                            options={"require": ["exp", "iat", "sub", "iss", "aud"]}, leeway=30)
    except jwt.PyJWKClientConnectionError:
        log.error("Could not load the Supabase JWKS")
        raise HTTPException(status_code=503, detail="Sign-in check is not available right now. Please try again.")
    except (jwt.PyJWTError, ValueError) as e:
        log.info("Rejected user token: %s", type(e).__name__)
        raise _unauthorized()
    if claims.get("role") != "authenticated":
        raise _unauthorized()
    return claims


def _internal_ok(request: Request) -> bool:
    given = request.headers.get(INTERNAL_HEADER, "")
    expected = config.FASTAPI_INTERNAL_TOKEN
    return bool(given and expected) and hmac.compare_digest(given.encode(), expected.encode())


def client_ip(request: Request) -> str:
    # Behind Cloud Run / Render / Railway the first X-Forwarded-For entry is the real client.
    fwd = request.headers.get("x-forwarded-for", "")
    return fwd.split(",")[0].strip() if fwd else (request.client.host if request.client else "unknown")


async def require_auth(request: Request):
    """App-wide dependency. Sets request.state.caller = 'internal' | 'user:<id>' | 'ip:<addr>'."""
    request.state.caller = f"ip:{client_ip(request)}"
    if request.url.path in OPEN_PATHS:
        return
    if _internal_ok(request):
        request.state.caller = "internal"
        return
    auth = request.headers.get("authorization", "")
    has_bearer = auth[:7].lower() == "bearer " and auth[7:].strip()
    if not config.REQUIRE_AUTH:
        # Development: no token needed; a valid one still identifies the user for rate limits.
        if has_bearer and config.SUPABASE_URL:
            try:
                request.state.caller = f"user:{verify_user_token(auth[7:].strip())['sub']}"
            except HTTPException:
                pass
        return
    if not has_bearer:
        raise _unauthorized()
    request.state.caller = f"user:{verify_user_token(auth[7:].strip())['sub']}"


# ---------------------------------------------------------------- rate limits
LIMITED = {"/classify": "ml", "/clickbait": "ml", "/category": "ml", "/news": "news"}
WINDOW_S = 60.0
_hits: dict = defaultdict(deque)
_hits_lock = threading.Lock()


def _limit_for(group: str) -> int:
    return config.RATE_LIMIT_ML_PER_MINUTE if group == "ml" else config.RATE_LIMIT_NEWS_PER_MINUTE


async def rate_limit(request: Request):
    """App-wide dependency, runs after require_auth."""
    group = LIMITED.get(request.url.path)
    caller = getattr(request.state, "caller", None) or f"ip:{client_ip(request)}"
    if not config.RATE_LIMIT or group is None or caller == "internal":
        return
    now = time.monotonic()
    limit = _limit_for(group)
    with _hits_lock:
        q = _hits[(caller, group)]
        while q and now - q[0] > WINDOW_S:
            q.popleft()
        if len(q) >= limit:
            retry = max(1, int(WINDOW_S - (now - q[0])) + 1)
            raise HTTPException(status_code=429, headers={"Retry-After": str(retry)},
                                detail="Too many requests. Please wait a minute and try again.")
        q.append(now)
        if len(_hits) > 50_000:  # forget idle callers so memory stays small
            for k in [k for k, v in _hits.items() if not v or now - v[-1] > WINDOW_S]:
                del _hits[k]
