"""
test_explain_prompts.py - Step 8: the shared explain prompts and the automatic quality checks.

Offline (no Gemini call, no server):
    python tests/test_explain_prompts.py
"""
import json
import os
import sys
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))

from app.schemas.explain import ExplainRequest, ExplainResponse  # noqa: E402
from app.services import explain_service as svc  # noqa: E402

results = []


def check(name, ok, info=""):
    results.append(bool(ok))
    print(f"[{'PASS' if ok else 'FAIL'}] {name}" + (f"  ->  {info}" if info else ""))


SOURCE = "Title: Reef trial\n\nAbout 1,200 divers joined three teams. The council spent $4.5 million in 2025."


def answer(summary_words=70, tldr="Divers joined a reef trial.", extra=""):
    return {"tldr": tldr, "summary": ("word " * summary_words).strip() + extra, "key_points": ["Three teams"],
            "hard_words": [], "why_it_matters": "It helps the reef."}


def main():
    shared = json.loads(svc.PROMPTS_FILE.read_text(encoding="utf-8"))
    check("FastAPI reads the SAME prompt file as the Edge Function",
          svc.PROMPTS_FILE.as_posix().endswith("supabase/functions/_shared/explain_prompts.json")
          and svc.PROMPT_VERSION == shared["version"] >= 2, f"version={svc.PROMPT_VERSION}")

    p = svc.build_prompt("beginner", SOURCE, "full_article")
    check("prompt: tldr rule, faithfulness rule, beginner length target 60-100 words",
          "tldr" in p and "Every number, name, date and quote" in p and "60 to 100 words" in p
          and "at most 20 words" in p and "ARTICLE START" in p)
    check("prompt: intermediate 120-180, expert 200-300 words",
          "120 to 180 words" in svc.build_prompt("intermediate", SOURCE, "full_article")
          and "200 to 300 words" in svc.build_prompt("expert", SOURCE, "full_article"))
    check("prompt: preview only -> 'details are limited' instruction",
          svc.LIMITED_SENTENCE in svc.build_prompt("beginner", SOURCE, "summary")
          and svc.LIMITED_SENTENCE not in p)
    check("prompt: stricter retry lists the problems",
          "STRICT RETRY" in svc.build_prompt("beginner", SOURCE, "full_article", ["- fix this"]))

    codes, _ = svc.check_quality(answer(extra=" 1,200 divers, $4.5 million, 2025, three"), SOURCE, "beginner",
                                 "full_article")
    check("check: numbers from the article (also '1,200' and 'three' -> 3) pass", codes == [], codes)
    codes, issues = svc.check_quality(answer(extra=" 1,500 divers"), SOURCE, "beginner", "full_article")
    check("check: a number NOT in the article is caught", codes == ["numbers"] and "1500" in issues[0], codes)
    check("check: beginner summary 40 words (< 60 - 25 %) -> summary_short",
          svc.check_quality(answer(40), SOURCE, "beginner", "full_article")[0] == ["summary_short"])
    check("check: beginner summary 130 words (> 100 + 25 %) -> summary_long",
          svc.check_quality(answer(130), SOURCE, "beginner", "full_article")[0] == ["summary_long"])
    check("check: 46 words is within the +-25 % tolerance",
          svc.check_quality(answer(46), SOURCE, "beginner", "full_article")[0] == [])
    check("check: preview only -> short summary allowed",
          svc.check_quality(answer(20), SOURCE, "beginner", "summary")[0] == [])
    check("check: tldr of 30 words -> tldr_long",
          svc.check_quality(answer(tldr="w " * 30), SOURCE, "beginner", "full_article")[0] == ["tldr_long"])

    # explain(): bad first answer -> one stricter retry; still bad -> flagged
    calls = []

    def fake_gemini(prompt):
        calls.append(prompt)
        return answer(extra=" 999 people")

    req = ExplainRequest(title="Reef trial", description="About 1,200 divers joined.", level="beginner")
    with mock.patch.object(svc, "_call_gemini", fake_gemini):
        out = svc.explain(req)
    check("explain: failed checks -> exactly one stricter retry, then quality flagged",
          len(calls) == 2 and "STRICT RETRY" in calls[1] and out["quality"] == "flagged", f"calls={len(calls)}")
    check("explain: preview only -> summary says details are limited, tldr + prompt_version returned",
          out["based_on"] == "summary" and svc.LIMITED_SENTENCE in out["summary"] and out["tldr"]
          and out["prompt_version"] == svc.PROMPT_VERSION)
    check("response model accepts the new optional fields", ExplainResponse(**out).tldr == out["tldr"])
    old = {k: v for k, v in out.items() if k not in ("tldr", "prompt_version", "quality")}
    check("response model still accepts the old shape (new fields optional)", ExplainResponse(**old).tldr is None)

    print(f"\n{sum(results)}/{len(results)} checks passed")
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    main()
