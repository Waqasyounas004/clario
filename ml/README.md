# Clario - Machine Learning

Each model has its own folder with its code, saved model files and report results.

```
ml/
├── fake_news/                 # Fake news detector (DONE - 81.5% accuracy)
│   ├── load_data.py           # load 6 datasets -> datasets/combined_dataset.csv
│   ├── preprocess.py          # text cleaning (shared by training + prediction)
│   ├── features.py            # TF-IDF + character n-grams + Word2Vec features
│   ├── train.py               # train & compare 5 models + ensemble, save the best
│   ├── evaluate.py            # metrics, confusion matrices, per-topic accuracy
│   ├── predict.py             # predict(text) -> {"label", "confidence"}  (used by backend)
│   ├── models/                # saved model files (used by backend)
│   └── results/               # tables + confusion matrices + training log (for the report)
├── clickbait/                 # Clickbait detector (DONE - 98.1% accuracy)
│   ├── load_data.py           # load datasets/clickbait/*.gz
│   ├── clickbait_text.py      # headline cleaning (shared by training + prediction)
│   ├── train.py               # train & compare 4 models, save the best
│   ├── predict.py             # predict(text) -> {"label", "confidence"}
│   ├── models/
│   └── results/
├── category/                  # News category classifier (DONE - 79.3% accuracy, 10 categories)
│   ├── load_data.py           # HuffPost + AG News + BBC -> 10 categories
│   ├── category_text.py       # text cleaning (shared by training + prediction)
│   ├── train.py               # train & compare 4 models, save the best
│   ├── predict.py             # predict(text) -> {"category", "confidence", "top3"}
│   ├── models/
│   └── results/
├── requirements.txt
└── README.md
```

Datasets are in `../datasets/`.

## Fake news model
```
cd "D:\FYP Calrio\ml\fake_news"
python load_data.py --explore   # check the datasets and labels
python load_data.py             # build datasets/combined_dataset.csv
python train.py                 # train + compare models (about 1 hour on CPU)
python predict.py               # test on 3 example headlines
```

| Model | Accuracy | F1 |
|---|---|---|
| **Ensemble (SVM + LR + LSTM)** | **81.5%** | 79.9% |
| SVM | 81.0% | 79.5% |
| Logistic Regression | 80.9% | 79.3% |
| LSTM | 79.6% | 77.4% |
| Random Forest | 77.5% | 74.6% |
| Naive Bayes | 76.7% | 76.1% |

50,161 rows from WELFake, LIAR, COVID Constraint, GossipCop, PolitiFact, FakeNewsAMT + Celebrity.
Label rule: 0 = real, 1 = fake.

## Clickbait model
```
cd "D:\FYP Calrio\ml\clickbait"
python train.py      # about 1 minute
python predict.py
```

| Model | Accuracy | F1 |
|---|---|---|
| **SVM** | **98.1%** | 98.1% |
| Logistic Regression | 97.9% | 97.9% |
| Naive Bayes | 97.6% | 97.6% |
| Random Forest | 95.6% | 95.6% |

31,999 headlines (Chakraborty et al., 2016 - same data as Kaggle "Clickbait Dataset"):
clickbait from BuzzFeed, Upworthy, ViralNova...; normal from NYT, The Guardian, WikiNews...
Features: word + character TF-IDF, lowercased, stopwords and numbers kept.
Label rule: 0 = not clickbait, 1 = clickbait.

Note: each model's helper module has a UNIQUE name (clickbait_text, category_text,
preprocess/features) because the backend loads all models in one process.

## Category model
```
cd "D:\FYP Calrio\ml\category"
python load_data.py  # rows per category and source
python train.py      # about 13 minutes (Random Forest is the slow one)
python predict.py
```

| Model | Accuracy | Macro F1 |
|---|---|---|
| **SVM** | **79.3%** | 77.5% |
| Logistic Regression | 78.2% | 76.6% |
| Naive Bayes | 77.9% | 75.4% |
| Random Forest | 70.7% | 69.1% |

104,423 rows: HuffPost News Category (Misra 2022), AG News (Zhang et al. 2015),
BBC News (Greene & Cunningham 2006), mapped to 10 categories:
politics, world, business, technology, science, entertainment, sports, health, education, lifestyle.
