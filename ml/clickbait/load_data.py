"""
load_data.py - Load the clickbait dataset (Chakraborty et al., 2016 - same data as Kaggle
"Clickbait Dataset"): 16,000 clickbait + 16,000 normal news headlines.

Files: datasets/clickbait/clickbait_data.gz, datasets/clickbait/non_clickbait_data.gz
       (one headline per line)
Label rule: 1 = clickbait, 0 = not clickbait

    python load_data.py      # prints counts and examples
"""
import gzip
import os

import pandas as pd

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.abspath(os.environ.get(
    "CLARIO_DATA_DIR", os.path.join(BASE_DIR, "..", "..", "datasets")))
CLICKBAIT_DIR = os.path.join(DATA_DIR, "clickbait")


def _read_lines(name):
    path = os.path.join(CLICKBAIT_DIR, name)
    if not os.path.exists(path):
        raise FileNotFoundError(f"{path} not found")
    with gzip.open(path, "rt", encoding="utf-8", errors="replace") as f:
        return [line.strip() for line in f if line.strip()]


def load_clickbait():
    df = pd.concat([
        pd.DataFrame({"text": _read_lines("clickbait_data.gz"), "label": 1}),
        pd.DataFrame({"text": _read_lines("non_clickbait_data.gz"), "label": 0}),
    ], ignore_index=True)
    # Remove duplicate headlines (case-insensitive); drop headlines that appear with both labels
    key = df["text"].str.lower().str.split().str.join(" ")
    conflicting = df.groupby(key)["label"].transform("nunique") > 1
    df = df[~conflicting]
    df = df[~key[~conflicting].duplicated()]
    return df.sample(frac=1, random_state=42).reset_index(drop=True)


if __name__ == "__main__":
    d = load_clickbait()
    print(f"Rows: {len(d)}")
    print(d["label"].value_counts().rename({1: "clickbait", 0: "not clickbait"}).to_string())
    for lab in (1, 0):
        print(f"\nlabel {lab}:", d[d["label"] == lab]["text"].head(3).tolist())
