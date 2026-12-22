"""
load_data.py - Load every fake news dataset and standardize it.

Output columns for every dataset: text, label, topic, source
Label rule everywhere: 0 = real, 1 = fake

Usage:
    python load_data.py --explore    # STEP 0: list files, shapes, columns, first rows
    python load_data.py              # STEP 1 + 2: build datasets/combined_dataset.csv
"""
import os
import sys
import zipfile
import argparse

import pandas as pd

SEED = 42

# Datasets folder (can be overridden with the CLARIO_DATA_DIR environment variable)
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
DATA_DIR = os.environ.get("CLARIO_DATA_DIR", os.path.join(BASE_DIR, "..", "..", "datasets"))
DATA_DIR = os.path.abspath(DATA_DIR)
COMBINED_PATH = os.path.join(DATA_DIR, "combined_dataset.csv")

# Files we deliberately do not use
IGNORED = {
    "gossipcop_fake (1).csv", "gossipcop_fake_1.csv",
    "Constraint_Train.xlsx", "Constraint_Test.xlsx", "Constraint_Test.csv",
    "test_ernie2.0_results.csv", "combined_dataset.csv",
}

AMT_TOPICS = {"biz": "business", "edu": "education", "entmt": "entertainment",
              "polit": "politics", "sports": "sports", "tech": "technology"}


class DataError(Exception):
    """Raised when a file is missing or its labels look wrong. We stop instead of guessing."""


def _path(name):
    return os.path.join(DATA_DIR, name)


def _check_labels(series, allowed, name):
    """Stop if a label column contains values we do not expect."""
    found = set(series.dropna().unique())
    if not found.issubset(allowed):
        raise DataError(f"{name}: unexpected labels {found - set(allowed)} (expected {allowed})")


def _finish(df, topic, source):
    """Keep only the standard columns and drop empty texts."""
    if "topic" not in df.columns:
        df["topic"] = topic
    df["source"] = source
    df["text"] = df["text"].fillna("").astype(str).str.strip()
    df = df[df["text"] != ""]
    df["label"] = df["label"].astype(int)
    return df[["text", "label", "topic", "source"]].reset_index(drop=True)


# ---------------------------------------------------------------- 1. WELFake
def load_welfake(n_total=15000):
    """WELFake: label is already 1 = fake, 0 = real (verified by user). Sample 15k balanced."""
    if os.path.exists(_path("WELFake_Dataset.csv")):
        df = pd.read_csv(_path("WELFake_Dataset.csv"))
    elif os.path.exists(_path("archive.zip")):
        with zipfile.ZipFile(_path("archive.zip")) as z:
            with z.open("WELFake_Dataset.csv") as f:
                df = pd.read_csv(f)
    else:
        raise DataError("WELFake_Dataset.csv / archive.zip not found")

    _check_labels(df["label"], {0, 1}, "WELFake")
    df["text"] = (df["title"].fillna("") + " " + df["text"].fillna("")).str.strip()
    df = df[df["text"] != ""]

    # Balanced 50/50 sample so WELFake does not dominate the combined data
    half = n_total // 2
    df = pd.concat([
        df[df["label"] == 0].sample(half, random_state=SEED),
        df[df["label"] == 1].sample(half, random_state=SEED),
    ])
    return _finish(df, "politics/general", "WELFake")


# ---------------------------------------------------------------- 2. LIAR
LIAR_MAP = {"pants-fire": 1, "false": 1, "barely-true": 1,
            "half-true": 0, "mostly-true": 0, "true": 0}


def load_liar():
    """LIAR: tab-separated, no header. Column 1 = 6-way label, column 2 = statement."""
    if not os.path.exists(_path("liar_dataset.zip")):
        raise DataError("liar_dataset.zip not found")
    parts = []
    with zipfile.ZipFile(_path("liar_dataset.zip")) as z:
        for split in ("train.tsv", "valid.tsv", "test.tsv"):
            with z.open(split) as f:
                # quoting=3 (QUOTE_NONE): statements contain quote marks
                parts.append(pd.read_csv(f, sep="\t", header=None, quoting=3))
    df = pd.concat(parts, ignore_index=True)
    _check_labels(df[1], set(LIAR_MAP), "LIAR")
    df = pd.DataFrame({"text": df[2], "label": df[1].map(LIAR_MAP)})
    return _finish(df, "politics", "LIAR")


# ---------------------------------------------------------------- 3 + 4. FakeNewsNet
def _load_fnn(prefix, topic, source, balance=False):
    """FakeNewsNet files only contain titles: use the title column as text."""
    fake_p, real_p = _path(f"{prefix}_fake.csv"), _path(f"{prefix}_real.csv")
    for p in (fake_p, real_p):
        if not os.path.exists(p):
            raise DataError(f"{os.path.basename(p)} not found")
    fake = pd.DataFrame({"text": pd.read_csv(fake_p)["title"], "label": 1})
    real = pd.DataFrame({"text": pd.read_csv(real_p)["title"], "label": 0})
    if balance:  # downsample the bigger (real) side to match fake
        real = real.sample(min(len(real), len(fake)), random_state=SEED)
    return _finish(pd.concat([fake, real]), topic, source)


def load_politifact():
    return _load_fnn("politifact", "politics", "PolitiFact")


def load_gossipcop():
    return _load_fnn("gossipcop", "entertainment/celebrity", "GossipCop", balance=True)


# ---------------------------------------------------------------- 5. COVID Constraint
def load_covid():
    """Constraint 2021: column 'tweet' = text, label is the word real / fake."""
    parts = []
    for name in ("Constraint_Train.csv", "Constraint_Val.csv", "english_test_with_labels.csv"):
        if not os.path.exists(_path(name)):
            raise DataError(f"{name} not found")
        d = pd.read_csv(_path(name))
        d["label"] = d["label"].astype(str).str.strip().str.lower()
        _check_labels(d["label"], {"real", "fake"}, name)
        parts.append(pd.DataFrame({"text": d["tweet"],
                                   "label": d["label"].map({"real": 0, "fake": 1})}))
    return _finish(pd.concat(parts), "health", "COVID-Constraint")


# ---------------------------------------------------------------- 6. FakeNewsAMT + Celebrity
def load_amt_celebrity():
    """Read the .txt articles from the training folder of archive (1).zip (or an extracted folder)."""
    # the FakeNewsAMT + Celebrity zip (renamed from "archive (1).zip" to "dataset.zip")
    zip_p = next((_path(n) for n in ("dataset.zip", "archive (1).zip") if os.path.exists(_path(n))), "")
    rows = []

    def add(folder, label_dir, fname, content):
        label = {"legit": 0, "fake": 1}[label_dir]
        if folder == "fakeNewsDataset":
            prefix = "".join(c for c in fname.split(".")[0] if c.isalpha())
            if prefix not in AMT_TOPICS:
                raise DataError(f"FakeNewsAMT: unknown file prefix in {fname}")
            rows.append((content, label, AMT_TOPICS[prefix], "FakeNewsAMT"))
        else:
            rows.append((content, label, "entertainment/celebrity", "Celebrity"))

    if os.path.exists(zip_p):
        with zipfile.ZipFile(zip_p) as z:
            for n in z.namelist():
                p = n.split("/")
                # training/training/<fakeNewsDataset|celebrityDataset>/<legit|fake>/<file>.txt
                if (len(p) == 5 and p[0] == "training" and p[2] in ("fakeNewsDataset", "celebrityDataset")
                        and p[3] in ("legit", "fake") and p[4].endswith(".txt")):
                    add(p[2], p[3], p[4], z.read(n).decode("utf-8", errors="ignore"))
    else:
        for folder in ("fakeNewsDataset", "celebrityDataset"):
            for root, _, files in os.walk(DATA_DIR):
                if os.path.basename(os.path.dirname(root)) == folder and os.path.basename(root) in ("legit", "fake"):
                    for fn in files:
                        if fn.endswith(".txt"):
                            with open(os.path.join(root, fn), encoding="utf-8", errors="ignore") as f:
                                add(folder, os.path.basename(root), fn, f.read())

    if not rows:
        print("  ! FakeNewsAMT / Celebrity folders not found - skipped")
        return pd.DataFrame(columns=["text", "label", "topic", "source"])
    df = pd.DataFrame(rows, columns=["text", "label", "topic", "source"])
    df["text"] = df["text"].str.strip()
    return df[df["text"] != ""].reset_index(drop=True)


LOADERS = [load_welfake, load_liar, load_politifact, load_gossipcop, load_covid, load_amt_celebrity]


# ---------------------------------------------------------------- STEP 2: combine
def build_combined():
    frames = []
    for loader in LOADERS:
        d = loader()
        print(f"  {loader.__name__:<20} {len(d):>6} rows  (fake={int(d['label'].sum())}, real={int((d['label'] == 0).sum())})")
        frames.append(d)

    df = pd.concat(frames, ignore_index=True)
    df = df[df["text"].str.strip() != ""]
    before = len(df)
    # Drop duplicate texts across all datasets (case/space-insensitive)
    key = df["text"].str.lower().str.split().str.join(" ")
    df = df[~key.duplicated(keep="first")]
    print(f"\n  Removed {before - len(df)} duplicate texts")
    df = df.sample(frac=1, random_state=SEED).reset_index(drop=True)

    print("\n  Rows by source:\n" + df["source"].value_counts().to_string())
    print("\n  Rows by topic:\n" + df["topic"].value_counts().to_string())
    print("\n  Rows by label (0=real, 1=fake):\n" + df["label"].value_counts().to_string())
    print(f"\n  TOTAL: {len(df)} rows")

    df.to_csv(COMBINED_PATH, index=False)
    print(f"  Saved -> {COMBINED_PATH}")
    return df


# ---------------------------------------------------------------- STEP 0: explore
def explore():
    print(f"Datasets folder: {DATA_DIR}\n")
    for name in sorted(os.listdir(DATA_DIR)):
        print("=" * 80)
        if name in IGNORED:
            print(f"{name}  -> IGNORED")
            continue
        p = _path(name)
        if name.endswith(".csv"):
            d = pd.read_csv(p)
            print(f"{name}  shape={d.shape}\ncolumns={list(d.columns)}")
            print(d.head(3).to_string(max_colwidth=70))
        elif name.endswith(".zip"):
            with zipfile.ZipFile(p) as z:
                names = z.namelist()
                print(f"{name}  ({len(names)} entries), first entries: {names[:6]}")
        else:
            print(name)

    print("\n" + "=" * 80 + "\nLABEL CHECK (standardized, 0 = real, 1 = fake)")
    for loader in LOADERS:
        d = loader()
        print(f"\n--- {loader.__name__}: shape={d.shape}, labels={d['label'].value_counts().to_dict()}")
        for lab in (0, 1):
            ex = d[d["label"] == lab]["text"].head(2).str[:110].tolist()
            print(f"  label {lab} ({'real' if lab == 0 else 'fake'}): {ex}")


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--explore", action="store_true", help="only explore the files (STEP 0)")
    args = ap.parse_args()
    try:
        explore() if args.explore else build_combined()
    except DataError as e:
        print(f"\nSTOPPED: {e}")
        sys.exit(1)
