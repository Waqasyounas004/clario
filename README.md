# Clario

AI-powered news analysis app (FYP, COMSATS University Islamabad, Lahore Campus).

- `frontend/` – Flutter app (Android and web, MVVM with Provider)
- `backend/` – FastAPI service: live news (GNews) and the ML models (`/news`, `/classify`, `/clickbait`, `/category`)
- `ml/` – training code for the fake news, clickbait and category models
- `supabase/` – database migrations, Row Level Security and Edge Functions (Gemini explanations, chatbot, moderation)

## Not included in this repository

- **Keys and secrets:** copy `backend/.env.example` to `backend/.env` and `frontend/.env.example` to `frontend/.env`, then add your own keys.
- **Trained models** (too large for the repository): see below.
- **Datasets** (public datasets with their own licences): see below.

## Trained models

Download `clario-models-v1.zip` from the [Releases page](https://github.com/Waqasyounas004/clario/releases) and extract it in the repository root. It creates:

```
ml/fake_news/models/   SVM + Logistic Regression + LSTM ensemble, Word2Vec   (81.5% accuracy)
ml/clickbait/models/   SVM                                                    (98.1% accuracy)
ml/category/models/    SVM, 10 categories                                     (79.3% accuracy)
```

Or train them yourself with the datasets below: `python ml/<model>/train.py` (see `ml/README.md`).

## Datasets

Download each dataset from its source and put the files in `datasets/` as shown.

| Model | Dataset | Source | Put in `datasets/` |
|---|---|---|---|
| Fake news | WELFake | https://zenodo.org/records/4561253 | `WELFake_Dataset.csv` |
| Fake news | LIAR | https://www.cs.ucsb.edu/~william/data/liar_dataset.zip | `liar_dataset.zip` |
| Fake news | COVID-19 Constraint | https://github.com/diptamath/covid_fake_news | `Constraint_Train.csv`, `Constraint_Val.csv`, `english_test_with_labels.csv` |
| Fake news | GossipCop, PolitiFact (FakeNewsNet) | https://github.com/KaiDMML/FakeNewsNet | `gossipcop_fake.csv`, `gossipcop_real.csv`, `politifact_fake.csv`, `politifact_real.csv` |
| Fake news | FakeNewsAMT + Celebrity | https://lit.eecs.umich.edu/downloads.html | `dataset.zip` |
| Clickbait | Chakraborty et al. 2016 | https://github.com/bhargaviparanjape/clickbait | `clickbait/clickbait_data.gz`, `clickbait/non_clickbait_data.gz` |
| Category | HuffPost News Category | https://www.kaggle.com/datasets/rmisra/news-category-dataset | `category/huffpost/News_Category_Dataset.json` |
| Category | AG News | https://www.kaggle.com/datasets/amananandrai/ag-news-classification-dataset | `category/ag_news/train.csv`, `test.csv` |
| Category | BBC News | http://mlg.ucd.ie/datasets/bbc.html | `category/bbc/bbc-fulltext.zip` |

## Run

```bash
# Backend (Docker)
docker build -t clario-api . && docker run -p 8000:8080 --env-file backend/.env clario-api

# Frontend
cd frontend
flutter run -d chrome --web-port 5000
```
