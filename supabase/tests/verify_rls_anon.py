"""
Verify that an ANONYMOUS user (publishable key, not logged in) cannot read or write
any Clario table or the avatars bucket.

Run from the project root (uses frontend/.env - only the public URL + publishable key):
    python supabase/tests/verify_rls_anon.py

Keys and the project URL are never printed.
"""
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
KEY = env["SUPABASE_ANON_KEY"]
H = {"apikey": KEY, "Authorization": f"Bearer {KEY}", "Content-Type": "application/json"}

# table -> (row to insert, filter column, column to update)
TABLES = {
    "profiles": ({"name": "hacker"}, "id", {"name": "hacker"}),
    "article_explanations": ({"article_url": "https://x.test", "level": "beginner", "payload": {}}, "id",
                             {"model": "hacked"}),
    "bookmarks": ({"article_url": "https://x.test", "title": "t"}, "id", {"title": "hacked"}),
    "comments": ({"article_url": "https://x.test", "body": "hi"}, "id", {"status": "approved"}),
    "ai_usage": ({"kind": "chat", "count": 1}, "user_id", {"count": 999}),
    "data_deletion_requests": ({"confirmation_code": "a" * 32}, "confirmation_code", {"status": "deleted"}),
    "news_search_cache": ({"query_key": "search:hack", "articles": []}, "query_key", {"articles": []}),
    "article_texts": ({"article_url": "https://x.test", "text": "hacked"}, "article_url", {"text": "hacked"}),
    "comment_reports": ({"comment_id": 1}, "id", {"reason": "hacked"}),
}

results = []


def record(name, blocked, info):
    results.append(blocked)
    print(f"[{'PASS' if blocked else 'FAIL'}] {name:45} {info}")


with httpx.Client(timeout=20) as c:
    for table, (row, key, change) in TABLES.items():
        # READ: must be refused, or return no rows
        r = c.get(f"{URL}/rest/v1/{table}?select=*&limit=5", headers=H)
        rows = r.json() if r.status_code == 200 else None
        record(f"anon SELECT {table}", r.status_code in (401, 403) or rows == [],
               f"HTTP {r.status_code} {'(0 rows)' if rows == [] else (r.json().get('code', '') if r.status_code != 200 else rows)}")

        # INSERT: must be refused
        r = c.post(f"{URL}/rest/v1/{table}", headers={**H, "Prefer": "return=minimal"}, json=row)
        record(f"anon INSERT {table}", r.status_code in (401, 403),
               f"HTTP {r.status_code} {r.json().get('code', '') if r.content else ''}")

        # UPDATE / DELETE: must be refused or affect nothing
        r = c.patch(f"{URL}/rest/v1/{table}?{key}=not.is.null", headers={**H, "Prefer": "return=representation"},
                    json=change)
        ok = r.status_code in (401, 403) or (r.status_code == 200 and r.json() == [])
        record(f"anon UPDATE {table}", ok, f"HTTP {r.status_code}")
        r = c.delete(f"{URL}/rest/v1/{table}?{key}=not.is.null", headers={**H, "Prefer": "return=representation"})
        ok = r.status_code in (401, 403) or (r.status_code == 200 and r.json() == [])
        record(f"anon DELETE {table}", ok, f"HTTP {r.status_code}")

    # RPC: the usage functions are for the service role only
    for fn, args in [("increment_ai_usage", {"p_user": "00000000-0000-0000-0000-000000000000",
                                             "p_kind": "chat", "p_limit": 1000}),
                     ("refund_ai_usage", {"p_user": "00000000-0000-0000-0000-000000000000", "p_kind": "chat"}),
                     ("find_user_by_identity", {"p_provider": "facebook", "p_provider_id": "1"}),
                     # Step 9: commenter names are for logged-in users only
                     ("get_comment_authors", {"p_user_ids": ["00000000-0000-0000-0000-000000000000"]})]:
        r = c.post(f"{URL}/rest/v1/rpc/{fn}", headers=H, json=args)
        body = r.json() if r.content else None
        record(f"anon RPC {fn}", r.status_code in (401, 403, 404) or body == [],
               f"HTTP {r.status_code} {body.get('code', '') if isinstance(body, dict) else body}")

    # moderate-comment webhook: no secret -> 401 (also with the publishable key as bearer)
    r = c.post(f"{URL}/functions/v1/moderate-comment", headers=H, json={"type": "INSERT", "record": {"id": 1}})
    record("anon POST moderate-comment (no secret)", r.status_code == 401, f"HTTP {r.status_code}")

    # STORAGE: upload and list in the private avatars bucket must be refused
    r = c.post(f"{URL}/storage/v1/object/avatars/someone/avatar.png",
               headers={"apikey": KEY, "Authorization": f"Bearer {KEY}", "Content-Type": "image/png"},
               content=b"\x89PNG\r\n\x1a\n")
    denied = r.status_code >= 400 and ("row-level security" in r.text or r.status_code in (401, 403))
    record("anon UPLOAD avatars/someone/avatar.png", denied, f"HTTP {r.status_code} (RLS)" if denied else r.text[:100])
    r = c.post(f"{URL}/storage/v1/object/list/avatars", headers=H, json={"prefix": "", "limit": 10})
    listed = r.json() if r.status_code == 200 else None
    record("anon LIST avatars", r.status_code >= 400 or listed == [], f"HTTP {r.status_code} {listed if listed == [] else ''}")

    # The bucket must exist and be private (public URL must not work)
    r = c.get(f"{URL}/storage/v1/object/public/avatars/someone/avatar.png")
    record("avatars bucket is not public", r.status_code >= 400, f"HTTP {r.status_code}")

passed = sum(results)
print(f"\n{passed}/{len(results)} checks passed" + ("  - anonymous access is blocked" if passed == len(results) else "  - FIX NEEDED"))
sys.exit(0 if passed == len(results) else 1)
