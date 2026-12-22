"""GET /news - latest news from GNews / NewsAPI + fake news, clickbait and category analysis."""
import logging
import re
from typing import Literal, Optional

from fastapi import APIRouter, HTTPException, Query

from ..core.countries import normalize_country
from ..core.text import clean_text
from ..schemas.news import NewsResponse
from ..services import category as category_model
from ..services import classifier, clickbait, news_service

router = APIRouter(tags=["news"])
log = logging.getLogger("clario.news")


def _clean_query(q):
    """Remove characters that break the GNews query syntax (quotes, brackets, operators)."""
    if q is None:
        return None
    q = clean_text(q)  # same sanitizer as the app: invisible/control characters, extra spaces
    q = re.sub(r'["()\[\]{}<>\\]', " ", q)
    q = re.sub(r"\b(AND|OR|NOT)\b", " ", q)
    q = " ".join(q.split())
    if len(re.sub(r"[^\w]", "", q)) < 2:
        raise HTTPException(status_code=422, detail="Search text must contain at least 2 letters or numbers.")
    return q


def _analyze(article):
    """Run the 3 models on one article. A model error never breaks the whole feed."""
    text = classifier.article_text(article["title"], article.get("description"))
    try:
        if "analysis" not in article:
            article["analysis"] = classifier.classify(text)
        if "clickbait" not in article:
            article["clickbait"] = clickbait.detect(article["title"])  # headline only
        if "category" not in article:
            article["category"] = category_model.classify_category(text)
    except Exception:
        log.exception("Model analysis failed for article %s", article.get("id"))


@router.get("/news", response_model=NewsResponse)
def get_news(
    category: Literal["general", "world", "nation", "business", "technology",
                      "entertainment", "sports", "science", "health"] = "general",
    country: Optional[str] = Query(None, max_length=40,
                                   description="country code or name, e.g. pk, Pakistan, us, gb, in"),
    q: Optional[str] = Query(None, min_length=2, max_length=100, description="search keywords"),
    max: int = Query(10, ge=1, le=10, description="articles per request (free plans allow 10)"),
    provider: Literal["auto", "gnews", "newsapi", "both"] = "auto",
    analyze: bool = Query(True, description="run the fake news, clickbait and category models on each article"),
):
    """provider=auto -> GNews first, NewsAPI only if GNews fails or returns nothing."""
    try:
        country_code = normalize_country(country)
    except ValueError as e:
        raise HTTPException(status_code=422, detail=str(e))
    query = _clean_query(q)

    try:
        articles, used, cached = news_service.get_news(
            category=category, country=country_code, query=query, max_results=max, provider=provider)
    except news_service.ProviderError as e:
        log.warning("News providers failed: %s", e)  # details only in the server log
        raise HTTPException(status_code=502,
                            detail="News isn't available right now. Please try again in a few minutes.")

    if analyze:
        for a in articles:
            _analyze(a)   # cached articles are already analyzed (skipped inside)

    return {"count": len(articles), "providers_used": used, "cached": cached, "articles": articles}
