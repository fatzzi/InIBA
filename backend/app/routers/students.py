"""Student search (API doc 3.1; SCRUM-27).

GET /students/search?q=sara&offset=0&limit=20 -> 200 {"isMore", "items": [{studentId, name, batch,
department, profilePhoto}]}; 400 when q is empty; 401 without a valid token.
"""

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.orm import Session

from app.db import get_db
from app.media_urls import absolute_url_fn
from app.models import Student
from app.pagination import DEFAULT_LIMIT, MAX_LIMIT
from app.schemas.search import StudentSearchPage
from app.security import get_current_user
from app.services import search as svc

router = APIRouter(prefix="/students", tags=["students"])


@router.get("/search", response_model=StudentSearchPage, response_model_by_alias=True)
def search_students(
    request: Request,
    q: str = Query(..., description="Name or batch to search for"),
    offset: int = Query(0, ge=0),
    limit: int = Query(DEFAULT_LIMIT, ge=1, le=MAX_LIMIT, description="Default 20, max 50"),
    _: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> StudentSearchPage:
    return svc.search(db, q, offset, limit, absolute_url_fn(request))
