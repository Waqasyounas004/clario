"""POST /category - news category for any text."""
from fastapi import APIRouter

from ..schemas.classify import CategoryRequest, CategoryResponse
from ..services import category

router = APIRouter(tags=["category"])


@router.post("/category", response_model=CategoryResponse)
def detect_category(req: CategoryRequest):
    """Title + short description works best. Returns the top category and the top 3."""
    return category.classify_category(req.text)
