"""
train.py - STEPS 3-7: split, Word2Vec, train & compare models, evaluate, save best model.

Version 3 improvements:
  - Style tokens kept in preprocessing (!, ?, ALL-CAPS)                  -> preprocess.py
  - Features: word TF-IDF + character n-grams + Word2Vec                 -> features.py
  - Hyper-parameter tuning of C for Logistic Regression and SVM (on a validation split)
  - LSTM: bidirectional, fine-tuned Word2Vec embeddings, early stopping
  - Ensemble: average probability of SVM + Logistic Regression + LSTM (soft voting)

Usage:
    python load_data.py     # builds datasets/combined_dataset.csv (run first)
    python train.py
"""
import json
import os
import random
import time

import joblib
import numpy as np
import pandas as pd
from gensim.models import Word2Vec
from sklearn.calibration import CalibratedClassifierCV
from sklearn.ensemble import RandomForestClassifier
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score
from sklearn.model_selection import train_test_split
from sklearn.naive_bayes import MultinomialNB
from sklearn.svm import LinearSVC

import evaluate as ev
from features import CHAR_PARAMS, TFIDF_PARAMS, HybridFeatures
from load_data import COMBINED_PATH, build_combined
from preprocess import PREPROCESS_SETTINGS, clean_corpus

# ---------------------------------------------------------------- reproducibility
SEED = 42
os.environ["PYTHONHASHSEED"] = str(SEED)
random.seed(SEED)
np.random.seed(SEED)

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
MODELS_DIR = os.path.join(BASE_DIR, "models")
os.makedirs(MODELS_DIR, exist_ok=True)

W2V_PARAMS = dict(vector_size=100, window=5, min_count=2, workers=4, epochs=10, seed=SEED)
MAX_LEN = 200       # LSTM sequence length
LSTM_EPOCHS = 10    # early stopping usually stops earlier
ENSEMBLE = ["SVM", "Logistic Regression", "LSTM"]

# File name and feature set of each model (used when saving the best one)
MODEL_FILES = {"Logistic Regression": "logistic_regression.pkl", "Naive Bayes": "naive_bayes.pkl",
               "SVM": "svm.pkl", "Random Forest": "random_forest.pkl", "LSTM": "lstm.keras"}
PARTS = {"Logistic Regression": "hybrid", "Naive Bayes": "tfidf", "SVM": "hybrid",
         "Random Forest": "hybrid_word", "LSTM": "sequence"}


def to_sequences(token_lists, wv, max_len=MAX_LEN):
    """Turn tokens into padded index sequences for the LSTM (0 = padding, index i+1 = word i)."""
    out = np.zeros((len(token_lists), max_len), dtype=np.int32)
    k2i = wv.key_to_index
    for r, toks in enumerate(token_lists):
        ids = [k2i[w] + 1 for w in toks if w in k2i][:max_len]
        out[r, :len(ids)] = ids
    return out


# ---------------------------------------------------------------- tuning
def tune_C(make_model, X, y, grid, name):
    """Pick the regularisation strength C on a 10% validation split of the TRAINING data."""
    Xa, Xb, ya, yb = train_test_split(X, y, test_size=0.1, stratify=y, random_state=SEED)
    scores = {}
    for C in grid:
        t = time.time()
        scores[C] = accuracy_score(yb, make_model(C).fit(Xa, ya).predict(Xb))
        print(f"    {name} C={C}: {scores[C]:.4f} ({time.time() - t:.0f}s)")
    best = max(scores, key=scores.get)
    print(f"  tuning {name}: " + ", ".join(f"C={c}: {s:.4f}" for c, s in scores.items()) + f"  -> C={best}")
    return best


# ---------------------------------------------------------------- LSTM
def train_lstm(train_tok, y_train, test_tok, wv):
    import tensorflow as tf
    tf.keras.utils.set_random_seed(SEED)

    # Embedding initialised with the trained Word2Vec vectors (row 0 = padding)
    emb = np.vstack([np.zeros((1, wv.vector_size), dtype=np.float32), wv.vectors])

    model = tf.keras.Sequential([
        tf.keras.Input(shape=(MAX_LEN,)),
        tf.keras.layers.Embedding(emb.shape[0], emb.shape[1],
                                  embeddings_initializer=tf.keras.initializers.Constant(emb),
                                  trainable=True, mask_zero=True),   # Word2Vec, fine-tuned
        tf.keras.layers.SpatialDropout1D(0.2),
        tf.keras.layers.Bidirectional(tf.keras.layers.LSTM(64)),
        tf.keras.layers.Dropout(0.4),
        tf.keras.layers.Dense(32, activation="relu"),
        tf.keras.layers.Dropout(0.3),
        tf.keras.layers.Dense(1, activation="sigmoid"),
    ])
    model.compile(optimizer=tf.keras.optimizers.Adam(1e-3),
                  loss="binary_crossentropy", metrics=["accuracy"])
    model.fit(to_sequences(train_tok, wv), y_train,
              validation_split=0.1, epochs=LSTM_EPOCHS, batch_size=128, verbose=2,
              callbacks=[tf.keras.callbacks.EarlyStopping(monitor="val_loss", patience=2,
                                                          restore_best_weights=True)])
    proba = model.predict(to_sequences(test_tok, wv), batch_size=256, verbose=0).ravel()
    return model, proba


# ---------------------------------------------------------------- main
def main():
    t0 = time.time()
    df = pd.read_csv(COMBINED_PATH) if os.path.exists(COMBINED_PATH) else build_combined()
    df["text"] = df["text"].astype(str)
    print(f"Loaded {len(df)} rows")

    print("Preprocessing text ...")
    df["tokens"] = clean_corpus(df["text"])

    # STEP 3 - split BEFORE training anything
    train_df, test_df = train_test_split(df, test_size=0.2, stratify=df["label"], random_state=SEED)
    train_df, test_df = train_df.reset_index(drop=True), test_df.reset_index(drop=True)
    y_train, y_test = train_df["label"].values, test_df["label"].values
    train_tok, test_tok = train_df["tokens"].tolist(), test_df["tokens"].tolist()
    print(f"Train: {len(train_df)}  Test: {len(test_df)}")

    # STEP 4 - Word2Vec on TRAINING tokens only
    print("Training Word2Vec ...")
    w2v = Word2Vec(sentences=train_tok, **W2V_PARAMS)
    wv = w2v.wv
    print(f"Vocabulary size: {len(wv.key_to_index)}")

    # Features (word TF-IDF + char n-grams + Word2Vec), fitted on TRAINING data only
    print("Building features ...")
    feats = HybridFeatures().fit(train_tok, train_df["text"].tolist(), wv)
    Xtr = feats.transform_all(train_tok, train_df["text"].tolist(), wv)
    Xte = feats.transform_all(test_tok, test_df["text"].tolist(), wv)
    print("Feature sizes: " + ", ".join(f"{k}={v.shape[1]}" for k, v in Xtr.items()))

    # Tune C for the two linear models
    C_lr = tune_C(lambda C: LogisticRegression(max_iter=3000, C=C, random_state=SEED),
                  Xtr["hybrid"], y_train, [1, 4, 10], "Logistic Regression")
    C_svm = tune_C(lambda C: LinearSVC(C=C, random_state=SEED, max_iter=5000),
                   Xtr["hybrid"], y_train, [0.05, 0.1], "SVM")

    # STEP 5 - five algorithms
    sk_models = {
        "Logistic Regression": LogisticRegression(max_iter=3000, C=C_lr, random_state=SEED),
        "Naive Bayes": MultinomialNB(alpha=0.1),
        "SVM": CalibratedClassifierCV(LinearSVC(C=C_svm, random_state=SEED, max_iter=5000), cv=3),
        "Random Forest": RandomForestClassifier(n_estimators=200, n_jobs=-1, random_state=SEED),
    }
    results, proba, fitted = [], {}, {}

    def record(name, p):
        proba[name] = p
        pred = (p >= 0.5).astype(int)
        results.append(ev.compute_metrics(name, y_test, pred))
        ev.save_confusion_matrix(name, y_test, pred)

    for name, model in sk_models.items():
        t = time.time()
        part = PARTS[name]
        model.fit(Xtr[part], y_train)
        fitted[name] = model
        record(name, model.predict_proba(Xte[part])[:, 1])
        print(f"  {name:<20} acc={results[-1]['accuracy']:.4f}  f1={results[-1]['f1']:.4f}  ({time.time() - t:.0f}s)")

    print("Training LSTM ...")
    t = time.time()
    fitted["LSTM"], lstm_proba = train_lstm(train_tok, y_train, test_tok, wv)
    record("LSTM", lstm_proba)
    print(f"  {'LSTM':<20} acc={results[-1]['accuracy']:.4f}  f1={results[-1]['f1']:.4f}  ({time.time() - t:.0f}s)")

    # Ensemble = soft voting (average fake-probability of the members)
    record("Ensemble", np.mean([proba[m] for m in ENSEMBLE], axis=0))
    print(f"  {'Ensemble':<20} acc={results[-1]['accuracy']:.4f}  f1={results[-1]['f1']:.4f}")

    # STEP 6 - report tables
    comparison = ev.save_comparison(results)
    best = comparison.iloc[0]["model"]          # best = highest F1
    best_pred = (proba[best] >= 0.5).astype(int)
    topic_acc = ev.per_topic_accuracy(test_df, best_pred)
    n_short, short_acc = ev.short_text_accuracy(test_df, best_pred)

    # STEP 7 - save for the backend: only the models the best option needs
    for f in os.listdir(MODELS_DIR):
        if f.endswith((".pkl", ".keras")):
            os.remove(os.path.join(MODELS_DIR, f))
    w2v.save(os.path.join(MODELS_DIR, "word2vec.model"))
    members = ENSEMBLE if best == "Ensemble" else [best]
    for m in members:
        path = os.path.join(MODELS_DIR, MODEL_FILES[m])
        fitted[m].save(path) if m == "LSTM" else joblib.dump(fitted[m], path)
    if any(m != "LSTM" for m in members):
        joblib.dump(feats, os.path.join(MODELS_DIR, "features.pkl"))

    config = {
        "best_model": best,
        "members": [{"name": m, "file": MODEL_FILES[m], "feature": PARTS[m]} for m in members],
        "combine": "average_probability",
        "label_mapping": {"0": "Real", "1": "Fake"},
        "threshold": 0.5,
        "tuned": {"logistic_regression_C": C_lr, "svm_C": C_svm},
        "word2vec": {k: v for k, v in W2V_PARAMS.items() if k != "workers"},
        "word_tfidf": {k: (list(v) if isinstance(v, tuple) else v) for k, v in TFIDF_PARAMS.items()},
        "char_tfidf": {k: (list(v) if isinstance(v, tuple) else v) for k, v in CHAR_PARAMS.items()},
        "lstm_max_len": MAX_LEN,
        "preprocessing": PREPROCESS_SETTINGS,
        "metrics": comparison.iloc[0].to_dict(),
        "short_text_accuracy": short_acc,
        "train_rows": len(train_df),
        "test_rows": len(test_df),
    }
    with open(os.path.join(MODELS_DIR, "config.json"), "w") as f:
        json.dump(config, f, indent=2)

    # Summary
    print("\n" + "=" * 70)
    print("ROWS PER TOPIC (full dataset):\n" + df["topic"].value_counts().to_string())
    print("\nMODEL COMPARISON (test set):\n" + comparison.to_string(index=False))
    print(f"\nBEST MODEL: {best}")
    print("\nPER-TOPIC ACCURACY (best model):\n" + topic_acc.to_string(index=False))
    print(f"\nShort texts (<30 words): {n_short} test rows, accuracy = {short_acc}")
    status = "MET" if comparison.iloc[0]["accuracy"] >= 0.80 else "NOT MET"
    print(f"Target >= 80% accuracy: {status}")
    print(f"\nSaved models to {MODELS_DIR} and results to {ev.RESULTS_DIR}  ({(time.time() - t0) / 60:.1f} min)")


if __name__ == "__main__":
    main()
