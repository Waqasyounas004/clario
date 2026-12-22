"""
Clario API (FastAPI)

Run (from the backend folder):
    python -m uvicorn app.main:app --reload --host 0.0.0.0 --port 8000

Docs (try every endpoint in the browser): http://localhost:8000/docs
(production: off unless ENABLE_DOCS=true; production settings in core/config.py)
"""
import logging
from contextlib import asynccontextmanager

from fastapi import Depends, FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware

from .core import config, errors
from .core.security import rate_limit, require_auth
from .routes import category as category_route
from .routes import classify, clickbait as clickbait_route, explain, health, news
from .services import category, classifier, clickbait

logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s")
log = logging.getLogger("clario")

config.check_production_settings()


@asynccontextmanager
async def lifespan(app: FastAPI):
    log.info("Starting (env=%s, auth=%s, rate_limit=%s, docs=%s, newsapi=%s)", config.APP_ENV,
             config.REQUIRE_AUTH, config.RATE_LIMIT, config.ENABLE_DOCS, config.NEWSAPI_ENABLED)
    log.info("Loading models ...")
    classifier.load_model()   # fake news (load once, so requests are fast)
    clickbait.load_model()    # clickbait
    category.load_model()     # news category
    log.info("Models ready")
    yield


docs = {} if config.ENABLE_DOCS else {"docs_url": None, "redoc_url": None, "openapi_url": None}
app = FastAPI(title="Clario API", version="1.0",
              description="News from GNews / NewsAPI + fake news, clickbait and category detection + AI explanations",
              lifespan=lifespan,
              # Every route except /health: internal token or Supabase user token (when REQUIRE_AUTH),
              # then the per-user / per-IP rate limit (when RATE_LIMIT). Both off in development.
              dependencies=[Depends(require_auth), Depends(rate_limit)],
              **docs)

# Every error response is {"detail": "<human message>"} (see core/errors.py)
errors.install(app)

# Allow the Flutter app (web) to call the API. Mobile apps don't use CORS.
# Development: all origins. Production: only CORS_ORIGINS (the app's web origins).
app.add_middleware(CORSMiddleware, allow_origins=config.CORS_ORIGINS, allow_methods=["GET", "POST", "OPTIONS"],
                   allow_headers=["Authorization", "Content-Type", "Accept", "X-Internal-Token"]
                   if config.IS_PRODUCTION else ["*"],
                   max_age=600)


@app.middleware("http")
async def utf8_json(request: Request, call_next):
    """Say explicitly that JSON is UTF-8. Without it, Dart's http package decodes the body
    as Latin-1 and characters like ' or é in news titles show up broken."""
    response = await call_next(request)
    if response.headers.get("content-type") == "application/json":
        response.headers["content-type"] = "application/json; charset=utf-8"
    return response

app.include_router(health.router)
app.include_router(news.router)
app.include_router(classify.router)
app.include_router(clickbait_route.router)
app.include_router(category_route.router)
app.include_router(explain.router)
