"""
train.py - Train and compare 4 clickbait classifiers, save the best one.

Features: word TF-IDF (1-2 grams) + character TF-IDF (2-5 grams), lowercased.
  - Stopwords are KEPT: clickbait relies on words like "you", "this", "will", "what".
  - Numbers are KEPT: "17 Things ...", "21 Photos ..." are typical clickbait.
  - Lowercased so the model cannot cheat on Title Case (most clickbait headlines in
    this dataset are Title Case, real news APIs are not).

Models: Logistic Regression, Naive Bayes, Linear SVM (calibrated), Random Forest.

    python train.py
"""
import json
import os
import time

import joblib
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt  # noqa: E402
import numpy as np  # noqa: E402
import pandas as pd  # noqa: E402
import seaborn as sns  # noqa: E402
from sklearn.calibration import CalibratedClassifierCV  # noqa: E402
from sklearn.ensemble import RandomForestClassifier  # noqa: E402
from sklearn.feature_extraction.text import TfidfVectorizer  # noqa: E402
from sklearn.linear_model import LogisticRegression  # noqa: E402
from sklearn.metrics import (accuracy_score, confusion_matrix, f1_score,  # noqa: E402
                             precision_score, recall_score)
from sklearn.model_selection import train_test_split  # noqa: E402
from sklearn.naive_bayes import MultinomialNB  # noqa: E402
from sklearn.pipeline import FeatureUnion, Pipeline  # noqa: E402
from sklearn.svm import LinearSVC  # noqa: E402

from load_data import load_clickbait  # noqa: E402
from clickbait_text import clean_headline  # noqa: E402

SEED = 42
np.random.seed(SEED)
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
MODELS_DIR = os.path.join(BASE_DIR, "models")
RESULTS_DIR = os.path.join(BASE_DIR, "results")
os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(RESULTS_DIR, exist_ok=True)

WORD_PARAMS = dict(ngram_range=(1, 2), min_df=2, max_features=50000, sublinear_tf=True,
                   token_pattern=r"(?u)\b\w+\b")          # keeps 1-letter words and numbers
CHAR_PARAMS = dict(analyzer="char_wb", ngram_range=(2, 5), min_df=3, max_features=50000,
                   sublinear_tf=True)


def make_features():
    """Word + character TF-IDF in one sklearn object (saved inside the model pipeline)."""
    return FeatureUnion([
        ("word", TfidfVectorizer(preprocessor=clean_headline, **WORD_PARAMS)),
        ("char", TfidfVectorizer(preprocessor=clean_headline, **CHAR_PARAMS)),
    ])


MODELS = {
    "Logistic Regression": LogisticRegression(max_iter=2000, C=4.0, random_state=SEED),
    "Naive Bayes": MultinomialNB(alpha=0.1),
    "SVM": CalibratedClassifierCV(LinearSVC(C=0.5, random_state=SEED), cv=3),
    "Random Forest": RandomForestClassifier(n_estimators=200, n_jobs=-1, random_state=SEED),
}


def metrics(name, y, pred):
    return {"model": name,
            "accuracy": round(accuracy_score(y, pred), 4),
            "precision": round(precision_score(y, pred), 4),
            "recall": round(recall_score(y, pred), 4),
            "f1": round(f1_score(y, pred), 4)}


def save_cm(name, y, pred):
    cm = confusion_matrix(y, pred, labels=[0, 1])
    plt.figure(figsize=(4.8, 4))
    sns.heatmap(cm, annot=True, fmt="d", cmap="Oranges", cbar=False,
                xticklabels=["Not clickbait", "Clickbait"], yticklabels=["Not clickbait", "Clickbait"])
    plt.xlabel("Predicted"); plt.ylabel("Actual"); plt.title(f"Clickbait - {name}")
    plt.tight_layout()
    plt.savefig(os.path.join(RESULTS_DIR, f"confusion_matrix_{name.replace(' ', '_').lower()}.png"), dpi=150)
    plt.close()


def main():
    t0 = time.time()
    df = load_clickbait()
    print(f"Loaded {len(df)} headlines  (clickbait={int(df.label.sum())}, not={int((df.label == 0).sum())})")

    # Split BEFORE fitting anything
    X_train, X_test, y_train, y_test = train_test_split(
        df["text"], df["label"], test_size=0.2, stratify=df["label"], random_state=SEED)
    print(f"Train: {len(X_train)}  Test: {len(X_test)}")

    results, fitted = [], {}
    for name, clf in MODELS.items():
        t = time.time()
        pipe = Pipeline([("features", make_features()), ("clf", clf)]).fit(X_train, y_train)
        pred = pipe.predict(X_test)
        fitted[name] = pipe
        results.append(metrics(name, y_test, pred))
        save_cm(name, y_test, pred)
        print(f"  {name:<20} acc={results[-1]['accuracy']:.4f}  f1={results[-1]['f1']:.4f}  ({time.time() - t:.0f}s)")

    comparison = pd.DataFrame(results).sort_values("f1", ascending=False).reset_index(drop=True)
    comparison.to_csv(os.path.join(RESULTS_DIR, "model_comparison.csv"), index=False)
    best = comparison.iloc[0]["model"]

    # Save the best pipeline (features + classifier in ONE file)
    for f in os.listdir(MODELS_DIR):
        os.remove(os.path.join(MODELS_DIR, f))
    joblib.dump(fitted[best], os.path.join(MODELS_DIR, "clickbait_model.pkl"))
    with open(os.path.join(MODELS_DIR, "config.json"), "w") as f:
        json.dump({"best_model": best, "model_file": "clickbait_model.pkl",
                   "label_mapping": {"0": "Not Clickbait", "1": "Clickbait"}, "threshold": 0.5,
                   "features": {"word_tfidf": {k: (list(v) if isinstance(v, tuple) else v) for k, v in WORD_PARAMS.items()},
                                "char_tfidf": {k: (list(v) if isinstance(v, tuple) else v) for k, v in CHAR_PARAMS.items()}},
                   "metrics": comparison.iloc[0].to_dict(),
                   "train_rows": len(X_train), "test_rows": len(X_test)}, f, indent=2)

    print("\n" + "=" * 60)
    print("MODEL COMPARISON (test set):\n" + comparison.to_string(index=False))
    print(f"\nBEST MODEL: {best}")
    print(f"Saved to {MODELS_DIR}  ({(time.time() - t0) / 60:.1f} min)")


if __name__ == "__main__":
    main()
