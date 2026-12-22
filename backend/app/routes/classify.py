"""POST /classify - fake news check for any text."""
from fastapi import APIRouter

from ..schemas.classify import ClassifyRequest, ClassifyResponse
from ..services import classifier

router = APIRouter(tags=["classify"])


@router.post("/classify", response_model=ClassifyResponse)
def classify(req: ClassifyRequest):
    """Headline + short description works best."""
    return classifier.classify(req.text)
