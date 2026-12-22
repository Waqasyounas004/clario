from fastapi import APIRouter

router = APIRouter(tags=["health"])


@router.get("/")
def root():
    """Welcome page: what this API offers."""
    return {
        "name": "Clario API",
        "docs": "/docs",
        "endpoints": {
            "GET /health": "server status",
            "GET /news": "latest news + fake news, clickbait and category analysis",
            "POST /classify": "fake news check  {\"text\": \"...\"}",
            "POST /clickbait": "clickbait check  {\"text\": \"headline\"}",
            "POST /category": "news category   {\"text\": \"...\"}",
        },
    }


@router.get("/health")
def health():
    return {"status": "ok"}
