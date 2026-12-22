"""POST /explain - AI explanation of a news article (beginner / intermediate / expert)."""
from fastapi import APIRouter, HTTPException

from ..schemas.explain import ExplainRequest, ExplainResponse
from ..services import explain_service

router = APIRouter(tags=["explain"])


@router.post("/explain", response_model=ExplainResponse)
def explain(req: ExplainRequest):
    """Send the article (title, description, url) and a level. The first call takes a few
    seconds (AI); the same article + level again is instant (cached)."""
    try:
        return explain_service.explain(req)
    except explain_service.ExplainError as e:
        raise HTTPException(status_code=503, detail=str(e))
