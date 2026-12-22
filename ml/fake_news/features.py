"""
features.py - Turn text into numbers for the classical models.

Feature blocks (all fitted on TRAINING data only):
  - word TF-IDF  : word 1-2 grams of the cleaned tokens (which words / phrases appear)
  - char TF-IDF  : character 3-5 grams of the first 1000 characters, case and punctuation kept
                   (style: '!!!', ALL CAPS, misspellings, word endings)
  - Word2Vec     : averaged word vectors, standardized (word meaning)

Feature sets ("parts"):
  - "hybrid"      = word + char + Word2Vec   (Logistic Regression, SVM)
  - "tfidf"       = word + char              (Naive Bayes - needs non-negative values)
  - "hybrid_word" = word + Word2Vec          (Random Forest - smaller, so it trains faster)
"""
import numpy as np
from scipy.sparse import csr_matrix, hstack
from sklearn.feature_extraction.text import TfidfVectorizer
from sklearn.preprocessing import StandardScaler

from preprocess import light_clean

TFIDF_PARAMS = dict(ngram_range=(1, 2), max_features=50000, min_df=2, sublinear_tf=True)
CHAR_PARAMS = dict(analyzer="char_wb", ngram_range=(3, 5), max_features=50000,
                   min_df=3, sublinear_tf=True, lowercase=False)
MAX_CHARS = 1000  # style shows in the headline + opening; also keeps SVM training fast


def identity(x):
    """Tokens are already cleaned, so word TF-IDF must not re-tokenize (module-level so joblib can pickle it)."""
    return x


def doc_vector(tokens, wv):
    """Average of the word vectors of known words (zeros if none are known)."""
    vecs = [wv[w] for w in tokens if w in wv.key_to_index]
    return np.mean(vecs, axis=0) if vecs else np.zeros(wv.vector_size, dtype=np.float32)


def doc_matrix(token_lists, wv):
    return np.vstack([doc_vector(t, wv) for t in token_lists]).astype(np.float32)


def _raw(texts):
    return [light_clean(t)[:MAX_CHARS] for t in texts]


class HybridFeatures:
    def __init__(self):
        self.word = TfidfVectorizer(tokenizer=identity, preprocessor=identity,
                                    lowercase=False, token_pattern=None, **TFIDF_PARAMS)
        self.char = TfidfVectorizer(**CHAR_PARAMS)
        self.scaler = StandardScaler()

    def fit(self, token_lists, texts, wv):
        self.word.fit(token_lists)
        self.char.fit(_raw(texts))
        self.scaler.fit(doc_matrix(token_lists, wv))
        return self

    def transform_all(self, token_lists, texts, wv):
        """Compute each block once and return every feature set."""
        w = self.word.transform(token_lists)
        c = self.char.transform(_raw(texts))
        v = csr_matrix(self.scaler.transform(doc_matrix(token_lists, wv)))
        return {"hybrid": hstack([w, c, v]).tocsr(),
                "tfidf": hstack([w, c]).tocsr(),
                "hybrid_word": hstack([w, v]).tocsr()}

    def transform(self, token_lists, texts, wv, part="hybrid"):
        return self.transform_all(token_lists, texts, wv)[part]
