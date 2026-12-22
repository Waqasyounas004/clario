"""clickbait_text.py - Headline cleaning shared by training and prediction (must stay identical).
Kept in its own module so the saved pipeline can be unpickled by predict.py and the backend."""
import re

URL_RE = re.compile(r"https?://\S+|www\.\S+")
HTML_RE = re.compile(r"<[^>]+>")


def clean_headline(text):
    """Lowercase, remove URLs / HTML, normalise quotes and spaces. Keeps numbers and stopwords."""
    text = URL_RE.sub(" ", str(text))
    text = HTML_RE.sub(" ", text)
    text = text.replace("â€™", "'").replace("â€˜", "'").replace("â€œ", '"').replace("â€", '"')
    return " ".join(text.lower().split())
