"""Settings loaded from backend/.env or the host's environment (API keys are never written in code).

APP_ENV=production switches on the production defaults (each one can still be set explicitly):
  REQUIRE_AUTH=true      every endpoint except /health needs the internal token or a Supabase user token
  RATE_LIMIT=true        per-user / per-IP limits on /classify, /clickbait, /category, /news
  ENABLE_DOCS=false      /docs, /redoc and /openapi.json are off
  NEWSAPI_ENABLED=false  NewsAPI's free plan only works from localhost, so it is never called in production
Locally (APP_ENV unset = development) everything stays as before.
"""
import os
from pathlib import Path

from dotenv import load_dotenv

BACKEND_DIR = Path(__file__).resolve().parents[2]   # .../backend
load_dotenv(BACKEND_DIR / ".env")


def _bool(name: str, default: bool) -> bool:
    v = os.getenv(name)
    if v is None or not v.strip():
        return default
    return v.strip().lower() in ("1", "true", "yes", "on")


APP_ENV = os.getenv("APP_ENV", "development").strip().lower()
IS_PRODUCTION = APP_ENV == "production"

GNEWS_API_KEY = os.getenv("GNEWS_API_KEY", "").strip()
NEWSAPI_KEY = os.getenv("NEWSAPI_KEY", "").strip()
NEWSAPI_ENABLED = _bool("NEWSAPI_ENABLED", not IS_PRODUCTION)
NEWS_CACHE_SECONDS = int(os.getenv("NEWS_CACHE_SECONDS", "900"))

# Google Gemini - AI explanations of articles (POST /explain)
GEMINI_API_KEY = os.getenv("GEMINI_API_KEY", "").strip()
# Flash-Lite is the main model: fast (about 3-10 s) and good enough for explanations.
# Flash is the backup if Lite is busy (slower, so it is told to think only a little).
GEMINI_MODEL = os.getenv("GEMINI_MODEL", "gemini-flash-lite-latest").strip()
GEMINI_FALLBACK_MODEL = os.getenv("GEMINI_FALLBACK_MODEL", "gemini-flash-latest").strip()
EXPLAIN_CACHE_SECONDS = int(os.getenv("EXPLAIN_CACHE_SECONDS", str(24 * 3600)))

# ---------------------------------------------------------------- production security (K2)
ENABLE_DOCS = _bool("ENABLE_DOCS", not IS_PRODUCTION)
REQUIRE_AUTH = _bool("REQUIRE_AUTH", IS_PRODUCTION)
# Shared secret for Edge Functions / the scheduled job (header X-Internal-Token). Min. 32 characters.
FASTAPI_INTERNAL_TOKEN = os.getenv("FASTAPI_INTERNAL_TOKEN", "").strip()
# Supabase project URL: user access tokens are verified against its public JWKS (asymmetric keys).
SUPABASE_URL = os.getenv("SUPABASE_URL", "").strip().rstrip("/")
# Comma-separated web origins of the app, e.g. https://clario.web.app. Development default: all.
CORS_ORIGINS = [o.strip().rstrip("/") for o in os.getenv("CORS_ORIGINS", "" if IS_PRODUCTION else "*").split(",")
                if o.strip()]
RATE_LIMIT = _bool("RATE_LIMIT", IS_PRODUCTION)
RATE_LIMIT_ML_PER_MINUTE = int(os.getenv("RATE_LIMIT_ML_PER_MINUTE", "90"))    # /classify /clickbait /category
RATE_LIMIT_NEWS_PER_MINUTE = int(os.getenv("RATE_LIMIT_NEWS_PER_MINUTE", "20"))  # /news

# Folders of the trained models (each has its own predict.py)
ML_DIR = BACKEND_DIR.parent / "ml"
FAKE_NEWS_DIR = ML_DIR / "fake_news"
CLICKBAIT_DIR = ML_DIR / "clickbait"
CATEGORY_DIR = ML_DIR / "category"


def check_production_settings():
    """Fail fast at startup instead of running an open or broken server."""
    problems = []
    if REQUIRE_AUTH:
        if FASTAPI_INTERNAL_TOKEN and len(FASTAPI_INTERNAL_TOKEN) < 32:
            problems.append("FASTAPI_INTERNAL_TOKEN must be at least 32 characters")
        if not FASTAPI_INTERNAL_TOKEN and not SUPABASE_URL:
            problems.append("REQUIRE_AUTH needs FASTAPI_INTERNAL_TOKEN and/or SUPABASE_URL")
        if SUPABASE_URL and not SUPABASE_URL.startswith("https://"):
            problems.append("SUPABASE_URL must start with https://")
    if IS_PRODUCTION and "*" in CORS_ORIGINS:
        problems.append("CORS_ORIGINS must list the app's web origins in production, not *")
    if problems:
        raise RuntimeError("Invalid production settings: " + "; ".join(problems))
