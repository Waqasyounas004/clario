"""
predict.py - News category for one text (title + short description works best).

    from predict import predict
    predict("Manchester United beat Liverpool 2-1 in Premier League thriller")
    -> {"category": "sports", "confidence": 0.97, "top3": [...]}
"""
import json
import os

import joblib

import category_text  # noqa: F401  (needed so joblib can unpickle the pipeline)

MODELS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "models")

with open(os.path.join(MODELS_DIR, "config.json")) as f:
    CONFIG = json.load(f)

MODEL = joblib.load(os.path.join(MODELS_DIR, CONFIG["model_file"]))


def predict(text):
    proba = MODEL.predict_proba([str(text)])[0]
    ranked = sorted(zip(MODEL.classes_, proba), key=lambda x: x[1], reverse=True)
    return {"category": ranked[0][0],
            "confidence": round(float(ranked[0][1]), 4),
            "top3": [{"category": c, "confidence": round(float(p), 4)} for c, p in ranked[:3]]}


if __name__ == "__main__":
    print(f"Model: {CONFIG['best_model']}")
    for t in ["Manchester United beat Liverpool 2-1 in Premier League thriller",
              "Apple unveils new iPhone with faster chip and better camera",
              "Stock markets fall as inflation fears grow",
              "Senate passes new immigration bill after long debate",
              "NASA telescope discovers water vapour on distant planet",
              "Taylor Swift announces new world tour dates",
              "New study links daily walking to lower risk of heart disease",
              "Universities raise tuition fees for international students",
              "10 best beaches to visit in Europe this summer",
              "UN warns of humanitarian crisis as conflict spreads in Sudan"]:
        r = predict(t)
        print(f"{r['category']:<14} {r['confidence']:.2f}  <-  {t}")
