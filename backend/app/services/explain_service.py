"""
explain_service.py - Explain a news article with Google Gemini at 3 reading levels.

Steps:
1. Get the article text: download the page and extract the main text (trafilatura).
   If that fails (site blocks bots, paywall ...), use the title + description from the news API.
2. Ask Gemini to explain it for the chosen level. Gemini must answer in a fixed JSON shape.
3. Cache the answer, so the same article + level never uses the free daily quota twice.

The API key is never logged or returned in error messages.
"""
import hashlib
import ipaddress
import json
import logging
import os
import re
import socket
import threading
import time
from pathlib import Path
from urllib.parse import urlparse

import httpx
import trafilatura

from ..core.config import (EXPLAIN_CACHE_SECONDS, GEMINI_API_KEY, GEMINI_FALLBACK_MODEL,
                           GEMINI_MODEL)

log = logging.getLogger("clario.explain")

GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
MAX_ARTICLE_CHARS = 12000      # enough for a full news story, keeps requests small
MIN_FULL_TEXT_CHARS = 400      # less than this = extraction failed, use the summary instead
RETRY_STATUS = {429, 500, 502, 503, 504}
BROWSER_HEADERS = {"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
                                 "(KHTML, like Gecko) Chrome/120.0 Safari/537.36"}


class ExplainError(Exception):
    """Explanation failed. The message is safe to show to the user."""


# ---------------------------------------------------------------- prompts (shared)
# The same prompt file as the explain-article Edge Function - change the prompts there only.
# For a deployment without the supabase/ folder, copy the JSON and set EXPLAIN_PROMPTS_FILE.
PROMPTS_FILE = Path(os.getenv("EXPLAIN_PROMPTS_FILE") or
                    Path(__file__).resolve().parents[3] / "supabase" / "functions" / "_shared" / "explain_prompts.json")
PROMPTS = json.loads(PROMPTS_FILE.read_text(encoding="utf-8"))
PROMPT_VERSION = PROMPTS["version"]
LIMITED_SENTENCE = PROMPTS["limited_sentence"]
LENGTH_TOLERANCE = 0.25
IMPACT_AREAS = PROMPTS["impact_areas"]            # political, economic, social, environmental
NO_IMPACT = PROMPTS["no_impact_sentence"]

RESPONSE_SCHEMA = {
    "type": "OBJECT",
    "properties": {
        "tldr": {"type": "STRING"},
        "summary": {"type": "STRING"},
        "key_points": {"type": "ARRAY", "items": {"type": "STRING"}},
        "hard_words": {
            "type": "ARRAY",
            "items": {"type": "OBJECT",
                      "properties": {"word": {"type": "STRING"}, "meaning": {"type": "STRING"}},
                      "required": ["word", "meaning"]},
        },
        "why_it_matters": {"type": "STRING"},
        "impact": {"type": "OBJECT",
                   "properties": {a: {"type": "STRING"} for a in IMPACT_AREAS},
                   "required": IMPACT_AREAS},
    },
    "required": ["tldr", "summary", "key_points", "hard_words", "why_it_matters", "impact"],
}


def _fill(template, values):
    return re.sub(r"\{(\w+)\}", lambda m: str(values.get(m.group(1), m.group(0))), template)


def build_prompt(level, article_text, based_on, retry_issues=()):
    """Same structure as buildPrompt() in supabase/functions/_shared/explain_prompts.ts."""
    targets = PROMPTS["levels"][level]["targets"]
    parts = [
        "\n".join(PROMPTS["common"]),
        "\n".join(PROMPTS["limited"]) if based_on == "summary" else "",
        "\n".join(_fill(r, targets) for r in PROMPTS["levels"][level]["rules"]),
        (PROMPTS["retry_header"] + "\n" + "\n".join(retry_issues)) if retry_issues else "",
        f"=== ARTICLE START ===\n{article_text}\n=== ARTICLE END ===",
    ]
    return "\n\n".join(p for p in parts if p)


# ---------------------------------------------------------------- quality checks (same as the Edge Function)
_NUMBER_WORDS = {
    "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8",
    "nine": "9", "ten": "10", "eleven": "11", "twelve": "12", "thirteen": "13", "fourteen": "14",
    "fifteen": "15", "sixteen": "16", "seventeen": "17", "eighteen": "18", "nineteen": "19", "twenty": "20",
    "thirty": "30", "forty": "40", "fifty": "50", "hundred": "100", "thousand": "1000", "first": "1",
    "second": "2", "third": "3", "fourth": "4", "fifth": "5", "half": "50", "dozen": "12",
}


def count_words(s):
    return len([w for w in s.split() if re.search(r"[^\W_]", w)])


def numbers_in(s):
    out = []
    for m in re.finditer(r"\d+(?:[.,]\d+)*", s):
        n = re.sub(r",(?=\d{3}\b)", "", m.group(0))
        if "." in n:
            n = n.rstrip("0").rstrip(".")
        out.append(n)
    return out


def _source_numbers(source):
    known = set()
    for n in numbers_in(source):
        known.add(n)
        for part in re.split(r"[.,]", n):
            known.add(part.lstrip("0") or "0")
    for w in re.findall(r"[^\W\d_]+", source.lower()):
        if w in _NUMBER_WORDS:
            known.add(_NUMBER_WORDS[w])
    return known


def check_quality(result, source, level, based_on):
    """Returns (codes, retry_issues). codes are safe to log; retry_issues may contain article numbers."""
    t = PROMPTS["levels"][level]["targets"]
    known = _source_numbers(source)
    output = "\n".join([result["tldr"], result["summary"], *result["key_points"], result["why_it_matters"],
                        *(w["meaning"] for w in result["hard_words"]),
                        *result.get("impact", {}).values()]).replace(LIMITED_SENTENCE, "")
    unknown = [n for n in dict.fromkeys(numbers_in(output)) if n not in known and (n.lstrip("0") or "0") not in known]
    summary_words, tldr_words = count_words(result["summary"]), count_words(result["tldr"])
    lo = int(t["summary_min_words"] * (1 - LENGTH_TOLERANCE))
    hi = -(-t["summary_max_words"] * (1 + LENGTH_TOLERANCE) // 1)
    tldr_hi = -(-t["tldr_max_words"] * (1 + LENGTH_TOLERANCE) // 1)
    codes, issues = [], []
    if unknown:
        codes.append("numbers")
        issues.append(_fill(PROMPTS["issue_numbers"], {"numbers": ", ".join(unknown[:10])}))
    if based_on == "full_article" and summary_words < lo:
        codes.append("summary_short")
        issues.append(_fill(PROMPTS["issue_summary_short"], {"words": summary_words, "min": t["summary_min_words"]}))
    if summary_words > hi:
        codes.append("summary_long")
        issues.append(_fill(PROMPTS["issue_summary_long"], {"words": summary_words, "max": t["summary_max_words"]}))
    if not tldr_words or tldr_words > tldr_hi:
        codes.append("tldr_long")
        issues.append(_fill(PROMPTS["issue_tldr_long"], {"words": tldr_words, "max": t["tldr_max_words"]}))
    return codes, issues


# ---------------------------------------------------------------- caches
_lock = threading.Lock()
_explain_cache = {}   # (article key, level) -> (time, result)
_text_cache = {}      # url -> (time, text or "")  - so the 3 levels download the page once


def _cache_get(cache, key):
    with _lock:
        hit = cache.get(key)
        if hit and time.time() - hit[0] < EXPLAIN_CACHE_SECONDS:
            return hit[1]
        return None


def _cache_put(cache, key, value):
    with _lock:
        if len(cache) > 1000:               # simple size limit: drop the oldest half
            for k, _ in sorted(cache.items(), key=lambda kv: kv[1][0])[:500]:
                cache.pop(k, None)
        cache[key] = (time.time(), value)


# ---------------------------------------------------------------- article text
def _is_public_url(url):
    """Only download from public websites - never from this computer or a private network."""
    try:
        host = urlparse(url).hostname
        if not host:
            return False
        for info in socket.getaddrinfo(host, None):
            ip = ipaddress.ip_address(info[4][0])
            if ip.is_private or ip.is_loopback or ip.is_link_local or ip.is_reserved or ip.is_multicast:
                return False
        return True
    except (OSError, ValueError):
        return False


def _download_full_text(url):
    cached = _cache_get(_text_cache, url)
    if cached is not None:
        return cached
    text = ""
    if not _is_public_url(url):
        _cache_put(_text_cache, url, text)
        return text
    try:
        r = httpx.get(url, headers=BROWSER_HEADERS, timeout=10.0, follow_redirects=True)
        if r.status_code == 200 and "html" in r.headers.get("content-type", ""):
            text = trafilatura.extract(r.text, include_comments=False, include_tables=False) or ""
    except Exception as e:  # network error, bad page ... -> fall back to the summary
        log.info("Could not read article page (%s): %s", type(e).__name__, url)
    text = text.strip()[:MAX_ARTICLE_CHARS]
    _cache_put(_text_cache, url, text)
    return text


def _article_text(req):
    """Return (text for Gemini, "full_article" or "summary")."""
    if req.url:
        full = _download_full_text(req.url)
        if len(full) >= MIN_FULL_TEXT_CHARS:
            return f"Title: {req.title}\n\n{full}", "full_article"
    parts = [f"Title: {req.title}"]
    if req.description:
        parts.append(f"Description: {req.description}")
    if req.content and req.content != req.description:
        parts.append(f"Text preview: {req.content}")
    return "\n".join(parts), "summary"


UNAVAILABLE = "AI explanations aren't available right now. Please try again later."


# ---------------------------------------------------------------- Gemini
def _call_gemini(prompt):
    if not GEMINI_API_KEY:
        log.error("GEMINI_API_KEY is missing - AI explanations are off")
        raise ExplainError(UNAVAILABLE)
    body = {
        "contents": [{"role": "user", "parts": [{"text": prompt}]}],
        "generationConfig": {
            "temperature": 0.3,                       # factual, not creative
            "responseMimeType": "application/json",
            "responseSchema": RESPONSE_SCHEMA,
        },
    }
    headers = {"x-goog-api-key": GEMINI_API_KEY}
    models = [m for m in dict.fromkeys([GEMINI_MODEL, GEMINI_FALLBACK_MODEL]) if m]
    last_status = None
    for model in models:                      # main model, then the backup model
        for attempt in range(2):              # 1 retry per model for "busy" errors
            model_body = body
            if "lite" not in model:   # full Flash "thinks" for ~50 s by default - keep it short
                model_body = {**body, "generationConfig": {**body["generationConfig"],
                                                           "thinkingConfig": {"thinkingLevel": "low"}}}
            try:
                r = httpx.post(GEMINI_URL.format(model=model), headers=headers, json=model_body, timeout=45.0)
            except httpx.HTTPError as e:
                log.warning("Gemini %s request failed: %s", model, type(e).__name__)
                last_status = "network"
                break
            if r.status_code == 200:
                return _parse(r.json())
            last_status = r.status_code
            log.warning("Gemini %s returned HTTP %s", model, r.status_code)
            if r.status_code in (400, 401, 403):
                log.error("Gemini rejected the request (HTTP %s) - check the API key", r.status_code)
                raise ExplainError(UNAVAILABLE)
            if r.status_code not in RETRY_STATUS:
                break
            time.sleep(1.0)
    if last_status == 429:
        raise ExplainError("The AI is busy right now. Please try again in a few minutes.")
    raise ExplainError("The AI is busy right now. Please try again in a minute.")


def _parse(data):
    try:
        text = data["candidates"][0]["content"]["parts"][0]["text"]
        out = json.loads(text)
    except (KeyError, IndexError, TypeError, json.JSONDecodeError):
        reason = (data.get("candidates") or [{}])[0].get("finishReason") if isinstance(data, dict) else None
        log.warning("Unexpected Gemini answer (finishReason=%s)", reason)
        raise ExplainError("The AI could not explain this article. Please try another one.")
    summary = str(out.get("summary", "")).strip()
    tldr = str(out.get("tldr", "")).strip()
    if not tldr:
        m = re.match(r".*?[.!?](\s|$)", summary, re.S)
        tldr = (m.group(0) if m else summary).strip()[:300]
    return {
        "tldr": tldr,
        "summary": summary,
        "key_points": [str(p).strip() for p in out.get("key_points", []) if str(p).strip()],
        "hard_words": [{"word": str(w.get("word", "")).strip(), "meaning": str(w.get("meaning", "")).strip()}
                       for w in out.get("hard_words", []) if isinstance(w, dict) and w.get("word")],
        "why_it_matters": str(out.get("why_it_matters", "")).strip(),
        "impact": _impact(out.get("impact")),
    }


def _impact(raw):
    """Possible impact per area; a missing or empty area gets the 'no clear impact' sentence."""
    raw = raw if isinstance(raw, dict) else {}
    return {a: (str(raw.get(a) or "").strip()[:600] or NO_IMPACT) for a in IMPACT_AREAS}


# ---------------------------------------------------------------- public
def _generate_checked(level, text, based_on):
    """Generate, check, one stricter retry; returns (result, quality)."""
    result = _call_gemini(build_prompt(level, text, based_on))
    if not result["summary"]:
        raise ExplainError("The AI could not explain this article. Please try another one.")
    codes, issues = check_quality(result, text, level, based_on)
    attempts = 1
    if codes:
        attempts = 2
        try:
            second = _call_gemini(build_prompt(level, text, based_on, issues))
            if second["summary"]:
                codes2, _ = check_quality(second, text, level, based_on)
                if len(codes2) <= len(codes):
                    result, codes = second, codes2
        except ExplainError:
            pass  # keep the first answer, flagged
    # Codes and counts only - never article text.
    log.info("explain_quality version=%s level=%s based_on=%s attempts=%s issues=%s",
             PROMPT_VERSION, level, based_on, attempts, ",".join(codes) or "none")
    return result, ("flagged" if codes else "ok")


def explain(req):
    """Explain one article at req.level. Returns a dict matching ExplainResponse."""
    article_key = hashlib.md5((req.url or req.title).encode("utf-8")).hexdigest()
    cached = _cache_get(_explain_cache, (article_key, req.level, PROMPT_VERSION))
    if cached is not None:
        return {**cached, "cached": True}

    text, based_on = _article_text(req)
    result, quality = _generate_checked(req.level, text, based_on)
    if based_on == "summary" and "details are limited" not in result["summary"].lower():
        result["summary"] = f"{result['summary']} {LIMITED_SENTENCE}"

    result.update(level=req.level, based_on=based_on, prompt_version=PROMPT_VERSION, quality=quality)
    _cache_put(_explain_cache, (article_key, req.level, PROMPT_VERSION), result)
    return {**result, "cached": False}
