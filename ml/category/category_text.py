"""category_text.py - Text cleaning shared by training and prediction (must stay identical).
Kept in its own module so the saved pipeline can be unpickled by predict.py and the backend."""
import re

URL_RE = re.compile(r"https?://\S+|www\.\S+")
HTML_RE = re.compile(r"<[^>]+>")
# News agency tags ("Reuters - ", "(AP)", "AFP -") appear in every category, so they are noise
AGENCY_RE = re.compile(r"\(?\b(reuters|ap|afp|canadian press|spacedaily|space\.com)\b\)?\s*-", re.IGNORECASE)
AGENCY_PAREN_RE = re.compile(r"\((reuters|ap|afp)\)", re.IGNORECASE)


def clean_text(text):
    """Lowercase, remove URLs / HTML / agency tags / stray backslashes, collapse spaces."""
    text = URL_RE.sub(" ", str(text))
    text = HTML_RE.sub(" ", text)
    text = AGENCY_RE.sub(" ", text)
    text = AGENCY_PAREN_RE.sub(" ", text)
    text = text.replace("\\", " ")
    text = re.sub(r"&\w+;|#\d+;", " ", text)  # leftover HTML entities in AG News
    return " ".join(text.lower().split())
