"""
evaluate.py - Metrics, confusion matrices and report tables.
"""
import os

import matplotlib
matplotlib.use("Agg")  # save images without opening windows
import matplotlib.pyplot as plt  # noqa: E402
import pandas as pd  # noqa: E402
import seaborn as sns  # noqa: E402
from sklearn.metrics import (accuracy_score, confusion_matrix, f1_score,  # noqa: E402
                             precision_score, recall_score)

RESULTS_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "results")
os.makedirs(RESULTS_DIR, exist_ok=True)


def compute_metrics(name, y_true, y_pred):
    """Accuracy / precision / recall / F1 for the 'fake' class (label 1)."""
    return {
        "model": name,
        "accuracy": round(accuracy_score(y_true, y_pred), 4),
        "precision": round(precision_score(y_true, y_pred, zero_division=0), 4),
        "recall": round(recall_score(y_true, y_pred, zero_division=0), 4),
        "f1": round(f1_score(y_true, y_pred, zero_division=0), 4),
    }


def save_confusion_matrix(name, y_true, y_pred):
    cm = confusion_matrix(y_true, y_pred, labels=[0, 1])
    plt.figure(figsize=(4.5, 4))
    sns.heatmap(cm, annot=True, fmt="d", cmap="Blues", cbar=False,
                xticklabels=["Real", "Fake"], yticklabels=["Real", "Fake"])
    plt.xlabel("Predicted")
    plt.ylabel("Actual")
    plt.title(f"Confusion matrix - {name}")
    plt.tight_layout()
    path = os.path.join(RESULTS_DIR, f"confusion_matrix_{name.replace(' ', '_').lower()}.png")
    plt.savefig(path, dpi=150)
    plt.close()
    return cm


def save_comparison(rows):
    df = pd.DataFrame(rows).sort_values("f1", ascending=False).reset_index(drop=True)
    df.to_csv(os.path.join(RESULTS_DIR, "model_comparison.csv"), index=False)
    return df


def per_topic_accuracy(test_df, y_pred):
    d = test_df.assign(pred=y_pred, correct=lambda x: x["pred"] == x["label"])
    out = (d.groupby("topic")
             .agg(rows=("correct", "size"), accuracy=("correct", "mean"))
             .round(4).sort_values("rows", ascending=False).reset_index())
    out.to_csv(os.path.join(RESULTS_DIR, "per_topic_accuracy.csv"), index=False)
    return out


def short_text_accuracy(test_df, y_pred, max_words=30):
    """Accuracy on short texts (like title + short description from the news API)."""
    mask = test_df["text"].str.split().str.len() < max_words
    if mask.sum() == 0:
        return 0, None
    return int(mask.sum()), round(accuracy_score(test_df.loc[mask, "label"], y_pred[mask.values]), 4)
