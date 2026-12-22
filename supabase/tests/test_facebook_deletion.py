"""
Tests for the facebook-data-deletion Edge Function (Meta's Data Deletion Callback).

Run from the project root:
    # PowerShell (this terminal only, never saved in a file):
    $env:FACEBOOK_APP_SECRET = "<your Meta app secret>"
    python supabase/tests/test_facebook_deletion.py

Without FACEBOOK_APP_SECRET only the checks that need no valid signature run.
The secret is read from the environment only and is never printed.
Uses a random Facebook user id that belongs to nobody, so no real account is deleted.
"""
import base64
import hashlib
import hmac
import json
import os
import secrets
import sys
from pathlib import Path

import httpx

ROOT = Path(__file__).resolve().parents[2]
env = {}
for line in (ROOT / "frontend" / ".env").read_text(encoding="utf-8").splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip()

URL = env["SUPABASE_URL"].rstrip("/")
FN = f"{URL}/functions/v1/facebook-data-deletion"
SECRET = os.environ.get("FACEBOOK_APP_SECRET", "")

results = []


def check(name, ok, info=""):
    results.append(bool(ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f"  ->  {info}" if info else ""))


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def signed_request(payload: dict, secret: str) -> str:
    """Same algorithm as Facebook: base64url(HMAC-SHA256(secret, encoded_payload)) + '.' + encoded_payload."""
    encoded = b64url(json.dumps(payload, separators=(",", ":")).encode())
    sig = hmac.new(secret.encode(), encoded.encode(), hashlib.sha256).digest()
    return f"{b64url(sig)}.{encoded}"


def post(client, data=None, headers=None, **kw):
    # Exactly like Facebook: no Supabase key, no Authorization header.
    r = client.post(FN, headers=headers or {}, data=data, **kw)
    try:
        return r.status_code, r.json()
    except ValueError:
        return r.status_code, {"raw": r.text[:100]}


def main():
    fake_fb_user = str(10**15 + secrets.randbelow(10**15))  # nobody has this id
    payload = {"algorithm": "HMAC-SHA256", "issued_at": 1700000000, "user_id": fake_fb_user}

    with httpx.Client(timeout=60) as c:
        # ---------------- input that never has a valid signature
        s, d = post(c, {})
        check("missing signed_request -> 400", s == 400, f"HTTP {s} {d.get('error', '')}")
        s, d = post(c, {"signed_request": "not-a-signed-request"})
        check("garbage signed_request -> 400", s == 400, f"HTTP {s}")
        s, d = post(c, {"signed_request": signed_request(payload, "wrong-secret-" + secrets.token_hex(8))})
        check("bad signature (wrong secret) -> 400", s == 400, f"HTTP {s} {d.get('error', '')}")
        s, d = post(c, content=b'{"signed_request": "x.y"}', headers={"Content-Type": "application/json"})
        check("JSON body instead of a form -> 400", s == 400, f"HTTP {s}")

        r = c.get(FN, params={"code": "0" * 32})
        check("status: unknown code -> 404", r.status_code == 404, f"HTTP {r.status_code}")
        r = c.get(FN, params={"code": "../../etc"})
        check("status: invalid code -> 400", r.status_code == 400, f"HTTP {r.status_code}")
        r = c.put(FN)
        check("PUT -> 405", r.status_code == 405, f"HTTP {r.status_code}")

        if not SECRET:
            print("\nFACEBOOK_APP_SECRET is not set in this terminal - skipping the valid-signature checks.")
        else:
            # ---------------- valid signature
            s, d = post(c, {"signed_request": signed_request(payload, SECRET)})
            code = d.get("confirmation_code", "")
            check("valid signature, unknown user -> 200 with url + confirmation_code",
                  s == 200 and len(code) == 32 and d.get("url", "").endswith(f"?code={code}"),
                  f"HTTP {s} {d.get('error', '')}")
            if code:
                r = c.get(d["url"])
                body = r.json() if r.status_code == 200 else {}
                check("status URL -> { status: deleted }", body.get("status") == "deleted",
                      f"HTTP {r.status_code} {body}")

            bad_alg = {**payload, "algorithm": "HMAC-SHA1"}
            s, d = post(c, {"signed_request": signed_request(bad_alg, SECRET)})
            check("valid signature but algorithm not HMAC-SHA256 -> 400", s == 400, f"HTTP {s}")

            good = signed_request(payload, SECRET)
            sig, enc = good.split(".")
            other = b64url(json.dumps({**payload, "user_id": "1"}, separators=(",", ":")).encode())
            s, d = post(c, {"signed_request": f"{sig}.{other}"})
            check("signature of another payload (tampered user_id) -> 400", s == 400, f"HTTP {s}")

            s, d = post(c, {"signed_request": signed_request({k: v for k, v in payload.items() if k != "user_id"},
                                                             SECRET)})
            check("valid signature without user_id -> 400", s == 400, f"HTTP {s}")

    passed = sum(results)
    print(f"\n{passed}/{len(results)} checks passed" + ("  - ALL GOOD" if passed == len(results) else "  - FIX NEEDED"))
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
