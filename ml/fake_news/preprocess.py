"""
preprocess.py - Text cleaning shared by training AND prediction (must stay identical).

Steps: lowercase -> remove URLs -> remove HTML -> remove punctuation & numbers
       -> tokenize -> remove English stopwords (NLTK) -> lemmatize (WordNet)
"""
import re
from functools import lru_cache

import nltk

# Download NLTK resources once (quiet if already present)
for _res, _path in (("stopwords", "corpora/stopwords"), ("wordnet", "corpora/wordnet"),
                    ("omw-1.4", "corpora/omw-1.4")):
    try:
        nltk.data.find(_path)
    except LookupError:
        try:
            nltk.data.find(_path + ".zip")
        except LookupError:
            if not nltk.download(_res, quiet=True):
                raise RuntimeError(f"Could not download NLTK resource '{_res}'")

from nltk.corpus import stopwords  # noqa: E402
from nltk.stem import WordNetLemmatizer  # noqa: E402

STOPWORDS = set(stopwords.words("english"))
_lemmatizer = WordNetLemmatizer()

# Settings saved into config.json so the backend knows what was done
PREPROCESS_SETTINGS = {
    "lowercase": True,
    "remove_urls": True,
    "remove_html": True,
    "remove_punctuation_and_numbers": True,
    "remove_source_datelines": True,
    "style_tokens": "'!' -> exclmark, '?' -> qmark, ALL-CAPS word -> allcapsword (max 5 each, placed first)",
    "stopwords": "nltk english",
    "lemmatizer": "wordnet",
    "min_token_length": 2,
}

URL_RE = re.compile(r"https?://\S+|www\.\S+")
HTML_RE = re.compile(r"<[^>]+>")
# Agency datelines like "WASHINGTON (Reuters) -" give away the label in WELFake, so remove them
DATELINE_RE = re.compile(r"\((reuters|ap|afp)\)", re.IGNORECASE)
NON_ALPHA_RE = re.compile(r"[^a-z\s]")
ALLCAPS_RE = re.compile(r"\b[A-Z]{3,}\b")
MAX_STYLE = 5  # cap each style marker so long articles don't flood the tokens


@lru_cache(maxsize=200_000)
def _lemma(word):
    return _lemmatizer.lemmatize(word)


def style_tokens(text):
    """Writing-style signals that are lost after lowercasing / removing punctuation.
    Clickbait and fake news often use '!!!', '?' and SHOUTING words."""
    return (["exclmark"] * min(text.count("!"), MAX_STYLE)
            + ["qmark"] * min(text.count("?"), MAX_STYLE)
            + ["allcapsword"] * min(len(ALLCAPS_RE.findall(text)), MAX_STYLE))


def clean_tokens(text):
    """Return the list of cleaned tokens for one document (style tokens first)."""
    text = str(text)
    text = URL_RE.sub(" ", text)
    text = HTML_RE.sub(" ", text)
    text = DATELINE_RE.sub(" ", text)
    style = style_tokens(text)                  # before lowercasing / removing punctuation
    text = NON_ALPHA_RE.sub(" ", text.lower())  # drops punctuation, numbers, #, @, emojis
    return style + [_lemma(w) for w in text.split() if w not in STOPWORDS and len(w) >= 2]


def light_clean(text):
    """Light cleaning for character n-grams: remove URLs, HTML and agency datelines,
    but KEEP case and punctuation (they carry writing-style signals)."""
    text = URL_RE.sub(" ", str(text))
    text = HTML_RE.sub(" ", text)
    text = DATELINE_RE.sub(" ", text)
    return " ".join(text.split())


def clean_corpus(texts):
    """Clean a list/Series of texts."""
    return [clean_tokens(t) for t in texts]
