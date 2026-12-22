"""
load_data.py - Load HuffPost + AG News + BBC and map them to Clario's 10 categories.

Files (in datasets/category/):
  huffpost/News_Category_Dataset.json   209k headlines + short descriptions, 42 categories
  ag_news/train.csv, test.csv           120k + 7.6k title + description, 4 categories
  bbc/bbc-fulltext.zip                  2,225 full articles, 5 categories

Text used = title + short description (the same thing the news APIs give the app).

    python load_data.py      # prints rows per category and source
"""
import csv
import json
import os
import zipfile

import pandas as pd

SEED = 42
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.path.abspath(os.environ.get(
    "CLARIO_DATA_DIR", os.path.join(BASE_DIR, "..", "..", "datasets")))
CAT_DIR = os.path.join(DATA_DIR, "category")

CATEGORIES = ["politics", "world", "business", "technology", "science",
              "entertainment", "sports", "health", "education", "lifestyle"]
MAX_PER_CATEGORY = 12000   # cap big categories so the classes are not too unbalanced

# HuffPost has 42 categories; only the ones that clearly match a Clario category are used
HUFFPOST_MAP = {
    "POLITICS": "politics",
    "WORLD NEWS": "world", "THE WORLDPOST": "world", "WORLDPOST": "world",
    "BUSINESS": "business", "MONEY": "business",
    "TECH": "technology",
    "SCIENCE": "science", "GREEN": "science", "ENVIRONMENT": "science",
    "ENTERTAINMENT": "entertainment", "COMEDY": "entertainment", "ARTS": "entertainment",
    "ARTS & CULTURE": "entertainment", "CULTURE & ARTS": "entertainment",
    "SPORTS": "sports",
    "WELLNESS": "health", "HEALTHY LIVING": "health",
    "EDUCATION": "education", "COLLEGE": "education",
    "TRAVEL": "lifestyle", "STYLE & BEAUTY": "lifestyle", "STYLE": "lifestyle",
    "FOOD & DRINK": "lifestyle", "TASTE": "lifestyle", "HOME & LIVING": "lifestyle",
}
AG_MAP = {"1": "world", "2": "sports", "3": "business", "4": "technology"}
BBC_MAP = {"politics": "politics", "business": "business", "tech": "technology",
           "entertainment": "entertainment", "sport": "sports"}


def load_huffpost():
    rows = []
    with open(os.path.join(CAT_DIR, "huffpost", "News_Category_Dataset.json"), encoding="utf-8") as f:
        for line in f:
            r = json.loads(line)
            cat = HUFFPOST_MAP.get(r["category"])
            if cat:
                rows.append((f"{r['headline']}. {r['short_description']}".strip(" ."), cat))
    return pd.DataFrame(rows, columns=["text", "category"]).assign(source="HuffPost")


def load_ag_news():
    rows = []
    for split in ("train.csv", "test.csv"):
        with open(os.path.join(CAT_DIR, "ag_news", split), encoding="utf-8") as f:
            for label, title, desc in csv.reader(f):
                rows.append((f"{title}. {desc}", AG_MAP[label]))
    return pd.DataFrame(rows, columns=["text", "category"]).assign(source="AG News")


def load_bbc():
    """BBC files: first line = title, then paragraphs. Use title + first paragraph."""
    rows = []
    with zipfile.ZipFile(os.path.join(CAT_DIR, "bbc", "bbc-fulltext.zip")) as z:
        for name in z.namelist():
            parts = name.split("/")
            if not name.endswith(".txt") or len(parts) < 3 or parts[1] not in BBC_MAP:
                continue
            paras = [p.strip() for p in z.read(name).decode("latin-1").split("\n") if p.strip()]
            if paras:
                rows.append((". ".join(paras[:2]), BBC_MAP[parts[1]]))
    return pd.DataFrame(rows, columns=["text", "category"]).assign(source="BBC")


def load_category_data():
    df = pd.concat([load_huffpost(), load_bbc(), load_ag_news()], ignore_index=True)
    df["text"] = df["text"].astype(str).str.strip()
    df = df[df["text"].str.len() > 10]
    key = df["text"].str.lower().str.split().str.join(" ")
    df = df[~key.duplicated()]

    # Cap each category: keep HuffPost + BBC first (modern, varied), then fill with AG News
    df["prio"] = (df["source"] == "AG News").astype(int)
    parts = []
    for cat, g in df.groupby("category"):
        g = g.sample(frac=1, random_state=SEED).sort_values("prio", kind="stable")
        parts.append(g.head(MAX_PER_CATEGORY))
    out = pd.concat(parts).drop(columns="prio")
    return out.sample(frac=1, random_state=SEED).reset_index(drop=True)


if __name__ == "__main__":
    d = load_category_data()
    print(f"Total rows: {len(d)}\n")
    print(pd.crosstab(d["category"], d["source"], margins=True).to_string())
