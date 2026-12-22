"""Fake news model (ml/fake_news/predict.py), loaded once at server start."""
import threading

from ..core.config import FAKE_NEWS_DIR
from .model_loader import load_predict

_lock = threading.Lock()
_predict = None


def load_model():
    """Loads the ensemble (SVM + LR + LSTM) into memory."""
    global _predict
    if _predict is None:
        _predict = load_predict(FAKE_NEWS_DIR, "fake_news_predict")
    return _predict


def classify(text: str) -> dict:
    """Return {"label": "Real"/"Fake", "confidence": float}."""
    predict = load_model()
    with _lock:  # the Keras model is not guaranteed to be thread-safe
        return predict(text)


def article_text(title, description):
    """The fake news model reads title + description (what the news APIs give us)."""
    return ". ".join(p.strip() for p in (title, description) if p and p.strip())
