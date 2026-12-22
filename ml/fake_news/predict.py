"""
predict.py - Load the saved model(s) and predict Real / Fake for one text.

    from predict import predict
    predict("Some headline + short description")
    -> {"label": "Fake", "confidence": 0.87}

Uses the SAME preprocessing and features as training. If the best model is the
Ensemble, the fake-probabilities of its members are averaged (soft voting).
"""
import json
import os

import joblib
import numpy as np
from gensim.models import Word2Vec

import features  # noqa: F401  (needed so joblib can unpickle features.pkl)
from preprocess import clean_tokens

MODELS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models")

with open(os.path.join(MODELS_DIR, "config.json")) as f:
    CONFIG = json.load(f)

WV = Word2Vec.load(os.path.join(MODELS_DIR, "word2vec.model")).wv
MAX_LEN = CONFIG["lstm_max_len"]

# FAKE_NEWS_LSTM=false -> "light" ensemble (SVM + LR only): TensorFlow is never imported, which saves
# a lot of RAM on small free hosts (accuracy difference: see AUDIT.md Step 10a). Default: full ensemble.
USE_LSTM = os.getenv("FAKE_NEWS_LSTM", "true").strip().lower() not in ("0", "false", "no", "off")
ACTIVE_MEMBERS = [m for m in CONFIG["members"] if USE_LSTM or m["feature"] != "sequence"]

# Load every member model once (at import time, so API requests are fast)
MEMBERS = []
for m in ACTIVE_MEMBERS:
    path = os.path.join(MODELS_DIR, m["file"])
    if m["feature"] == "sequence":
        import tensorflow as tf
        MEMBERS.append((m, tf.keras.models.load_model(path)))
    else:
        MEMBERS.append((m, joblib.load(path)))

FEATS = None
if any(m["feature"] != "sequence" for m in ACTIVE_MEMBERS):
    FEATS = joblib.load(os.path.join(MODELS_DIR, "features.pkl"))


def _sequence(tokens):
    ids = [WV.key_to_index[w] + 1 for w in tokens if w in WV.key_to_index][:MAX_LEN]
    seq = np.zeros((1, MAX_LEN), dtype=np.int32)
    seq[0, :len(ids)] = ids
    return seq


def fake_probability(text):
    """Probability that the text is fake (label 1), averaged over the member models."""
    tokens = clean_tokens(text)
    X = FEATS.transform_all([tokens], [text], WV) if FEATS is not None else None
    probs = []
    for m, model in MEMBERS:
        if m["feature"] == "sequence":
            probs.append(float(model.predict(_sequence(tokens), verbose=0)[0][0]))
        else:
            probs.append(float(model.predict_proba(X[m["feature"]])[0][1]))
    return float(np.mean(probs))


def predict(text):
    p_fake = fake_probability(text)
    label = "Fake" if p_fake >= CONFIG["threshold"] else "Real"
    confidence = p_fake if label == "Fake" else 1 - p_fake
    return {"label": label, "confidence": round(confidence, 4)}


if __name__ == "__main__":
    examples = [
        "Federal Reserve raises interest rates by a quarter point to fight inflation",
        "SHOCKING: Celebrity secretly married alien, doctors HATE this one trick",
        "WHO says drinking hot water every 15 minutes kills the coronavirus",
    ]
    print(f"Model: {CONFIG['best_model']} ({', '.join(m['name'] for m in ACTIVE_MEMBERS)})")
    for t in examples:
        print(f"{predict(t)}  <-  {t}")
