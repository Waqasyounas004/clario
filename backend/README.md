# Clario Backend (FastAPI)

News from **GNews** (main) and **NewsAPI** (backup). Every article is checked by:
- the fake news model in `../ml/fake_news` (ensemble, 81.5% accuracy)
- the clickbait model in `../ml/clickbait` (SVM, 98.1% accuracy)
- the category model in `../ml/category` (10 categories)

## Folder structure
```
backend/
├── app/
│   ├── main.py              # creates the FastAPI app, loads the model, adds routes
│   ├── core/
│   │   ├── config.py        # settings + API keys from .env
│   │   └── countries.py     # supported countries (code or name)
│   ├── routes/              # endpoints (one file per feature)
│   │   ├── health.py        # GET  /health
│   │   ├── news.py          # GET  /news
│   │   ├── classify.py      # POST /classify   (fake news)
│   │   ├── clickbait.py     # POST /clickbait
│   │   ├── category.py      # POST /category
│   │   └── explain.py       # POST /explain    (AI explanation, Gemini)
│   ├── services/            # the logic behind the endpoints
│   │   ├── news_service.py  # GNews + NewsAPI, fallback, duplicates, cache
│   │   ├── model_loader.py  # loads each model's predict.py from its own folder
│   │   ├── classifier.py    # fake news model (../ml/fake_news)
│   │   ├── clickbait.py     # clickbait model (../ml/clickbait)
│   │   └── category.py      # category model (../ml/category)
│   └── schemas/             # request / response shapes
│       ├── news.py
│       └── classify.py
├── tests/
│   └── test_api.py          # tests every endpoint against the running server
├── .env                     # PRIVATE API keys (never commit)
├── .env.example             # template for .env
├── .gitignore
└── requirements.txt
```

## Setup
1. Copy `.env.example` to `.env` and put your API keys in it.
2. Install: `pip install -r requirements.txt` (plus `../ml/requirements.txt`).

## Run
```
cd "D:\FYP Calrio\backend"
python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000
```
Open **http://localhost:8000/docs** to try the endpoints.

## Endpoints
| Method | Path | What it does |
|---|---|---|
| GET | `/` | welcome: list of endpoints |
| GET | `/health` | server is up |
| GET | `/news` | latest news + Real/Fake (`analysis`) + clickbait (`clickbait`) for each article |
| POST | `/classify` | fake news check for any text: `{"text": "..."}` |
| POST | `/clickbait` | clickbait check for a headline: `{"text": "..."}` |
| POST | `/category` | news category for any text: `{"text": "..."}` |
| POST | `/explain` | AI explanation of an article (Google Gemini): `{"title": "...", "description": "...", "url": "https://...", "level": "beginner"}` - level: beginner / intermediate / expert. Needs `GEMINI_API_KEY` in `.env`. Answers are cached 24 h |

Categories: politics, world, business, technology, science, entertainment, sports, health,
education, lifestyle - or `general` (with `low_confidence: true`) when the model is below 35% sure.

Text rules for the POST endpoints: 3-5000 characters and at least 3 letters (otherwise 422).

Each article in `/news` looks like:
```json
{
  "title": "...", "description": "...", "url": "...", "image": "...",
  "source": {"name": "BBC"}, "provider": "gnews",
  "analysis":  {"label": "Real", "confidence": 0.86},
  "clickbait": {"label": "Not Clickbait", "confidence": 0.99},
  "category":  {"category": "sports", "confidence": 0.93, "low_confidence": false,
                "top3": [{"category": "sports", "confidence": 0.93}, ...]}
}
```

`/news` parameters:
- `category`: general, world, nation, business, technology, entertainment, sports, science, health
- `country`: code or name (`pk` or `Pakistan`, `us`, `gb`/`uk`, `in` ...), optional - 30 countries
  supported; an unknown country returns 422 with the list
- `q`: search keywords, optional
- `max`: 1-10
- `provider`: `auto` (GNews, NewsAPI as backup), `gnews`, `newsapi`, `both`
- `analyze`: true/false

Examples:
```
/news?category=technology
/news?country=pk
/news?q=cricket
/news?category=health&provider=both
```

## Testing
Automatic (all endpoints, 22 checks, server must be running):
```
cd "D:\FYP Calrio\backend"
python tests/test_api.py
```
Manual: open http://localhost:8000/docs -> click an endpoint -> Try it out -> Execute.

## From Flutter
- Android emulator: `http://10.0.2.2:8000/news`
- Real phone (same Wi-Fi): `http://<your-laptop-IP>:8000/news`
- Responses are sent as `application/json; charset=utf-8`, so `response.body` decodes correctly.

## Notes
- News is cached for 15 minutes (`NEWS_CACHE_SECONDS`) to save the free quota (100 requests/day each).
- NewsAPI free plan is for development only (localhost).
