"""Clickbait model (ml/clickbait/predict.py), loaded once at server start."""
from ..core.config import CLICKBAIT_DIR
from .model_loader import load_predict

_predict = None


def load_model():
    global _predict
    if _predict is None:
        _predict = load_predict(CLICKBAIT_DIR, "clickbait_predict")
    return _predict


def detect(headline: str) -> dict:
    """Return {"label": "Clickbait"/"Not Clickbait", "confidence": float}.
    The model was trained on headlines only, so pass the title (not the description)."""
    return load_model()(headline)
