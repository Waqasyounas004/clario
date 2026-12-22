"""Shapes of the /explain request and response (AI explanation of a news article)."""
from typing import List, Literal, Optional

from pydantic import BaseModel, Field, field_validator

from ..core.text import clean_text, has_letter_or_digit, letter_count

Level = Literal["beginner", "intermediate", "expert"]


class ExplainRequest(BaseModel):
    title: str = Field(min_length=3, max_length=500, description="Article headline")
    description: Optional[str] = Field(None, max_length=3000, description="Short summary from the news API")
    content: Optional[str] = Field(None, max_length=10000, description="Content preview from the news API")
    url: Optional[str] = Field(None, max_length=2000,
                               description="Article link. If given, the full text is downloaded from it")
    level: Level = Field("beginner", description="beginner, intermediate or expert")

    @field_validator("title", "description", "content", "url", mode="before")
    @classmethod
    def clean(cls, v):
        # Runs BEFORE the length checks: invisible/control characters removed, whitespace collapsed.
        if not isinstance(v, str):
            return v
        return clean_text(v) or None

    @field_validator("title")
    @classmethod
    def title_has_words(cls, v):
        if letter_count(v) < 1:
            raise ValueError("title must contain letters, not only symbols or numbers")
        return v

    @field_validator("description", "content")
    @classmethod
    def ignore_symbol_only(cls, v):
        # Optional context from the news API: text without any letter or digit is ignored.
        return v if v and has_letter_or_digit(v) else None

    @field_validator("url")
    @classmethod
    def http_only(cls, v):
        if v and not v.lower().startswith(("http://", "https://")):
            raise ValueError("url must start with http:// or https://")
        return v


class HardWord(BaseModel):
    word: str
    meaning: str


class Impact(BaseModel):
    """Possible impact per area, based only on the article (or the 'no clear impact' sentence)."""
    political: str
    economic: str
    social: str
    environmental: str


class ExplainResponse(BaseModel):
    level: Level
    tldr: Optional[str] = Field(None, description="One-sentence headline summary (Step 8)")
    summary: str = Field(description="The explanation, written for the chosen level")
    key_points: List[str]
    hard_words: List[HardWord] = Field(description="Difficult words/terms with simple meanings")
    why_it_matters: str
    impact: Optional[Impact] = Field(None, description="Possible political / economic / social / environmental impact")
    based_on: Literal["full_article", "summary"] = Field(
        description="full_article = the article page was read; summary = only title/description were available")
    cached: bool = False
    prompt_version: Optional[int] = Field(None, description="Version of the shared explain prompts")
    quality: Optional[Literal["ok", "flagged"]] = Field(
        None, description="ok = passed the automatic checks; flagged = failed them after one stricter retry")
