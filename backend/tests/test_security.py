"""
test_security.py - Step 10a production lock-down (K2) against a RUNNING server in production mode.

    # server (e.g. the Docker image) started with APP_ENV=production, SUPABASE_URL, FASTAPI_INTERNAL_TOKEN,
    # CORS_ORIGINS=http://localhost:5000
    $env:FASTAPI_INTERNAL_TOKEN = "<same token>"     # read from the environment, never printed
    python tests/test_security.py http://127.0.0.1:8080

Checks: /health open; every other endpoint 401 without a token, with a wrong internal token, a fake JWT and
a JWT signed by a foreign key; 200 with the internal token; 200 with a REAL Supabase user access token
(throwaway user, deleted at the end); rate limits (429 + Retry-After, internal calls not limited);
CORS only for the allowed origin; /docs off.
Uses frontend/.env (SUPABASE_URL + publishable key) for the throwaway user. Costs at most 1 GNews request.
"""
import os
import secrets
import sys
import time
import uuid
from pathlib import Path

import httpx
import jwt
from cryptography.hazmat.primitives.asymmetric import ec

sys.stdout.reconfigure(encoding="utf-8", errors="replace")

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:8080").rstrip("/")
INTERNAL = os.getenv("FASTAPI_INTERNAL_TOKEN", "")
ALLOWED_ORIGIN = os.getenv("CLARIO_ALLOWED_ORIGIN", "http://localhost:5000")
ML_LIMIT = int(os.getenv("RATE_LIMIT_ML_PER_MINUTE", "90"))
NEWS_LIMIT = int(os.getenv("RATE_LIMIT_NEWS_PER_MINUTE", "20"))

ROOT = Path(__file__).resolve().parents[2]
env = {}
for line in (ROOT / "frontend" / ".env").read_text(encoding="utf-8").splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip()
SB_URL, SB_KEY = env["SUPABASE_URL"].rstrip("/"), env["SUPABASE_ANON_KEY"]

results = []
TEXT = {"text": "Government announces a new budget plan for schools and hospitals"}
PROTECTED = [("GET", "/", None), ("GET", "/news", {"max": 1, "analyze": "false"}), ("POST", "/classify", TEXT),
             ("POST", "/clickbait", TEXT), ("POST", "/category", TEXT),
             ("POST", "/explain", {"title": "Budget plan", "url": "https://example.com/a", "level": "beginner"})]


def check(name, ok, info=""):
    results.append(bool(ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f"  ->  {info}" if info else ""))


def send(c, method, path, body=None, headers=None):
    if method == "GET":
        return c.get(BASE + path, params=body, headers=headers)
    return c.post(BASE + path, json=body, headers=headers)


def throwaway_user(c):
    email = f"clario.sec.{uuid.uuid4().hex[:10]}@example.com"
    password = secrets.token_urlsafe(16) + "A1!"
    h = {"apikey": SB_KEY, "Content-Type": "application/json"}
    c.post(f"{SB_URL}/auth/v1/signup", headers=h, json={"email": email, "password": password,
                                                          "data": {"name": "Security Test"}})
    r = c.post(f"{SB_URL}/auth/v1/token?grant_type=password", headers=h, json={"email": email, "password": password})
    return r.json().get("access_token") if r.status_code == 200 else None


def main():
    if len(INTERNAL) < 32:
        print("Set $env:FASTAPI_INTERNAL_TOKEN (same value as the server) first.")
        sys.exit(1)
    internal = {"X-Internal-Token": INTERNAL}
    with httpx.Client(timeout=120) as c:
        r = c.get(BASE + "/health")
        check("GET /health without a token -> 200", r.status_code == 200, f"HTTP {r.status_code}")

        for method, path, body in PROTECTED:
            r = send(c, method, path, body)
            check(f"{method} {path} without a token -> 401", r.status_code == 401
                  and "log in" in r.json().get("detail", ""), f"HTTP {r.status_code}")

        r = send(c, "POST", "/classify", TEXT, {"X-Internal-Token": secrets.token_urlsafe(40)})
        check("wrong internal token -> 401", r.status_code == 401, f"HTTP {r.status_code}")
        r = send(c, "POST", "/classify", TEXT, {"Authorization": "Bearer aaa.bbb.ccc"})
        check("fake JWT -> 401", r.status_code == 401, f"HTTP {r.status_code}")
        r = send(c, "POST", "/classify", TEXT, {"Authorization": f"Bearer {SB_KEY}"})
        check("publishable key as a bearer token -> 401", r.status_code == 401, f"HTTP {r.status_code}")
        foreign = jwt.encode({"sub": str(uuid.uuid4()), "role": "authenticated", "aud": "authenticated",
                              "iss": f"{SB_URL}/auth/v1", "iat": int(time.time()), "exp": int(time.time()) + 600},
                             ec.generate_private_key(ec.SECP256R1()), algorithm="ES256",
                             headers={"kid": "not-a-supabase-key"})
        r = send(c, "POST", "/classify", TEXT, {"Authorization": f"Bearer {foreign}"})
        check("JWT signed by a foreign key (right claims) -> 401", r.status_code == 401, f"HTTP {r.status_code}")

        r = send(c, "POST", "/classify", TEXT, internal)
        check("internal token -> 200 /classify", r.status_code == 200 and "label" in r.json(), f"HTTP {r.status_code}")
        r = send(c, "GET", "/news", {"category": "science", "max": 3, "analyze": "true"}, internal)
        check("internal token -> 200 /news (GNews, analysed)", r.status_code == 200 and r.json()["count"] > 0
              and "analysis" in r.json()["articles"][0], f"HTTP {r.status_code}")
        r = send(c, "GET", "/news", {"category": "science", "max": 3, "provider": "newsapi"}, internal)
        check("NewsAPI disabled in production -> 502 friendly message", r.status_code == 502
              and "newsapi" not in r.text.lower(), f"HTTP {r.status_code} {r.json().get('detail')}")

        token = throwaway_user(c)
        check("throwaway Supabase user logged in", bool(token))
        user = {"Authorization": f"Bearer {token}"}
        if token:
            for method, path, body in PROTECTED[2:5]:
                r = send(c, method, path, body, user)
                check(f"real user token -> 200 {path}", r.status_code == 200, f"HTTP {r.status_code}")
            r = send(c, "GET", "/news", {"category": "science", "max": 3}, user)
            check("real user token -> 200 /news", r.status_code == 200, f"HTTP {r.status_code}")

            # rate limits (the 4 calls above already count)
            codes = [send(c, "POST", "/clickbait", TEXT, user).status_code for _ in range(ML_LIMIT)]
            last = send(c, "POST", "/clickbait", TEXT, user)
            check(f"rate limit: ML endpoints {ML_LIMIT}/min per user -> 429 + Retry-After",
                  429 in codes and last.status_code == 429 and last.headers.get("retry-after")
                  and "wait" in last.json().get("detail", ""), f"first 429 after {codes.index(429) + 3 if 429 in codes else '-'} calls")
            codes = [send(c, "GET", "/news", {"category": "science", "max": 3}, user).status_code
                     for _ in range(NEWS_LIMIT)]
            check(f"rate limit: /news {NEWS_LIMIT}/min per user -> 429", 429 in codes,
                  f"first 429 after {codes.index(429) + 1 if 429 in codes else '-'} more calls")
            codes = [send(c, "POST", "/clickbait", TEXT, internal).status_code for _ in range(ML_LIMIT + 5)]
            check("rate limit: internal token is not limited", set(codes) == {200}, f"codes={sorted(set(codes))}")
            # clean up: delete the throwaway user
            r = c.post(f"{SB_URL}/functions/v1/delete-account", json={"confirm": True},
                       headers={"apikey": SB_KEY, "Authorization": f"Bearer {token}"})
            check("throwaway user deleted", r.status_code == 200, f"HTTP {r.status_code}")

        pre = {"Access-Control-Request-Method": "POST", "Access-Control-Request-Headers": "authorization,content-type"}
        r = c.options(BASE + "/classify", headers={**pre, "Origin": ALLOWED_ORIGIN})
        check("CORS: the app's web origin is allowed", r.status_code == 200
              and r.headers.get("access-control-allow-origin") == ALLOWED_ORIGIN, f"HTTP {r.status_code}")
        r = c.options(BASE + "/classify", headers={**pre, "Origin": "https://evil.example"})
        check("CORS: another origin is refused", r.headers.get("access-control-allow-origin") is None,
              f"HTTP {r.status_code}")
        for path in ("/docs", "/openapi.json"):
            r = c.get(BASE + path, headers=internal)
            check(f"{path} is off in production -> 404", r.status_code == 404, f"HTTP {r.status_code}")

    passed = sum(results)
    print(f"\n{passed}/{len(results)} checks passed" + ("  - ALL GOOD" if passed == len(results) else "  - FIX NEEDED"))
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
