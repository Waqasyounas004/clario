"""POST /clickbait - clickbait check for a headline."""
from fastapi import APIRouter

from ..schemas.classify import ClickbaitRequest, ClickbaitResponse
from ..services import clickbait

router = APIRouter(tags=["clickbait"])


@router.post("/clickbait", response_model=ClickbaitResponse)
def detect_clickbait(req: ClickbaitRequest):
    """Send the headline (title) only."""
    return clickbait.detect(req.text)
