"""Shapes of the /news response (what the Flutter app receives)."""
from typing import List, Optional

from pydantic import BaseModel, Field

from .classify import Analysis, CategoryAnalysis, ClickbaitAnalysis


class Source(BaseModel):
    name: Optional[str] = None
    url: Optional[str] = None


class Article(BaseModel):
    id: str
    title: str
    description: Optional[str] = None
    content: Optional[str] = None
    url: str
    image: Optional[str] = None
    published_at: Optional[str] = None
    source: Source
    provider: str = Field(description="gnews or newsapi")
    analysis: Optional[Analysis] = Field(None, description="fake news check (Real/Fake)")
    clickbait: Optional[ClickbaitAnalysis] = Field(None, description="clickbait check on the title")
    category: Optional[CategoryAnalysis] = Field(None, description="predicted news category")


class NewsResponse(BaseModel):
    count: int
    providers_used: List[str]
    cached: bool
    articles: List[Article]
