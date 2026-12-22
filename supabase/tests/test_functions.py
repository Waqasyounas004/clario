"""
End-to-end tests for the Clario Edge Functions (explain-article, chat, delete-account).

Run from the project root (needs internet; the FastAPI backend is optional):
    python supabase/tests/test_functions.py

What it does:
  1. signs up a throwaway test user (email confirmation is off) and logs in
  2. calls every function without a token -> 401, and with invalid input -> 400
  3. explain-article twice for the same url + level -> the second answer is cached: true
     3b. Step 8: tldr + prompt_version + quality; the OTHER two levels are cached in the background,
         and the background work counts as ONE extra use (read-only query via the Supabase CLI)
  4. chat once -> a reply; 4b. chat RAG: news question -> sources, cache hit, GNews failure path,
     non-news question, article chat answers from the full text (not only the title)
  4c. Step 9 comments: post, author names (get_comment_authors), delete own, cannot delete others,
      moderation_reason hidden, webhook secret, spam rule, clean comment approved, 3 reports -> flagged,
      30/day limit (3 more throwaway users act as other readers / reporters)
  5. delete-account for the test users -> deleted: true, logging in again fails, comments + reports gone

Uses only the public URL + publishable key from frontend/.env. Keys and tokens are never printed.
Note: step 3 uses a unique test URL, so one row stays in article_explanations (harmless cache row).
"""
import json
import secrets
import subprocess
import sys
import time
import uuid
from pathlib import Path

import httpx

sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # cp1252 consoles: never crash on printed text

ROOT = Path(__file__).resolve().parents[2]
env = {}
for line in (ROOT / "frontend" / ".env").read_text(encoding="utf-8").splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip()

URL = env["SUPABASE_URL"].rstrip("/")
KEY = env["SUPABASE_ANON_KEY"]
FN = f"{URL}/functions/v1"
BACKEND = "http://127.0.0.1:8000"

PROMPT_VERSION = json.loads((ROOT / "supabase" / "functions" / "_shared" / "explain_prompts.json")
                            .read_text(encoding="utf-8"))["version"]

results = []


class CliMissing(Exception):
    """A precondition is missing (CLI not installed, not logged in, project not linked) -> SKIP."""


class CliError(Exception):
    """The CLI ran but failed -> FAIL with this message."""


# Phrases the Supabase CLI / npx / the shell print when a precondition is missing.
_PRECONDITION = ("access token not provided", "supabase login", "cannot find project ref", "supabase link",
                 "not linked", "is not recognized", "command not found", "enoent")


def run_cli(cmd, timeout=180):
    """Runs a Supabase CLI command. UTF-8 with replacement, so odd bytes (npx spinners, prompts) never crash
    the reader; stdin closed so npx can never wait for an answer. Returns stdout. Output is never printed
    in full (only the last lines of an error, and only for queries / secret names - never secret values)."""
    try:
        p = subprocess.run(cmd, shell=True, cwd=ROOT, capture_output=True, encoding="utf-8", errors="replace",
                           stdin=subprocess.DEVNULL, timeout=timeout)
    except subprocess.TimeoutExpired:
        raise CliError(f"timed out after {timeout}s: {cmd.split(' --')[0]}")
    if p.returncode != 0:
        msg = ""
        try:  # the CLI reports errors as JSON on stdout: {"_tag": "Error", "error": {"code", "message"}}
            err = json.loads(p.stdout[p.stdout.index("{"):])["error"]
            msg = f"{err.get('code', '')}: {err.get('message', '')}"
        except (ValueError, KeyError, TypeError):
            lines = [x.strip() for x in f"{p.stdout}\n{p.stderr}".splitlines()
                     if x.strip() and not x.startswith("Target:")]
            msg = " | ".join(lines[-3:])
        msg = " ".join(msg.split())[:300] or f"exit code {p.returncode}, no output"
        if any(h in msg.lower() for h in _PRECONDITION):
            raise CliMissing(msg)
        raise CliError(f"exit {p.returncode}: {msg}")
    return p.stdout


def db_number(sql):
    """One number (column n) from a read-only query with the Supabase CLI. Raises CliMissing / CliError."""
    out = run_cli(f'npx supabase db query --remote --read-only "{sql}"')
    try:
        return int(json.loads(out[out.index("{"):])["rows"][0]["n"])
    except (ValueError, KeyError, IndexError, TypeError) as e:
        raise CliError(f"unexpected query output ({type(e).__name__}): {out[:150]!r}")


def db_value(label, sql):
    """db_number for a check: SKIP when a precondition is missing, FAIL with the error otherwise. None if not run."""
    try:
        return db_number(sql)
    except CliMissing as e:
        print(f"[SKIP] {label}  ->  {e}")
    except CliError as e:
        check(label, False, f"error: {e}")
    return None


def is_uuid(v):
    return isinstance(v, str) and len(v) == 36 and all(ch in "0123456789abcdef-" for ch in v)


def explain_uses_today(uid, label):
    """Today's explain count for the user, or None (SKIP / FAIL already reported)."""
    if not is_uuid(uid):
        check(label, False, "no valid user id")
        return None
    return db_value(label, f"select coalesce(sum(count), 0) as n from public.ai_usage "
                           f"where user_id = '{uid}' and kind = 'explain' and day = current_date")


def new_user(c, name):
    """Signs up + logs in a throwaway user. Returns (uid, token, email, password) or None."""
    email = f"clario.test.{uuid.uuid4().hex[:10]}@example.com"
    password = secrets.token_urlsafe(16) + "A1!"
    h = {"apikey": KEY, "Content-Type": "application/json"}
    c.post(f"{URL}/auth/v1/signup", headers=h, json={"email": email, "password": password, "data": {"name": name}})
    r = c.post(f"{URL}/auth/v1/token?grant_type=password", headers=h, json={"email": email, "password": password})
    if r.status_code != 200:
        return None
    return r.json()["user"]["id"], r.json()["access_token"], email, password


def rest_headers(token):
    return {"apikey": KEY, "Authorization": f"Bearer {token}", "Content-Type": "application/json",
            "Prefer": "return=representation"}


def test_mode_enabled():
    """True when the function secret CLARIO_TEST_MODE exists (names only, never values)."""
    try:
        return "CLARIO_TEST_MODE" in run_cli("npx supabase secrets list --remote")
    except Exception:
        return False


def moderation_configured():
    """True when the webhook secret exists as a function secret AND in Vault. Checks names only: values and
    digests are never read into the output. Missing secret / CLI -> SKIP; CLI error -> FAIL."""
    label = "moderation: webhook secret configured (function secret + Vault)"
    try:
        names = run_cli("npx supabase secrets list --remote")
        in_fn = "MODERATION_WEBHOOK_SECRET" in names
        in_vault = db_number("select count(*) as n from vault.secrets where name = 'moderation_webhook_secret'") > 0
    except CliMissing as e:
        print(f"[SKIP] moderation checks  ->  {e}")
        return False
    except CliError as e:
        check(label, False, f"error: {e}")
        return False
    print(f"        function secret MODERATION_WEBHOOK_SECRET: {'present' if in_fn else 'MISSING'}; "
          f"Vault secret moderation_webhook_secret: {'present' if in_vault else 'MISSING'}")
    if not (in_fn and in_vault):
        print("[SKIP] moderation checks  ->  set MODERATION_WEBHOOK_SECRET (function secret + Vault) first")
        return False
    return True


def profile_section(c, uid, token, other):
    """Step 12 checks: bookmarks (own rows only), avatar upload (own folder only, 2 MB, public read), profile update."""
    rest = rest_headers(token)
    art = {"article_url": f"https://example.com/clario-bm-{uuid.uuid4().hex[:8]}", "title": "Bookmark test",
           "source": "Example"}
    ins = {**rest, "Prefer": "resolution=ignore-duplicates,return=minimal"}
    r1 = c.post(f"{URL}/rest/v1/bookmarks?on_conflict=user_id,article_url", headers=ins, json=art)
    r2 = c.post(f"{URL}/rest/v1/bookmarks?on_conflict=user_id,article_url", headers=ins, json=art)
    rows = c.get(f"{URL}/rest/v1/bookmarks?select=article_url,title&article_url=eq.{art['article_url']}", headers=rest).json()
    check("profile: save bookmark (twice = no error), listed once",
          r1.status_code in (200, 201) and r2.status_code in (200, 201) and len(rows) == 1,
          f"HTTP {r1.status_code}/{r2.status_code} rows={len(rows)}")
    if other:
        seen = c.get(f"{URL}/rest/v1/bookmarks?select=article_url&article_url=eq.{art['article_url']}",
                     headers=rest_headers(other[1])).json()
        check("profile: another user cannot see my bookmarks", seen == [], f"rows={len(seen)}")
    c.delete(f"{URL}/rest/v1/bookmarks?article_url=eq.{art['article_url']}&user_id=eq.{uid}", headers=rest)
    rows = c.get(f"{URL}/rest/v1/bookmarks?select=article_url&article_url=eq.{art['article_url']}", headers=rest).json()
    check("profile: remove bookmark", rows == [], f"rows={len(rows)}")

    png = bytes.fromhex("89504e470d0a1a0a0000000d49484452000000010000000108060000001f15c489"
                        "0000000d49444154789c6360000002000154a24f5d0000000049454e44ae426082")
    sh = {"apikey": KEY, "Authorization": f"Bearer {token}", "Content-Type": "image/png", "x-upsert": "true"}
    r = c.post(f"{URL}/storage/v1/object/avatars/{uid}/avatar.png", headers=sh, content=png)
    check("profile: upload photo to own folder", r.status_code == 200, f"HTTP {r.status_code}")
    pub = c.get(f"{URL}/storage/v1/object/public/avatars/{uid}/avatar.png")
    check("profile: photo is publicly readable (commenters see it)", pub.status_code == 200 and pub.content == png,
          f"HTTP {pub.status_code}")
    if other:
        r = c.post(f"{URL}/storage/v1/object/avatars/{other[0]}/avatar.png", headers=sh, content=png)
        check("profile: upload into another user's folder -> refused", r.status_code >= 400, f"HTTP {r.status_code}")
    r = c.post(f"{URL}/storage/v1/object/avatars/{uid}/big.png", headers=sh, content=png + bytes(2 * 1024 * 1024))
    check("profile: photo over 2 MB -> refused", r.status_code >= 400, f"HTTP {r.status_code}")
    r = c.post(f"{URL}/storage/v1/object/avatars/{uid}/x.gif", headers={**sh, "Content-Type": "image/gif"}, content=b"GIF89a")
    check("profile: GIF -> refused (jpg / png / webp only)", r.status_code >= 400, f"HTTP {r.status_code}")

    url = f"{URL}/storage/v1/object/public/avatars/{uid}/avatar.png?v=1"
    r = c.patch(f"{URL}/rest/v1/profiles?id=eq.{uid}", headers=rest,
                json={"name": "Renamed Tester", "avatar_url": url, "country": "pk", "preferred_level": "expert"})
    row = (r.json() or [{}])[0] if r.status_code == 200 else {}
    check("profile: update name, photo URL, country, level",
          r.status_code == 200 and row.get("name") == "Renamed Tester" and row.get("country") == "pk"
          and row.get("preferred_level") == "expert", f"HTTP {r.status_code}")


def comments_section(c, uid, token):
    """Step 9 checks. Returns the extra users (to delete at the end)."""
    a_rest = rest_headers(token)
    others = [new_user(c, n) for n in ("Reader Bee", "Reader Cee", "Reader Dee")]
    if not all(others):
        check("comments: 3 extra throwaway users", False)
        return [o for o in others if o]
    (b_uid, b_tok, *_), (c_uid, c_tok, *_), (d_uid, d_tok, *_) = others
    b_rest, c_rest, d_rest = rest_headers(b_tok), rest_headers(c_tok), rest_headers(d_tok)
    page = f"https://example.com/clario-comments-{uuid.uuid4().hex[:8]}"
    cols = "id,user_id,article_url,body,status,created_at"

    def post(h, body):
        r = c.post(f"{URL}/rest/v1/comments", headers=h, params={"select": cols},
                   json={"article_url": page, "body": body})
        return r.status_code, (r.json()[0] if r.status_code == 201 else r.json())

    def status_of(h, cid):
        r = c.get(f"{URL}/rest/v1/comments", headers=h, params={"select": "status", "id": f"eq.{cid}"})
        return (r.json() or [{}])[0].get("status") if r.status_code == 200 else None

    def wait_status(h, cid, want, seconds=30):
        st = None
        for _ in range(seconds // 3):
            st = status_of(h, cid)
            if st == want:
                break
            time.sleep(3)
        return st

    # post + read with the author's name
    s, mine = post(a_rest, "Clear explanation, thanks for sharing this report.")
    check("comments: post -> 201 with the row", s == 201 and mine.get("user_id") == uid, f"HTTP {s}")
    r = c.get(f"{URL}/rest/v1/comments", headers=b_rest,
              params={"select": cols, "article_url": f"eq.{page}", "order": "created_at.desc"})
    seen = r.json() if r.status_code == 200 else []
    check("comments: another user reads it (newest first)", any(x["id"] == mine.get("id") for x in seen),
          f"HTTP {r.status_code} rows={len(seen)}")
    r = c.post(f"{URL}/rest/v1/rpc/get_comment_authors", headers=b_rest, json={"p_user_ids": [uid, d_uid]})
    authors = r.json() if r.status_code == 200 else []
    check("comments: get_comment_authors -> the author's name only (id, name, avatar_url; not users without comments)",
          r.status_code == 200 and len(authors) == 1 and authors[0]["name"] == "Clario Tester"
          and set(authors[0]) == {"id", "name", "avatar_url"}, f"HTTP {r.status_code} {authors}")
    r = c.get(f"{URL}/rest/v1/comments", headers=b_rest, params={"select": "moderation_reason", "limit": "1"})
    check("comments: moderation_reason is hidden from users (column grant)", r.status_code in (401, 403),
          f"HTTP {r.status_code}")

    # delete: not others', only own
    c.delete(f"{URL}/rest/v1/comments", headers={**b_rest, "Prefer": "return=minimal"},
             params={"id": f"eq.{mine.get('id')}"})
    check("comments: another user cannot delete it", status_of(a_rest, mine.get("id")) is not None)
    s2, tmp = post(a_rest, "This one will be deleted by its author.")
    r = c.delete(f"{URL}/rest/v1/comments", headers={**a_rest, "Prefer": "return=minimal"},
                 params={"id": f"eq.{tmp.get('id')}"})
    check("comments: author deletes own comment", r.status_code in (200, 204) and status_of(a_rest, tmp.get("id"))
          is None, f"HTTP {r.status_code}")

    # webhook secret
    hook = {"type": "INSERT", "table": "comments", "record": {"id": mine.get("id")}}
    r = c.post(f"{FN}/moderate-comment", json=hook)
    check("moderate-comment: no secret -> 401", r.status_code == 401, f"HTTP {r.status_code}")
    r = c.post(f"{FN}/moderate-comment", json=hook, headers={"x-webhook-secret": secrets.token_urlsafe(24)})
    check("moderate-comment: wrong secret -> 401", r.status_code == 401, f"HTTP {r.status_code}")

    # moderation (needs the webhook secret set by the owner)
    if moderation_configured():
        s, spam = post(a_rest, "Great deals http://a.example http://b.example http://c.example")
        st = wait_status(a_rest, spam.get("id"), "flagged")
        check("moderation: 3 links -> flagged by the cheap rules", st == "flagged", f"status={st}")
        r = c.get(f"{URL}/rest/v1/comments", headers=b_rest, params={"select": "id", "id": f"eq.{spam.get('id')}"})
        check("moderation: flagged comment is invisible to others", r.status_code == 200 and r.json() == [])
        time.sleep(12)  # the clean comment went through Gemini by now
        st = status_of(a_rest, mine.get("id"))
        check("moderation: a clean comment stays approved", st == "approved", f"status={st}")

    # reports: 3 -> flagged
    s, target = post(a_rest, "I think the council made the right choice here.")
    tid = target.get("id")
    time.sleep(2)
    r = c.post(f"{URL}/rest/v1/comment_reports", headers={**a_rest, "Prefer": "return=minimal"},
               json={"comment_id": tid})
    check("reports: cannot report your own comment", r.status_code in (401, 403), f"HTTP {r.status_code}")
    codes = []
    for h in (b_rest, c_rest):
        codes.append(c.post(f"{URL}/rest/v1/comment_reports", headers={**h, "Prefer": "return=minimal"},
                            json={"comment_id": tid}).status_code)
    r = c.post(f"{URL}/rest/v1/comment_reports", headers={**b_rest, "Prefer": "return=minimal"},
               json={"comment_id": tid})
    check("reports: one report per user per comment (second one -> 409)", r.status_code == 409, f"HTTP {r.status_code}")
    check("reports: 2 reports -> still approved", codes == [201, 201] and status_of(a_rest, tid) == "approved",
          f"codes={codes}")
    r = c.get(f"{URL}/rest/v1/comment_reports", headers=b_rest, params={"select": "*"})
    check("reports: users cannot read reports", r.status_code in (401, 403) or r.json() == [], f"HTTP {r.status_code}")
    codes.append(c.post(f"{URL}/rest/v1/comment_reports", headers={**d_rest, "Prefer": "return=minimal"},
                        json={"comment_id": tid}).status_code)
    st = status_of(a_rest, tid)
    check("reports: 3rd report -> comment flagged (trigger)", codes[-1] == 201 and st == "flagged",
          f"HTTP {codes[-1]} status={st}")

    # daily limit (links -> the cheap rules flag them, so no Gemini quota is used)
    last = None
    for n in range(35):
        last = c.post(f"{URL}/rest/v1/comments", headers={**a_rest, "Prefer": "return=minimal"},
                      json={"article_url": page, "body": f"Limit test {n} http://a.example http://b.example "
                                                         f"http://c.example"})
        if last.status_code != 201:
            break
    detail = last.json() if last is not None and last.content else {}
    check("comments: 30 per day -> 429 with a friendly message", last is not None and last.status_code == 429
          and "30 comments" in detail.get("message", ""), f"HTTP {last.status_code if last else None} "
          f"after {n} more posts: {detail.get('message', '')}")
    return others


def check(name, ok, info=""):
    results.append(bool(ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f"  ->  {info}" if info else ""))


def call(client, fn, body, token=None, auth_header=True, extra_headers=None):
    headers = {"apikey": KEY, "Content-Type": "application/json", **(extra_headers or {})}
    if auth_header:
        headers["Authorization"] = f"Bearer {token or KEY}"
    t = time.time()
    r = client.post(f"{FN}/{fn}", headers=headers, json=body)
    try:
        data = r.json()
    except ValueError:
        data = {"raw": r.text[:200]}
    return r.status_code, data, time.time() - t


def pick_article(client):
    """A real news article from the local backend, or a fixed public page."""
    try:
        a = client.get(f"{BACKEND}/news", params={"category": "science", "max": 3}, timeout=90).json()["articles"][0]
        return {"url": a["url"], "title": a["title"], "description": a.get("description")}
    except Exception:
        return {"url": "https://en.wikipedia.org/wiki/Solar_eclipse",
                "title": "Solar eclipse explained",
                "description": "A solar eclipse happens when the Moon passes between Earth and the Sun."}


def main():
    email = f"clario.test.{uuid.uuid4().hex[:10]}@example.com"
    password = secrets.token_urlsafe(16) + "A1!"
    auth_h = {"apikey": KEY, "Content-Type": "application/json"}

    with httpx.Client(timeout=150) as c:
        # ---------------------------------------------------------------- 1. test user
        r = c.post(f"{URL}/auth/v1/signup", headers=auth_h, json={"email": email, "password": password,
                                                                    "data": {"name": "Clario Test"}})
        check("sign up throwaway test user", r.status_code == 200, f"HTTP {r.status_code}")
        r = c.post(f"{URL}/auth/v1/token?grant_type=password", headers=auth_h,
                   json={"email": email, "password": password})
        token = r.json().get("access_token") if r.status_code == 200 else None
        check("log in test user", bool(token), f"HTTP {r.status_code}")
        if not token:
            print("Cannot continue without a logged-in user.")
            return
        uid = r.json()["user"]["id"]

        # ---------------------------------------------------------------- 1b. database as the logged-in user
        rest = {"apikey": KEY, "Authorization": f"Bearer {token}", "Content-Type": "application/json",
                "Prefer": "return=representation"}
        r = c.get(f"{URL}/rest/v1/profiles?select=id,name", headers=rest)
        rows = r.json() if r.status_code == 200 else []
        check("DB: user sees exactly their own profile (trigger created it)",
              r.status_code == 200 and len(rows) == 1 and rows[0]["id"] == uid and rows[0]["name"] == "Clario Test",
              f"HTTP {r.status_code} rows={len(rows)}")
        for name, ok in [("A", False), ("x" * 51, False), ("Two  Spaces", False), ("Zero" + chr(0x200B) + "Width", False),
                         ("Clario Tester", True)]:
            r = c.patch(f"{URL}/rest/v1/profiles?id=eq.{uid}", headers=rest, json={"name": name})
            code = r.json().get("code", "") if r.status_code != 200 else ""
            check(f"DB: profile name {name[:14]!r} -> {'saved' if ok else 'rejected (CHECK)'}",
                  (r.status_code == 200) if ok else (r.status_code == 400 and code == "23514"),
                  f"HTTP {r.status_code} {code}")
        art_url = "https://example.com/clario-test-article"
        for body_text, ok in [("   ", False), (chr(0x200B) * 3, False), ("a" * 1001, False), ("Nice  article", False),
                              ("Nice article", True)]:
            r = c.post(f"{URL}/rest/v1/comments", headers=rest, params={"select": "id,body"},
                       json={"article_url": art_url, "body": body_text})
            code = r.json().get("code", "") if r.status_code not in (200, 201) else ""
            check(f"DB: comment {body_text[:12]!r} -> {'saved' if ok else 'rejected (CHECK)'}",
                  (r.status_code == 201) if ok else (r.status_code == 400 and code == "23514"),
                  f"HTTP {r.status_code} {code}")
        r = c.post(f"{URL}/rest/v1/comments", headers=rest, params={"select": "id"},
                   json={"article_url": art_url, "body": "Trying to self-approve", "status": "approved"})
        check("DB: user cannot set comment status (column grant)", r.status_code in (401, 403),
              f"HTTP {r.status_code} {r.json().get('code', '') if r.content else ''}")

        r = c.post(f"{URL}/rest/v1/rpc/find_user_by_identity", headers=rest,
                   json={"p_provider": "email", "p_provider_id": uid})
        check("DB: user cannot call find_user_by_identity (service role only)", r.status_code in (401, 403, 404),
              f"HTTP {r.status_code} {r.json().get('code', '') if r.content else ''}")
        r = c.get(f"{URL}/rest/v1/data_deletion_requests?select=*&limit=1", headers=rest)
        check("DB: user cannot read data_deletion_requests", r.status_code in (401, 403) or r.json() == [],
              f"HTTP {r.status_code}")
        for table in ("news_search_cache", "article_texts"):
            r = c.get(f"{URL}/rest/v1/{table}?select=*&limit=1", headers=rest)
            check(f"DB: user cannot read {table} (service role only)", r.status_code in (401, 403) or r.json() == [],
                  f"HTTP {r.status_code}")

        # ---------------------------------------------------------------- 2a. no token -> 401
        valid = {
            "explain-article": {"url": "https://example.com/news", "title": "Test headline", "level": "beginner"},
            "chat": {"messages": [{"role": "user", "content": "Hello"}]},
            "delete-account": {"confirm": True},
        }
        for fn, body in valid.items():
            s, d, _ = call(c, fn, body, auth_header=False)
            check(f"{fn}: no Authorization header -> 401", s == 401, f"HTTP {s} {d.get('error', '')}")
            s, d, _ = call(c, fn, body)  # publishable key as bearer is not a login
            check(f"{fn}: publishable key only -> 401", s == 401, f"HTTP {s} {d.get('error', '')}")
            s, d, _ = call(c, fn, body, token="aaa.bbb.ccc")
            check(f"{fn}: fake JWT -> 401", s == 401, f"HTTP {s}")

        # ---------------------------------------------------------------- 2b. invalid input -> 400
        invalid = [
            ("explain-article", {"title": "No url here", "level": "beginner"}, "missing url"),
            ("explain-article", {"url": "http://127.0.0.1:8000/health", "title": "Local", "level": "beginner"},
             "private/localhost url"),
            ("explain-article", {"url": "ftp://example.com/a", "title": "Bad scheme", "level": "beginner"},
             "non-http url"),
            ("explain-article", {"url": "https://example.com/a", "title": "Bad level", "level": "kid"}, "bad level"),
            ("explain-article", {"url": "https://example.com/a", "title": "x" * 600, "level": "beginner"},
             "title too long"),
            ("chat", {"messages": []}, "no messages"),
            ("chat", {"messages": [{"role": "system", "content": "hi"}]}, "bad role"),
            ("chat", {"messages": [{"role": "user", "content": "x" * 2001}]}, "message too long"),
            ("chat", {"messages": [{"role": "user", "content": "hi"}] * 21}, "too many messages"),
            ("chat", {"messages": [{"role": "assistant", "content": "hi"}]}, "last message not from user"),
            ("explain-article", {"url": "https://example.com/a", "title": "!!! ??? ...", "level": "beginner"},
             "title only symbols"),
            ("explain-article", {"url": "https://example.com/a", "title": "2024 1234", "level": "beginner"},
             "title only numbers"),
            ("chat", {"messages": [{"role": "user", "content": chr(0x200B) * 5 + "   "}]},
             "message only zero-width chars + spaces"),
            ("chat", {"messages": [{"role": "user", "content": "?!?! ..."}]}, "message only symbols"),
            ("delete-account", {}, "missing confirm"),
            ("delete-account", {"confirm": "yes"}, "confirm not true"),
        ]
        for fn, body, why in invalid:
            s, d, _ = call(c, fn, body, token=token)
            check(f"{fn}: {why} -> 400", s == 400, f"HTTP {s} {d.get('error', '')}")

        # ---------------------------------------------------------------- 3. explain twice -> cached
        art = pick_article(c)
        sep = "&" if "?" in art["url"] else "?"
        body = {**art, "url": f"{art['url']}{sep}clario_test={uuid.uuid4().hex[:8]}", "level": "beginner"}
        s, d, t = call(c, "explain-article", body, token=token)
        shape = all(k in d for k in ("level", "summary", "key_points", "hard_words", "why_it_matters",
                                     "based_on", "cached"))
        check("explain-article first call -> 200, same shape as FastAPI, cached: false",
              s == 200 and shape and d.get("cached") is False,
              f"HTTP {s} {t:.1f}s based_on={d.get('based_on')} {d.get('error', '')}")
        if s == 200:
            print(f"        summary: {d['summary'][:160]}...")
        s, d, t = call(c, "explain-article", body, token=token)
        check("explain-article second call -> cached: true", s == 200 and d.get("cached") is True,
              f"HTTP {s} {t:.1f}s")

        # ---------------------------------------------------------------- 3b. Step 8 summaries
        s, d, _ = call(c, "explain-article", body, token=token)
        check(f"explain-article: tldr + prompt_version {PROMPT_VERSION} + quality",
              s == 200 and isinstance(d.get("tldr"), str) and d["tldr"].strip() != ""
              and d.get("prompt_version") == PROMPT_VERSION and d.get("quality") in ("ok", "flagged"),
              f"prompt_version={d.get('prompt_version')} quality={d.get('quality')} "
              f"tldr_words={len(str(d.get('tldr', '')).split())}")
        rows = []
        for _ in range(30):  # the background work takes a few seconds per level
            r = c.get(f"{URL}/rest/v1/article_explanations", headers=rest,
                      params={"select": "level,prompt_version,quality", "article_url": f"eq.{body['url']}"})
            rows = r.json() if r.status_code == 200 else []
            if {x["level"] for x in rows if x["prompt_version"] == PROMPT_VERSION} >= {"intermediate", "expert"}:
                break
            time.sleep(4)
        levels = sorted(x["level"] for x in rows if x["prompt_version"] == PROMPT_VERSION)
        check("explain-article: intermediate + expert cached in the background after the first call",
              levels == ["beginner", "expert", "intermediate"], f"cached levels={levels}")
        s, d, t = call(c, "explain-article", {**body, "level": "expert"}, token=token)
        check("explain-article: expert now answered from the cache", s == 200 and d.get("cached") is True
              and bool(d.get("tldr")), f"HTTP {s} {t:.1f}s")
        label = "explain-article: first call + background levels = 2 uses (background counts once)"
        uses = explain_uses_today(uid, label)
        if uses is not None:
            check(label, uses == 2, f"uses={uses}")

        # ---------------------------------------------------------------- 4. chat once
        s, d, t = call(c, "chat", {
            "messages": [{"role": "user", "content": "In two sentences, what is this article about?"}],
            "article": {"title": art["title"], "description": art.get("description"), "url": art["url"]},
        }, token=token)
        check("chat -> reply + remaining_today = 39 (limit 40, 1 used)",
              s == 200 and bool(d.get("reply")) and d.get("remaining_today") == 39,
              f"HTTP {s} {t:.1f}s remaining_today={d.get('remaining_today')} {d.get('error', '')}")
        if s == 200:
            print(f"        reply: {d['reply'][:200]}")

        # ---------------------------------------------------------------- 4b. chat with news (RAG)
        def ask(question, **kw):
            return call(c, "chat", {"messages": [{"role": "user", "content": question}]}, token=token, **kw)

        news_q = "What's happening in the world today?"
        s, d, t = ask(news_q)
        srcs = d.get("sources") or []
        ok_src = all(x.get("title") and x.get("url", "").startswith("http") and x.get("source") for x in srcs)
        check("chat RAG: news question -> sources (title, source, url)",
              s == 200 and d.get("news_status") in ("fetched", "cached") and len(srcs) >= 1 and ok_src,
              f"HTTP {s} {t:.1f}s news_status={d.get('news_status')} sources={len(srcs)} {d.get('error', '')}")
        if s == 200:
            print(f"        reply: {d['reply'][:200]}")
        s, d, t = ask(news_q)
        check("chat RAG: same question again -> GNews cache hit",
              s == 200 and d.get("news_status") == "cached" and len(d.get("sources") or []) >= 1,
              f"HTTP {s} {t:.1f}s news_status={d.get('news_status')}")

        if test_mode_enabled():
            s, d, t = ask("What is the latest news about football?", extra_headers={"x-clario-test": "gnews-fail"})
            reply = (d.get("reply") or "").lower()
            check("chat RAG: GNews failure -> answer without sources, says live news is unavailable",
                  s == 200 and d.get("news_status") == "unavailable" and not d.get("sources")
                  and any(w in reply for w in ("unavailable", "can't check", "cannot check", "not able", "unable",
                                               "don't have access", "do not have access", "can't access", "latest")),
                  f"HTTP {s} {t:.1f}s news_status={d.get('news_status')} reply={reply[:120]!r}")
        else:
            # K5: without CLARIO_TEST_MODE=true the test header must be ignored
            s, d, t = ask(news_q, extra_headers={"x-clario-test": "gnews-fail"})
            check("chat K5: x-clario-test ignored while CLARIO_TEST_MODE is off",
                  s == 200 and d.get("news_status") in ("fetched", "cached"),
                  f"HTTP {s} news_status={d.get('news_status')}")

        s, d, t = ask("Explain inflation simply")
        check("chat RAG: non-news question -> no news lookup, no sources",
              s == 200 and d.get("news_status") == "not_needed" and not d.get("sources"),
              f"HTTP {s} news_status={d.get('news_status')}")

        # Article chat: the answer is only in the article BODY (a detail of its diagram), not in the
        # title/description and not general knowledge. Control: the same question without the url.
        eclipse_q = ("In the article's diagram of a total solar eclipse, what colour is the region between "
                     "the Moon and Earth (the umbra)? Answer in a few words.")
        eclipse = {"title": "Solar eclipse explained",
                   "description": "A solar eclipse happens when the Moon passes between Earth and the Sun."}
        s, d, t = call(c, "chat", {"messages": [{"role": "user", "content": eclipse_q}],
                                   "article": {**eclipse, "url": "https://en.wikipedia.org/wiki/Solar_eclipse"}},
                       token=token)
        reply = (d.get("reply") or "").lower()
        check("chat article: answers from the full text (diagram colour 'dark gray' is only in the body)",
              s == 200 and ("gray" in reply or "grey" in reply), f"HTTP {s} {t:.1f}s reply={reply[:120]!r}")
        s, d, t = call(c, "chat", {"messages": [{"role": "user", "content": eclipse_q}], "article": eclipse},
                       token=token)
        reply = (d.get("reply") or "").lower()
        check("chat article control: without the full text it does not know (no invented colour)",
              s == 200 and "gray" not in reply and "grey" not in reply, f"HTTP {s} reply={reply[:120]!r}")

        # ---------------------------------------------------------------- 4c. comments + moderation
        extra = comments_section(c, uid, token)

        # ---------------------------------------------------------------- 4d. profile (Step 12)
        profile_section(c, uid, token, extra[0] if extra else None)

        # ---------------------------------------------------------------- 5. delete account
        for o in extra:
            call(c, "delete-account", {"confirm": True}, token=o[1])
        s, d, _ = call(c, "delete-account", {"confirm": True}, token=token)
        check("delete-account -> deleted: true", s == 200 and d.get("deleted") is True, f"HTTP {s} {d}")
        r = c.post(f"{URL}/auth/v1/token?grant_type=password", headers=auth_h,
                   json={"email": email, "password": password})
        check("login after deletion fails", r.status_code in (400, 401), f"HTTP {r.status_code}")
        s, d, _ = call(c, "chat", {"messages": [{"role": "user", "content": "Hello"}]}, token=token)
        check("old token of the deleted user -> 401", s == 401, f"HTTP {s}")
        ids = [x for x in [uid, *(o[0] for o in extra)] if is_uuid(x)]
        if ids:
            in_list = ",".join(f"'{x}'" for x in ids)
            label = "delete-account: the users' comments and reports are gone (cascade)"
            left = db_value(label, f"select (select count(*) from public.comments where user_id in ({in_list})) + "
                                   f"(select count(*) from public.comment_reports where reporter_id in ({in_list})) as n")
            if left is not None:
                check(label, left == 0, f"left={left}")

    passed = sum(results)
    print(f"\n{passed}/{len(results)} checks passed" + ("  - ALL GOOD" if passed == len(results) else "  - FIX NEEDED"))


if __name__ == "__main__":
    main()
    sys.exit(0 if results and all(results) else 1)
