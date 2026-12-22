"""
predict.py - Clickbait check for one headline.

    from predict import predict
    predict("You Won't Believe What This Cat Did Next")
    -> {"label": "Clickbait", "confidence": 0.98}
"""
import json
import os

import joblib

import clickbait_text  # noqa: F401  (needed so joblib can unpickle the pipeline)

MODELS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models")

with open(os.path.join(MODELS_DIR, "config.json")) as f:
    CONFIG = json.load(f)

MODEL = joblib.load(os.path.join(MODELS_DIR, CONFIG["model_file"]))


def predict(text):
    p = float(MODEL.predict_proba([str(text)])[0][1])  # probability of clickbait
    label = "Clickbait" if p >= CONFIG["threshold"] else "Not Clickbait"
    return {"label": label, "confidence": round(p if label == "Clickbait" else 1 - p, 4)}


if __name__ == "__main__":
    print(f"Model: {CONFIG['best_model']}")
    for t in ["You Won't Believe What This Cat Did Next",
              "17 Photos That Prove Dogs Are Better Than People",
              "This One Trick Will Change The Way You Cook Forever",
              "Federal Reserve raises interest rates by a quarter point",
              "Pakistan and India agree to resume talks on water dispute",
              "Apple reports record quarterly revenue of $124 billion"]:
        print(f"{predict(t)}  <-  {t}")
