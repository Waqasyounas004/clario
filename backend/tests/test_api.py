"""
test_api.py - Test every Clario API endpoint against the RUNNING server.

1. Start the server:   python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
2. In a 2nd terminal:  python tests/test_api.py
   (or:                python tests/test_api.py http://192.168.1.5:8000)

Prints PASS / FAIL for each check and a summary.
Note: the /news checks use the GNews and NewsAPI free quota (about 6 requests per run;
repeated runs within 15 minutes come from the cache).
"""
import sys

import os

import httpx

BASE = sys.argv[1].rstrip("/") if len(sys.argv) > 1 else "http://127.0.0.1:8000"
# Production-mode server (Step 10a): set $env:FASTAPI_INTERNAL_TOKEN to the server's token (never printed).
# NewsAPI checks are skipped when the server has NewsAPI disabled (production).
HEADERS = {"X-Internal-Token": os.environ["FASTAPI_INTERNAL_TOKEN"]} if os.getenv("FASTAPI_INTERNAL_TOKEN") else {}
NEWSAPI = os.getenv("CLARIO_NEWSAPI", "true").lower() != "false"
results = []


def check(name, ok, info=""):
    results.append(ok)
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f"  ->  {info}" if info else ""))


def get(path, **params):
    return httpx.get(BASE + path, params=params, headers=HEADERS, timeout=120)


def post(path, text):
    return httpx.post(BASE + path, json={"text": text}, headers=HEADERS, timeout=60)


def article_ok(a):
    """Every article must have the basic fields and all 3 analyses."""
    return (a.get("title") and a.get("url") and a.get("source")
            and a.get("analysis", {}).get("label") in ("Real", "Fake")
            and a.get("clickbait", {}).get("label") in ("Clickbait", "Not Clickbait")
            and a.get("category", {}).get("category"))


def main():
    print(f"Testing {BASE}\n")
    try:
        r = get("/health")
    except httpx.HTTPError:
        print(f"Server not reachable at {BASE}. Start it first (see top of this file).")
        sys.exit(1)

    # ---------------- basic
    check("GET /health", r.status_code == 200 and r.json() == {"status": "ok"}, r.text)
    r = get("/")
    check("GET / (welcome)", r.status_code == 200 and "endpoints" in r.json())
    check("UTF-8 charset header", "charset=utf-8" in r.headers.get("content-type", ""),
          r.headers.get("content-type"))

    # ---------------- /classify (fake news)
    r = post("/classify", "SHOCKING!!! Drinking hot water every 15 minutes kills coronavirus")
    check("POST /classify fake text -> Fake", r.status_code == 200 and r.json()["label"] == "Fake", r.text)
    r = post("/classify", "Federal Reserve raises interest rates by a quarter point to fight inflation")
    check("POST /classify returns label + confidence",
          r.status_code == 200 and {"label", "confidence"} <= r.json().keys(), r.text)
    r = post("/classify", "!!! 1234 ???")
    check("POST /classify rejects text without words (422)", r.status_code == 422)

    # ---------------- /clickbait
    r = post("/clickbait", "You Won't Believe What This Actor Did Next")
    check("POST /clickbait clickbait headline", r.status_code == 200 and r.json()["label"] == "Clickbait", r.text)
    r = post("/clickbait", "Pakistan and India agree to resume talks on water dispute")
    check("POST /clickbait normal headline", r.status_code == 200 and r.json()["label"] == "Not Clickbait", r.text)

    # ---------------- /category
    for text, expected in [("Manchester United beat Liverpool 2-1 in Premier League thriller", "sports"),
                           ("Apple unveils new iPhone with faster chip and better camera", "technology"),
                           ("Senate passes new immigration bill after long debate", "politics"),
                           ("10 best beaches to visit in Europe this summer", "lifestyle")]:
        r = post("/category", text)
        got = r.json().get("category") if r.status_code == 200 else r.status_code
        check(f"POST /category -> {expected}", got == expected, f"{got}  ({text[:45]})")
    r = post("/category", "x" * 6000)
    check("POST /category rejects too long text (422)", r.status_code == 422)

    # ---------------- /news (live: GNews + NewsAPI)
    r = get("/news", category="technology", max=3)
    ok = r.status_code == 200 and r.json()["count"] > 0
    check("GET /news technology (GNews)", ok and all(article_ok(a) for a in r.json()["articles"]),
          f"providers={r.json().get('providers_used')} count={r.json().get('count')}" if r.status_code == 200 else r.text)
    if ok:
        a = r.json()["articles"][0]
        print(f"        e.g. {a['title'][:70]}\n"
              f"             fake={a['analysis']['label']} clickbait={a['clickbait']['label']} "
              f"category={a['category']['category']}")

    r = get("/news", category="technology", max=3)
    check("GET /news again comes from cache", r.status_code == 200 and r.json()["cached"] is True)

    r = get("/news", country="Pakistan", max=3)
    check("GET /news country=Pakistan (name accepted)", r.status_code == 200 and r.json()["count"] > 0,
          f"count={r.json().get('count')}" if r.status_code == 200 else r.text)

    r = get("/news", q="cricket", max=3)
    check("GET /news search q=cricket", r.status_code == 200 and r.json()["count"] > 0,
          f"count={r.json().get('count')}" if r.status_code == 200 else r.text)

    if NEWSAPI:
        r = get("/news", provider="newsapi", category="sports", max=3)
        check("GET /news provider=newsapi (backup API)",
              r.status_code == 200 and r.json()["count"] > 0 and r.json()["providers_used"] == ["newsapi"],
              f"count={r.json().get('count')}" if r.status_code == 200 else r.text)

        r = get("/news", provider="newsapi", country="pk", max=3)
        check("GET /news provider=newsapi country=pk", r.status_code == 200 and r.json()["count"] > 0,
              f"count={r.json().get('count')}" if r.status_code == 200 else r.text)
    else:
        print("[SKIP] NewsAPI checks (CLARIO_NEWSAPI=false: NewsAPI is disabled on production servers)")

    r = get("/news", country="zz")
    check("GET /news invalid country -> 422", r.status_code == 422)
    r = get("/news", q='""')
    check("GET /news bad search text -> 422 (not 502)", r.status_code == 422)
    r = get("/news", max=50)
    check("GET /news max=50 -> 422", r.status_code == 422)

    # ---------------- error format (Step 5): {"detail": "<one human sentence>"}
    r = post("/classify", "Too short")
    d = r.json().get("detail")
    check("422 detail is one readable sentence (not a pydantic list)",
          r.status_code == 422 and isinstance(d, str) and d.endswith(".") and "should" not in d, d)
    r = get("/no-such-page")
    d = r.json().get("detail")
    check("404 detail is a readable sentence", r.status_code == 404 and d != "Not Found", d)

    passed = sum(results)
    print(f"\n{passed}/{len(results)} checks passed" + ("  - ALL GOOD" if passed == len(results) else ""))
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()


def test_country_category_uses_country_search():
    from app.services.news_service import country_topic_query
    assert country_topic_query("sports", "pk") == '"Pakistan" AND (sports OR cricket OR football)'
    assert country_topic_query("general", "pk") is None  # Trending keeps the normal country headlines
    assert country_topic_query("world", "pk") is None
    assert country_topic_query("sports", None) is None  # Worldwide keeps the normal category headlines
