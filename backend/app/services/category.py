"""News category model (ml/category/predict.py), loaded once at server start."""
from ..core.config import CATEGORY_DIR
from .model_loader import load_predict

# Below this confidence the model is guessing between several topics -> show "general"
MIN_CONFIDENCE = 0.35

_predict = None


def load_model():
    global _predict
    if _predict is None:
        _predict = load_predict(CATEGORY_DIR, "category_predict")
    return _predict


def classify_category(text: str) -> dict:
    """Return {"category", "confidence", "low_confidence", "top3"}.
    Works best with title + short description."""
    r = load_model()(text)
    low = r["confidence"] < MIN_CONFIDENCE
    return {"category": "general" if low else r["category"],
            "confidence": r["confidence"],
            "low_confidence": low,
            "top3": r["top3"]}
