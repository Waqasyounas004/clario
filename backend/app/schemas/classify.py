"""Shapes of the /classify, /clickbait and /category requests and responses."""
from typing import List

from pydantic import BaseModel, Field, field_validator

from ..core.text import clean_text, letter_count

# Same limits as the Flutter app (lib/core/constants/input_limits.dart: checkText*)
MIN_TEXT = 10      # characters, after cleaning
MAX_TEXT = 5000    # characters; a headline + description is far shorter
MIN_LETTERS = 3


class TextRequest(BaseModel):
    """Base request: the text must contain real words, not only symbols or numbers."""
    text: str = Field(min_length=MIN_TEXT, max_length=MAX_TEXT)

    @field_validator("text", mode="before")
    @classmethod
    def sanitize(cls, v):
        # Runs BEFORE the length check, so min/max apply to the cleaned text
        # (invisible and control characters removed, whitespace collapsed).
        return clean_text(v) if isinstance(v, str) else v

    @field_validator("text")
    @classmethod
    def must_contain_words(cls, v):
        if letter_count(v) < MIN_LETTERS:
            raise ValueError("text must contain at least 3 letters (real words, not only symbols or numbers)")
        return v


# ---------------------------------------------------------------- fake news
class Analysis(BaseModel):
    label: str = Field(description="Real or Fake")
    confidence: float = Field(description="0-1, how sure the model is about the label")


class ClassifyRequest(TextRequest):
    text: str = Field(min_length=MIN_TEXT, max_length=MAX_TEXT, description="Headline and/or short description")


class ClassifyResponse(Analysis):
    pass


# ---------------------------------------------------------------- clickbait
class ClickbaitAnalysis(BaseModel):
    label: str = Field(description="Clickbait or Not Clickbait")
    confidence: float = Field(description="0-1, how sure the model is about the label")


class ClickbaitRequest(TextRequest):
    text: str = Field(min_length=MIN_TEXT, max_length=MAX_TEXT, description="Headline (title) only")


class ClickbaitResponse(ClickbaitAnalysis):
    pass


# ---------------------------------------------------------------- category
class CategoryScore(BaseModel):
    category: str
    confidence: float


class CategoryAnalysis(CategoryScore):
    """category = politics, world, business, technology, science, entertainment, sports,
    health, education, lifestyle - or "general" when the model is not sure."""
    low_confidence: bool = Field(False, description="true when the top category is below the threshold "
                                                    "and 'general' is returned instead")
    top3: List[CategoryScore] = Field(description="3 most likely categories")


class CategoryRequest(TextRequest):
    text: str = Field(min_length=MIN_TEXT, max_length=MAX_TEXT, description="Title + short description")


class CategoryResponse(CategoryAnalysis):
    pass
