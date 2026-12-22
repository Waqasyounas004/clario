"""
test_errors.py - Error handlers: every error is {"detail": "<human message>"}.

Runs in-process (no server, no models, no API quota needed):
    python tests/test_errors.py
"""
import logging
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from fastapi.testclient import TestClient  # noqa: E402

from app.core.errors import GENERIC_ERROR, readable_validation_message  # noqa: E402
from app.main import app  # noqa: E402

results = []


def check(name, ok, info=""):
    results.append(ok)
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f"  ->  {info}" if info else ""))


def human(detail):
    """A plain sentence: a string, starts upper-case, ends with a full stop, nothing technical."""
    return (isinstance(detail, str) and detail[:1].isupper() and detail.endswith((".", "?"))
            and not any(t in detail for t in ("Value error", "should have", "Field required", "{", "[", "_",
                                               "Traceback", "Exception")))


# A route that crashes, only for this test (added to the in-process app, never to the real server).
SECRET = "db password=hunter2 KeyError"


def _boom():
    raise RuntimeError(SECRET)


app.add_api_route("/__test_boom", _boom, methods=["GET"])
logging.getLogger("clario.errors").setLevel(logging.CRITICAL)  # keep the test output short

# TestClient without "with": the models are not loaded (validation runs before the handlers).
client = TestClient(app, raise_server_exceptions=False)


def main():
    # ---------------- 422 handler
    r = client.post("/classify", json={"text": "Too short"})
    d = r.json().get("detail")
    check("422 short text -> one human sentence", r.status_code == 422 and human(d) and "10" in d, d)

    r = client.post("/classify", json={"text": "!!! 12345 ??? ... ###"})
    d = r.json().get("detail")
    check("422 our own validator text is used (no 'Value error')",
          r.status_code == 422 and human(d) and "letters" in d, d)

    r = client.post("/classify", json={})
    d = r.json().get("detail")
    check("422 missing field -> 'Text is required.'", r.status_code == 422 and d == "Text is required.", d)

    r = client.post("/classify", content=b"{not json", headers={"Content-Type": "application/json"})
    d = r.json().get("detail")
    check("422 broken JSON -> human sentence", r.status_code == 422 and human(d), d)

    r = client.get("/news", params={"max": 50})
    d = r.json().get("detail")
    check("422 query limit -> 'Number of articles must be at most 10.'",
          r.status_code == 422 and d == "Number of articles must be at most 10.", d)

    r = client.post("/explain", json={"title": "Some title", "level": "genius"})
    d = r.json().get("detail")
    check("422 wrong level -> human sentence", r.status_code == 422 and human(d) and "Level" in d, d)

    check("422 empty error list -> generic", human(readable_validation_message([])))

    # ---------------- 404 / 405
    r = client.get("/does-not-exist")
    d = r.json().get("detail")
    check("404 -> human sentence (not 'Not Found')", r.status_code == 404 and human(d) and d != "Not Found", d)

    r = client.delete("/health")
    d = r.json().get("detail")
    check("405 -> human sentence", r.status_code == 405 and human(d), d)

    # ---------------- 500 handler
    r = client.get("/__test_boom")
    body = r.json()
    check("500 -> generic message", r.status_code == 500 and body == {"detail": GENERIC_ERROR}, r.text)
    check("500 never leaks the real error", SECRET not in r.text and "RuntimeError" not in r.text)
    check("error responses are UTF-8 JSON", "charset=utf-8" in r.headers.get("content-type", ""),
          r.headers.get("content-type"))

    # ---------------- success responses unchanged
    r = client.get("/health")
    check("success shape unchanged (/health)", r.status_code == 200 and r.json() == {"status": "ok"}, r.text)

    passed = sum(results)
    print(f"\n{passed}/{len(results)} checks passed" + (" - ALL GOOD" if passed == len(results) else ""))
    sys.exit(0 if passed == len(results) else 1)


if __name__ == "__main__":
    main()
