"""
eval_summaries.py - Step 8 evaluation of the explain-article summaries (3 reading levels).

Run from the project root (needs internet + the logged-in Supabase CLI for the read-only source query):
    python supabase/tests/eval_summaries.py              # resumes: only missing articles/levels are generated
    python supabase/tests/eval_summaries.py --tag ab12   # reuse the cache rows of an earlier run tag

Gemini quota care (free tier):
  * Resumable: results are saved after every article in results/eval_state_<tag>.json; a re-run skips
    article/levels that already have results and spends no quota on them.
  * Reuse: URLs get a FIXED "#clario-eval-<tag>" fragment (default tag = prompt version, e.g. v3), so
    explanations already cached on the server are returned as cache hits instead of being regenerated.
  * Throttled: at most 1 Gemini request every 6 s on average. A first call of an article triggers up to
    3 requests (the level + 2 background levels), so the next generating call waits 18 s.
  * Backoff on 503 / 502 / 504 / network errors: wait 10 s, 20 s, 40 s, then leave it for the next run.
    429 = the user's daily explain limit -> the run stops (state is saved).

Method
  * 20 real news articles from 8 categories, fixed list in supabase/tests/eval_articles.json.
  * A throwaway test user calls the deployed explain-article function (deleted at the end of each run).
  * Article i is opened at level i % 3 (rotating), as the app does on the detail screen. The function
    answers that level and generates the other two in the background. When all 3 are cached, every
    level is requested again to measure the cache-hit time.
  * Per article and level:
      - Flesch-Kincaid grade + Flesch Reading Ease of the summary (textstat)
      - summary length in words vs the level's target (+-25 % counts as "within target")
      - number faithfulness: % of numbers in the explanation that appear in the article text the
        model was given (article_texts, read once with a read-only query; never printed)
      - time to first answer (the opened level) and cache-hit time
  * Outputs: supabase/tests/results/summary_evaluation.csv, a table of averages per level,
    supabase/tests/results/readability_by_level.png.
  * Uses about 2 explain uses per article (limit 60/day per user). The test user is deleted at the end.
Keys and article texts are never printed.
"""
import csv
import json
import secrets
import statistics
import subprocess
import sys
import time
import uuid
import argparse
from pathlib import Path

import httpx
import textstat

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
from app.services.explain_service import (LIMITED_SENTENCE, PROMPTS, _source_numbers,  # noqa: E402
                                          count_words, numbers_in)

env = {}
for line in (ROOT / "frontend" / ".env").read_text(encoding="utf-8").splitlines():
    if "=" in line and not line.lstrip().startswith("#"):
        k, v = line.split("=", 1)
        env[k.strip()] = v.strip()
URL = env["SUPABASE_URL"].rstrip("/")
KEY = env["SUPABASE_ANON_KEY"]
FN = f"{URL}/functions/v1/explain-article"

LEVELS = ["beginner", "intermediate", "expert"]
GRADE_TARGET = {"beginner": "6-8", "intermediate": "9-11", "expert": ">=12"}
MIN_GRADE_GAP = 1.5  # levels must differ clearly
OUT = ROOT / "supabase" / "tests" / "results"
ARTICLES = json.loads((ROOT / "supabase" / "tests" / "eval_articles.json").read_text(encoding="utf-8"))["articles"]


GEMINI_GAP_S = 6.0  # at most 1 Gemini request every 6 s
BACKOFF_S = [10, 20, 40]
RETRY_STATUS = {502, 503, 504}


class DailyLimit(Exception):
    """The test user's explain limit (HTTP 429) - stop and resume later."""


class Pacer:
    """Spaces out the calls that make Gemini requests (cache hits are not paced)."""

    def __init__(self):
        self.next_allowed = 0.0

    def wait(self):
        delay = self.next_allowed - time.time()
        if delay > 0:
            time.sleep(delay)

    def used(self, gemini_requests):
        self.next_allowed = time.time() + GEMINI_GAP_S * max(1, gemini_requests)


def explain(c, token, art, url, level):
    t = time.time()
    r = c.post(FN, headers={"apikey": KEY, "Authorization": f"Bearer {token}"},
               json={"url": url, "title": art["title"], "description": art.get("description"), "level": level})
    return r.status_code, (r.json() if r.content else {}), time.time() - t


def explain_with_backoff(c, token, art, url, level, pacer, will_generate, background_levels=0):
    """explain() with pacing (only when it will generate) and backoff on busy errors. (status, data, seconds)."""
    for attempt in range(len(BACKOFF_S) + 1):
        if will_generate:
            pacer.wait()
        try:
            s, d, t = explain(c, token, art, url, level)
        except httpx.HTTPError as e:
            s, d, t = 0, {"error": type(e).__name__}, 0.0
        if will_generate or not d.get("cached", True):
            pacer.used(1 + (background_levels if s == 200 and not d.get("cached") else 0))
        if s == 429:
            raise DailyLimit(d.get("error", "daily limit"))
        if s in RETRY_STATUS or s == 0:
            if attempt < len(BACKOFF_S):
                print(f"        {level}: HTTP {s or 'network'} - waiting {BACKOFF_S[attempt]} s")
                time.sleep(BACKOFF_S[attempt])
                continue
        return s, d, t
    return s, d, t


def cached_levels(c, rest, url):
    r = c.get(f"{URL}/rest/v1/article_explanations", headers=rest,
              params={"select": "level,prompt_version", "article_url": f"eq.{url}"})
    v = PROMPTS["version"]
    return {x["level"] for x in r.json() if x["prompt_version"] == v} if r.status_code == 200 else set()


def source_texts(tag):
    """{url: article text} for this tag (read-only query, Supabase CLI). Never printed."""
    sql = f"select article_url, text from public.article_texts where position('clario-eval-{tag}' in article_url) > 0"
    out = subprocess.run(f'npx supabase db query --remote --read-only "{sql}"', shell=True, cwd=ROOT,
                         capture_output=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL,
                         timeout=180).stdout
    try:
        return {row["article_url"]: row["text"] for row in json.loads(out[out.index("{"):])["rows"]}
    except Exception:
        print("        (could not read article_texts - faithfulness uses title + description only)")
        return {}


def faithfulness(d, source):
    text = "\n".join([d.get("tldr", ""), d.get("summary", ""), *d.get("key_points", []), d.get("why_it_matters", ""),
                      *(w.get("meaning", "") for w in d.get("hard_words", []))]).replace(LIMITED_SENTENCE, "")
    nums = list(dict.fromkeys(numbers_in(text)))
    known = _source_numbers(source)
    ok = [n for n in nums if n in known or (n.lstrip("0") or "0") in known]
    return len(nums), len(ok)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", default=f"v{PROMPTS['version']}", help="cache tag (URL fragment); default: prompt version")
    tag = ap.parse_args().tag
    if not tag.replace("-", "").isalnum():
        sys.exit("--tag must be letters, digits or '-'.")
    OUT.mkdir(parents=True, exist_ok=True)
    state_path = OUT / f"eval_state_{tag}.json"
    state = json.loads(state_path.read_text(encoding="utf-8")) if state_path.exists() else {}
    save_state = lambda: state_path.write_text(json.dumps(state, indent=1), encoding="utf-8")  # noqa: E731
    have = lambda i, level: f"{i}:{level}" in state  # noqa: E731

    run = uuid.uuid4().hex[:8]
    email = f"clario.eval.{run}@example.com"
    password = secrets.token_urlsafe(16) + "A1!"
    auth_h = {"apikey": KEY, "Content-Type": "application/json"}
    pacer = Pacer()
    stopped = None

    todo = [i for i in range(len(ARTICLES)) if not all(have(i, lv) for lv in LEVELS)]
    print(f"Tag {tag}: {len(ARTICLES) - len(todo)}/{len(ARTICLES)} articles already done, {len(todo)} to do")
    texts = {}
    with httpx.Client(timeout=170) as c:
        c.post(f"{URL}/auth/v1/signup", headers=auth_h, json={"email": email, "password": password})
        r = c.post(f"{URL}/auth/v1/token?grant_type=password", headers=auth_h,
                   json={"email": email, "password": password})
        token = r.json().get("access_token")
        if not token:
            sys.exit("Could not log in the throwaway eval user.")
        rest = {"apikey": KEY, "Authorization": f"Bearer {token}"}
        try:
            for i in todo:
                art = ARTICLES[i]
                url = f"{art['url']}#clario-eval-{tag}"
                label = f"[{i + 1:2}/{len(ARTICLES)}] {art['category']:<13}"
                cached = cached_levels(c, rest, url)
                first = LEVELS[i % 3]
                opened = None  # (data, first answer seconds) of the level opened first
                if not have(i, first):
                    gen = first not in cached
                    missing_bg = len(set(LEVELS) - cached - {first}) if gen else 0
                    s, d, t = explain_with_backoff(c, token, art, url, first, pacer, gen, missing_bg)
                    if s != 200:
                        print(f"{label} HTTP {s} {d.get('error', '')} - left for the next run")
                        continue
                    opened = (d, t if not d.get("cached") else None)
                    print(f"{label} opened {first:<12} "
                          + (f"first answer {t:5.1f}s" if opened[1] is not None else "(was cached)")
                          + f"  based_on={d.get('based_on')}")
                # wait for the background levels (polling is free)
                for _ in range(30):
                    if cached_levels(c, rest, url) >= set(LEVELS):
                        break
                    time.sleep(GEMINI_GAP_S)
                cached = cached_levels(c, rest, url)
                for level in LEVELS:
                    if have(i, level):
                        continue
                    s, d2, t = explain_with_backoff(c, token, art, url, level, pacer, level not in cached)
                    if s != 200:
                        print(f"{label} {level}: HTTP {s} {d2.get('error', '')} - left for the next run")
                        continue
                    if opened and level == first:
                        entry = {"response": opened[0], "first_answer_s": opened[1], "cache_hit_s": t}
                    elif d2.get("cached"):
                        entry = {"response": d2, "first_answer_s": None, "cache_hit_s": t}
                    else:  # the background had not made it: this call generated it
                        entry = {"response": d2, "first_answer_s": t, "cache_hit_s": None}
                    state[f"{i}:{level}"] = entry
                save_state()
        except DailyLimit as e:
            stopped = f"stopped: {e} - run again later to resume"
            print(stopped)
        finally:
            save_state()
            texts = source_texts(tag)
            c.post(f"{URL}/functions/v1/delete-account", headers={**rest, "Content-Type": "application/json"},
                   json={"confirm": True})

    responses = {}
    for key, entry in state.items():
        i, level = key.split(":")
        responses[(int(i), level)] = (entry["response"], entry["first_answer_s"], entry["cache_hit_s"])
    completed = sum(all(have(i, lv) for lv in LEVELS) for i in range(len(ARTICLES)))
    rows = []

    # ---------------------------------------------------------------- metrics
    for (i, level), (d, t_first, t_cache) in sorted(responses.items()):
        art = ARTICLES[i]
        url = f"{art['url']}#clario-eval-{tag}"
        source = f"Title: {art['title']}\n\n{texts.get(url, '')}" if d.get("based_on") == "full_article" else \
            f"Title: {art['title']}\nDescription: {art.get('description') or ''}"
        summary = d.get("summary", "").replace(LIMITED_SENTENCE, "").strip()
        t = PROMPTS["levels"][level]["targets"]
        words = count_words(summary)
        n_total, n_ok = faithfulness(d, source)
        rows.append({
            "article": i + 1, "category": art["category"], "source": art.get("source") or "", "level": level,
            "based_on": d.get("based_on"), "quality": d.get("quality"),
            "fk_grade": round(textstat.flesch_kincaid_grade(summary), 2),
            "flesch_reading_ease": round(textstat.flesch_reading_ease(summary), 2),
            "summary_words": words, "target_words": f"{t['summary_min_words']}-{t['summary_max_words']}",
            "within_target_25pct": t["summary_min_words"] * 0.75 <= words <= t["summary_max_words"] * 1.25,
            "tldr_words": count_words(d.get("tldr", "")),
            "numbers_total": n_total, "numbers_in_source": n_ok,
            "number_faithfulness_pct": round(100 * n_ok / n_total, 1) if n_total else 100.0,
            "first_answer_s": round(t_first, 2) if t_first is not None else "",
            "cache_hit_s": round(t_cache, 2) if t_cache is not None else "",
        })

    if not rows:
        sys.exit(f"No results yet (articles completed: 0/{len(ARTICLES)}) - run again later.")
    csv_path = OUT / "summary_evaluation.csv"
    with csv_path.open("w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(rows[0].keys()))
        w.writeheader()
        w.writerows(rows)

    # ---------------------------------------------------------------- averages per level
    def avg(level, key, only=None):
        vals = [r[key] for r in rows if r["level"] == level and r[key] != "" and (only is None or only(r))]
        return statistics.mean(vals) if vals else float("nan")

    full = lambda r: r["based_on"] == "full_article"  # noqa: E731
    secs = lambda v, dp: "-" if v != v else f"{v:.{dp}f}s"  # noqa: E731  (nan = no fresh generation timed)
    print(f"\nPrompt version {PROMPTS['version']}, tag {tag}")
    print(f"Articles completed successfully (all 3 levels): {completed}/{len(ARTICLES)}"
          + ("" if completed == len(ARTICLES) else "  -> run the script again to finish the rest"))
    header = (f"{'level':<13}{'n':>3}{'FK grade':>10}{'target':>8}{'Flesch RE':>11}{'words':>7}{'target':>9}"
              f"{'in +-25%':>10}{'numbers ok':>12}{'1st answer':>12}{'cache hit':>11}{'flagged':>9}")
    print(header)
    print("-" * len(header))
    summary = {}
    for level in LEVELS:
        lv = [r for r in rows if r["level"] == level]
        t = PROMPTS["levels"][level]["targets"]
        within = 100 * sum(r["within_target_25pct"] for r in lv if full(r)) / max(1, sum(1 for r in lv if full(r)))
        n_total = sum(r["numbers_total"] for r in lv)
        faith = 100 * sum(r["numbers_in_source"] for r in lv) / n_total if n_total else 100.0
        summary[level] = avg(level, "fk_grade")
        print(f"{level:<13}{len(lv):>3}{avg(level, 'fk_grade'):>10.1f}{GRADE_TARGET[level]:>8}"
              f"{avg(level, 'flesch_reading_ease'):>11.1f}{avg(level, 'summary_words', full):>7.0f}"
              f"{t['summary_min_words']:>5}-{t['summary_max_words']:<3}{within:>9.0f}%{faith:>11.1f}%"
              f"{secs(avg(level, 'first_answer_s'), 1):>12}{secs(avg(level, 'cache_hit_s'), 2):>11}"
              f"{sum(r['quality'] == 'flagged' for r in lv):>9}")
    print("(words / in +-25 %: full-article explanations only; preview-only ones are allowed to be shorter)")

    b, i_, e = (summary[x] for x in LEVELS)
    differ = (i_ - b) >= MIN_GRADE_GAP and (e - i_) >= MIN_GRADE_GAP
    print(f"\n[{'PASS' if differ else 'FAIL'}] levels differ clearly: FK grade {b:.1f} < {i_:.1f} < {e:.1f} "
          f"(gap >= {MIN_GRADE_GAP} each)")

    chart(rows, OUT / "readability_by_level.png")
    print(f"\nWrote {csv_path.relative_to(ROOT)} and {(OUT / 'readability_by_level.png').relative_to(ROOT)}")
    if stopped:
        print(stopped)
    sys.exit(0 if differ and completed == len(ARTICLES) else 1)


def chart(rows, path):
    """Mean FK grade per level (bars, ordinal blue ramp) + each article (dots) + target range (dashed)."""
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt

    colors = ["#84b9f3", "#257de0", "#0f4a96"]  # blue 250 / 450 / 650: light -> dark = simple -> expert
    targets = [(6, 8), (9, 11), (12, None)]
    ink, ink2, grid, target_ink = "#191919", "#666666", "#e6e6e6", "#ec4647"
    fig, ax = plt.subplots(figsize=(7.5, 4.6), dpi=160)
    for side in ("top", "right", "left"):
        ax.spines[side].set_visible(False)
    ax.spines["bottom"].set_color(ink2)
    ax.yaxis.grid(True, color=grid, linewidth=0.8)
    ax.set_axisbelow(True)
    labels = []
    for x, level in enumerate(LEVELS):
        vals = [r["fk_grade"] for r in rows if r["level"] == level]
        mean = statistics.mean(vals)
        ax.bar(x, mean, width=0.5, color=colors[x], zorder=2)
        jitter = [(k % 5 - 2) * 0.045 for k in range(len(vals))]
        ax.scatter([x + j for j in jitter], vals, s=16, color="white", edgecolors=ink, linewidths=0.7, zorder=3)
        lo, hi = targets[x]
        for y in (lo, hi):
            if y is not None:
                ax.hlines(y, x - 0.36, x + 0.36, colors=target_ink, linestyles=(0, (3, 2)), linewidth=1.4, zorder=4)
        ax.text(x + 0.38, lo if hi is None else (lo + hi) / 2, f"target {GRADE_TARGET[level]}", ha="left",
                va="center", color=ink2, fontsize=8)
        labels.append(level.capitalize() + chr(10) + f"mean {mean:.1f}")
    ax.set_xticks(range(3), labels, color=ink)
    ax.set_xlim(-0.5, 2.85)
    ax.tick_params(axis="both", length=0, colors=ink2)
    ax.set_ylabel("Flesch-Kincaid grade (summary)", color=ink2)
    ax.set_ylim(0, max(17, max(r["fk_grade"] for r in rows) + 1.5))
    ax.set_title(f"Readability grade per level (bars = mean, dots = {sum(r['level'] == 'beginner' for r in rows)} articles, "
                 f"dashed = target)", color=ink, fontsize=10, loc="left")
    fig.tight_layout()
    fig.savefig(path)
    plt.close(fig)


if __name__ == "__main__":
    main()
