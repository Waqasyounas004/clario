"""
train.py - Train and compare 4 news category classifiers (10 categories), save the best.

Features: word TF-IDF (1-2 grams), English stopwords removed (they carry no topic).
Models: Logistic Regression, Naive Bayes (Complement NB - better for unbalanced classes),
        Linear SVM (calibrated for probabilities), Random Forest.
Smaller categories (education, science) get higher weight (class_weight="balanced").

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
from sklearn.metrics import (accuracy_score, classification_report,  # noqa: E402
                             confusion_matrix, f1_score, precision_score, recall_score)
from sklearn.model_selection import train_test_split  # noqa: E402
from sklearn.naive_bayes import ComplementNB  # noqa: E402
from sklearn.pipeline import Pipeline  # noqa: E402
from sklearn.svm import LinearSVC  # noqa: E402

from load_data import CATEGORIES, load_category_data  # noqa: E402
from category_text import clean_text  # noqa: E402

SEED = 42
np.random.seed(SEED)
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
MODELS_DIR = os.path.join(BASE_DIR, "models")
RESULTS_DIR = os.path.join(BASE_DIR, "results")
os.makedirs(MODELS_DIR, exist_ok=True)
os.makedirs(RESULTS_DIR, exist_ok=True)

TFIDF_PARAMS = dict(ngram_range=(1, 2), min_df=2, max_features=100000, sublinear_tf=True,
                    stop_words="english")

MODELS = {
    "Logistic Regression": LogisticRegression(max_iter=3000, C=5.0, class_weight="balanced",
                                              random_state=SEED),
    "Naive Bayes": ComplementNB(alpha=0.3),
    "SVM": CalibratedClassifierCV(LinearSVC(C=0.5, class_weight="balanced", random_state=SEED), cv=3),
    "Random Forest": RandomForestClassifier(n_estimators=150, n_jobs=-1, class_weight="balanced",
                                            random_state=SEED),
}


def metrics(name, y, pred):
    """Macro averages: every category counts equally (fair for the small ones)."""
    return {"model": name,
            "accuracy": round(accuracy_score(y, pred), 4),
            "precision_macro": round(precision_score(y, pred, average="macro", zero_division=0), 4),
            "recall_macro": round(recall_score(y, pred, average="macro", zero_division=0), 4),
            "f1_macro": round(f1_score(y, pred, average="macro", zero_division=0), 4)}


def save_cm(name, y, pred):
    """Row-normalised confusion matrix: each row shows where that category's articles went."""
    cm = confusion_matrix(y, pred, labels=CATEGORIES, normalize="true")
    plt.figure(figsize=(9, 7.5))
    sns.heatmap(cm, annot=True, fmt=".2f", cmap="Greens", cbar=False,
                xticklabels=CATEGORIES, yticklabels=CATEGORIES)
    plt.xlabel("Predicted"); plt.ylabel("Actual"); plt.title(f"News category - {name}")
    plt.xticks(rotation=45, ha="right"); plt.tight_layout()
    plt.savefig(os.path.join(RESULTS_DIR, f"confusion_matrix_{name.replace(' ', '_').lower()}.png"), dpi=150)
    plt.close()


def main():
    t0 = time.time()
    df = load_category_data()
    print(f"Loaded {len(df)} rows\n{df['category'].value_counts().to_string()}\n")

    X_train, X_test, y_train, y_test, src_train, src_test = train_test_split(
        df["text"], df["category"], df["source"], test_size=0.2,
        stratify=df["category"], random_state=SEED)
    print(f"Train: {len(X_train)}  Test: {len(X_test)}")

    results, fitted, preds = [], {}, {}
    for name, clf in MODELS.items():
        t = time.time()
        pipe = Pipeline([("tfidf", TfidfVectorizer(preprocessor=clean_text, **TFIDF_PARAMS)),
                         ("clf", clf)]).fit(X_train, y_train)
        preds[name] = pipe.predict(X_test)
        fitted[name] = pipe
        results.append(metrics(name, y_test, preds[name]))
        save_cm(name, y_test, preds[name])
        print(f"  {name:<20} acc={results[-1]['accuracy']:.4f}  f1_macro={results[-1]['f1_macro']:.4f}  ({time.time() - t:.0f}s)")

    comparison = pd.DataFrame(results).sort_values("f1_macro", ascending=False).reset_index(drop=True)
    comparison.to_csv(os.path.join(RESULTS_DIR, "model_comparison.csv"), index=False)
    best = comparison.iloc[0]["model"]

    # Per-category report and per-source accuracy for the best model
    report = pd.DataFrame(classification_report(y_test, preds[best], labels=CATEGORIES,
                                                output_dict=True, zero_division=0)).T.round(4)
    report.to_csv(os.path.join(RESULTS_DIR, "per_category_report.csv"))
    per_source = (pd.DataFrame({"source": src_test.values, "ok": preds[best] == y_test.values})
                  .groupby("source")["ok"].agg(rows="size", accuracy="mean").round(4))
    per_source.to_csv(os.path.join(RESULTS_DIR, "per_source_accuracy.csv"))

    for f in os.listdir(MODELS_DIR):
        os.remove(os.path.join(MODELS_DIR, f))
    joblib.dump(fitted[best], os.path.join(MODELS_DIR, "category_model.pkl"))
    with open(os.path.join(MODELS_DIR, "config.json"), "w") as f:
        json.dump({"best_model": best, "model_file": "category_model.pkl", "categories": CATEGORIES,
                   "tfidf": {k: (list(v) if isinstance(v, tuple) else v) for k, v in TFIDF_PARAMS.items()},
                   "metrics": comparison.iloc[0].to_dict(),
                   "train_rows": len(X_train), "test_rows": len(X_test)}, f, indent=2)

    print("\n" + "=" * 70)
    print("MODEL COMPARISON (test set):\n" + comparison.to_string(index=False))
    print(f"\nBEST MODEL: {best}")
    print("\nPER-CATEGORY (best model):\n" + report.loc[CATEGORIES, ["precision", "recall", "f1-score", "support"]].to_string())
    print("\nPER-SOURCE ACCURACY (best model):\n" + per_source.to_string())
    print(f"\nSaved to {MODELS_DIR}  ({(time.time() - t0) / 60:.1f} min)")


if __name__ == "__main__":
    main()
