"""
make_parity_data.py - Python reference outputs for the Step 10b-1 parity test.

Writes one JSONL file per model and data set to <out_dir> (default: scratch folder given on the
command line, NOT the repo, because the rows contain dataset text):
  {model}_test.jsonl  - the model's own test split (same seed 42 split as train.py)
  {model}_live.jsonl  - live articles from a JSON file (title, description)
Each row: {"text", "gold", "p"}  (p = fake / clickbait probability, or the 10 category probabilities)

    python make_parity_data.py <out_dir> [live_articles.json]
"""
import importlib.util
import json
import os
import sys
import time

import numpy as np
import pandas as pd
from sklearn.model_selection import train_test_split

os.environ["FAKE_NEWS_LSTM"] = "false"           # production = light ensemble (SVM + LR)
ML = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = sys.argv[1]
LIVE = sys.argv[2] if len(sys.argv) > 2 else None
os.makedirs(OUT, exist_ok=True)


def load(folder, module, name):
    """Import <ml>/<folder>/<module>.py under a unique name (every folder has predict.py / load_data.py)."""
    d = os.path.join(ML, folder)
    if d not in sys.path:
        sys.path.insert(0, d)
    spec = importlib.util.spec_from_file_location(name, os.path.join(d, module + ".py"))
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


def dump(name, texts, gold, probs):
    with open(os.path.join(OUT, name), "w", encoding="utf-8") as f:
        for t, g, p in zip(texts, gold, probs):
            p = [round(float(x), 7) for x in p] if np.ndim(p) else round(float(p), 7)
            f.write(json.dumps({"text": t, "gold": g, "p": p}, ensure_ascii=False) + "\n")
    print(f"  {name}: {len(texts)} rows")


t0 = time.time()
fake = load("fake_news", "predict", "fake_predict")
fake_data = load("fake_news", "load_data", "fake_load")
from preprocess import clean_corpus  # noqa: E402

cb = load("clickbait", "predict", "cb_predict")
cb_data = load("clickbait", "load_data", "cb_load")
cat = load("category", "predict", "cat_predict")
cat_data = load("category", "load_data", "cat_load")

# ---------------------------------------------------------------- fake news test split
df = pd.read_csv(fake_data.COMBINED_PATH)
df["text"] = df["text"].astype(str)
_, test = train_test_split(df, test_size=0.2, stratify=df["label"], random_state=42)
texts = test["text"].tolist()
X = fake.FEATS.transform_all(clean_corpus(texts), texts, fake.WV)
p_fake = np.mean([m.predict_proba(X[c["feature"]])[:, 1] for c, m in fake.MEMBERS], axis=0)
acc = np.mean((p_fake >= 0.5).astype(int) == test["label"].values)
print(f"fake news light ensemble, python accuracy {acc:.4f} ({[c['name'] for c, _ in fake.MEMBERS]})")
dump("fake_news_test.jsonl", texts, test["label"].astype(int).tolist(), p_fake)

# ---------------------------------------------------------------- clickbait test split
d = cb_data.load_clickbait()
_, Xt, _, yt = train_test_split(d["text"], d["label"], test_size=0.2, stratify=d["label"], random_state=42)
dump("clickbait_test.jsonl", Xt.tolist(), yt.astype(int).tolist(), cb.MODEL.predict_proba(Xt.tolist())[:, 1])

# ---------------------------------------------------------------- category test split
d = cat_data.load_category_data()
_, Xt, _, yt, _, _ = train_test_split(d["text"], d["category"], d["source"], test_size=0.2,
                                      stratify=d["category"], random_state=42)
dump("category_test.jsonl", Xt.tolist(), yt.tolist(), cat.MODEL.predict_proba(Xt.tolist()))

# ---------------------------------------------------------------- live articles
if LIVE:
    arts = json.load(open(LIVE, encoding="utf-8"))
    full = [". ".join(p.strip() for p in (a["title"], a.get("description")) if p and p.strip()) for a in arts]
    titles = [a["title"] for a in arts]
    dump("fake_news_live.jsonl", full, [None] * len(arts), [fake.fake_probability(t) for t in full])
    dump("clickbait_live.jsonl", titles, [None] * len(arts), cb.MODEL.predict_proba(titles)[:, 1])
    dump("category_live.jsonl", full, [None] * len(arts), cat.MODEL.predict_proba(full))

json.dump({"category_classes": [str(c) for c in cat.MODEL.classes_]}, open(os.path.join(OUT, "meta.json"), "w"))
print(f"done in {time.time() - t0:.0f}s")
