"""
news_service.py - Fetch news from GNews (main) and NewsAPI (backup).

- Both APIs are converted to ONE article format.
- provider="auto": GNews first, NewsAPI only if GNews fails or returns nothing.
- provider="both": merge both and remove duplicates.
- Results are cached in memory (NEWS_CACHE_SECONDS) to save the free daily quota.
- API keys are never logged or returned in error messages.
"""
import hashlib
import logging
import re
import time

import httpx

from ..core.config import GNEWS_API_KEY, NEWS_CACHE_SECONDS, NEWSAPI_ENABLED, NEWSAPI_KEY
from ..core.countries import COUNTRIES

log = logging.getLogger("clario.news")
logging.getLogger("httpx").setLevel(logging.WARNING)  # httpx would log URLs containing the key

GNEWS_URL = "https://gnews.io/api/v4"
NEWSAPI_URL = "https://newsapi.org/v2"
TIMEOUT = httpx.Timeout(10.0)

# Categories the app can ask for (GNews names). NewsAPI has no world/nation -> general.
CATEGORIES = ["general", "world", "nation", "business", "technology",
              "entertainment", "sports", "science", "health"]
NEWSAPI_CATEGORY = {"world": "general", "nation": "general"}


class ProviderError(Exception):
    """A news provider failed (message is safe to show: no keys inside)."""


# ---------------------------------------------------------------- helpers
def _article_id(url):
    return hashlib.md5(url.encode("utf-8")).hexdigest()[:16]


def _source_name(name):
    """Some sources send their URL as the name ("https://ippmedia.co.tz/") -> "ippmedia.co.tz"."""
    if not name:
        return None
    name = name.strip()
    if name.startswith(("http://", "https://", "www.")):
        name = re.sub(r"^https?://", "", name)
        name = re.sub(r"^www\.", "", name).strip("/")
    return name


def _norm_title(title):
    """Normalized title used to detect the same story from two APIs."""
    title = re.sub(r"\s+-\s+[^-]+$", "", title or "")  # NewsAPI adds " - Source Name"
    return re.sub(r"[^a-z0-9]", "", title.lower())


def _dedupe(articles):
    seen, out = set(), []
    for a in articles:
        keys = {a["url"], _norm_title(a["title"])}
        if seen & keys:
            continue
        seen |= keys
        out.append(a)
    return out


def _get(url, params=None, headers=None, provider=""):
    try:
        r = httpx.get(url, params=params, headers=headers, timeout=TIMEOUT)
    except httpx.HTTPError:
        raise ProviderError(f"{provider}: network error / timeout")
    if r.status_code != 200:
        # Provider messages explain quota / bad key etc. and never contain our key
        try:
            body = r.json()
            msg = body.get("message") or body.get("errors") or ""
        except ValueError:
            msg = ""
        raise ProviderError(f"{provider}: HTTP {r.status_code} {msg}".strip())
    return r.json()


# ---------------------------------------------------------------- GNews
# GNews' country filter is weak for category headlines (e.g. Sports + Pakistan returns mostly international
# stories). For these tabs with a country chosen, search "<Country>" AND <topic words> instead.
COUNTRY_TOPIC_QUERY = {
    "business": "(business OR economy)",
    "technology": "(technology OR tech)",
    "entertainment": "(entertainment OR showbiz OR film OR music)",
    "sports": "(sports OR cricket OR football)",
    "science": "(science OR research)",
    "health": "(health OR hospital OR disease)",
}
MIN_COUNTRY_RESULTS = 3  # fewer than this -> fall back to the normal category headlines


def country_topic_query(category, country):
    """Search query for a category tab in one country, or None when the normal headlines are used."""
    name = COUNTRIES.get(country or "")
    topic = COUNTRY_TOPIC_QUERY.get(category)
    return f'"{name}" AND {topic}' if name and topic else None


def fetch_gnews(category="general", country=None, query=None, max_results=10, lang="en"):
    if not GNEWS_API_KEY:
        raise ProviderError("gnews: no API key configured")
    if not query:
        q = country_topic_query(category, country)
        if q:
            params = {"lang": lang, "max": max_results, "q": q, "sortby": "publishedAt", "apikey": GNEWS_API_KEY}
            articles = _gnews_articles(_get(f"{GNEWS_URL}/search", params=params, provider="gnews"))
            if len(articles) >= MIN_COUNTRY_RESULTS:
                return articles
    params = {"lang": lang, "max": max_results, "apikey": GNEWS_API_KEY}
    if country:
        params["country"] = country
    if query:
        endpoint = f"{GNEWS_URL}/search"
        params["q"] = query
    else:
        endpoint = f"{GNEWS_URL}/top-headlines"
        params["category"] = category
    return _gnews_articles(_get(endpoint, params=params, provider="gnews"))


def _gnews_articles(data):
    out = []
    for a in data.get("articles", []):
        if not a.get("url") or not a.get("title"):
            continue
        src = a.get("source") or {}
        out.append({
            "id": _article_id(a["url"]),
            "title": a["title"].strip(),
            "description": a.get("description"),
            "content": a.get("content"),
            "url": a["url"],
            "image": a.get("image"),
            "published_at": a.get("publishedAt"),
            "source": {"name": _source_name(src.get("name")), "url": src.get("url")},
            "provider": "gnews",
        })
    return out


# ---------------------------------------------------------------- NewsAPI
def fetch_newsapi(category="general", country=None, query=None, max_results=10, lang="en"):
    if not NEWSAPI_ENABLED:
        # NewsAPI's free (Developer) plan only allows requests from localhost -> off in production.
        raise ProviderError("newsapi: disabled (NEWSAPI_ENABLED=false)")
    if not NEWSAPI_KEY:
        raise ProviderError("newsapi: no API key configured")
    headers = {"X-Api-Key": NEWSAPI_KEY}  # key in header, not in the URL
    if not query and country and country != "us":
        # NewsAPI top-headlines (free plan) returns nothing for most countries (e.g. pk),
        # so search recent articles that mention the country instead
        query = COUNTRIES.get(country, country)
        if category not in ("general", "world", "nation"):
            query = f"{query} {category}"
    if query:
        endpoint = f"{NEWSAPI_URL}/everything"
        params = {"q": query, "language": lang, "sortBy": "publishedAt", "pageSize": max_results}
    else:
        endpoint = f"{NEWSAPI_URL}/top-headlines"
        params = {"category": NEWSAPI_CATEGORY.get(category, category), "pageSize": max_results,
                  "country": "us"}
    data = _get(endpoint, params=params, headers=headers, provider="newsapi")

    out = []
    for a in data.get("articles", []):
        title, url = a.get("title"), a.get("url")
        if not url or not title or title == "[Removed]":
            continue
        src = a.get("source") or {}
        out.append({
            "id": _article_id(url),
            "title": re.sub(r"\s+-\s+[^-]+$", "", title).strip(),  # drop " - Source Name"
            "description": a.get("description"),
            "content": a.get("content"),
            "url": url,
            "image": a.get("urlToImage"),
            "published_at": a.get("publishedAt"),
            "source": {"name": _source_name(src.get("name")), "url": None},
            "provider": "newsapi",
        })
    return out


# ---------------------------------------------------------------- main entry
_cache = {}  # key -> (time, articles, providers_used)


def get_news(category="general", country=None, query=None, max_results=10, provider="auto"):
    """Returns (articles, providers_used, cached)."""
    key = (category, country, query, max_results, provider)
    hit = _cache.get(key)
    if hit and time.time() - hit[0] < NEWS_CACHE_SECONDS:
        return hit[1], hit[2], True

    args = dict(category=category, country=country, query=query, max_results=max_results)
    articles, used, errors = [], [], []

    order = {"gnews": [fetch_gnews], "newsapi": [fetch_newsapi],
             "auto": [fetch_gnews, fetch_newsapi], "both": [fetch_gnews, fetch_newsapi]}[provider]
    for fetch in order:
        try:
            got = fetch(**args)
        except ProviderError as e:
            log.warning(str(e))
            errors.append(str(e))
            continue
        if got:
            articles += got
            used.append(fetch.__name__.replace("fetch_", ""))
            if provider == "auto":  # GNews worked -> no need for the backup
                break

    if not articles and errors:
        raise ProviderError("; ".join(errors))

    articles = _dedupe(articles)[: max_results if provider != "both" else max_results * 2]
    _cache[key] = (time.time(), articles, used)
    return articles, used, False
