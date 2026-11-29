"""Spotted at ticker (API doc 4.7, 4.8; SCRUM-38).

GET /spotted-at   students who chose to show where on campus they are (entries expire after 2 hours)
PUT /spotted-at   set or clear the caller's own status ({"tagId": 1} or {"tagId": null})
"""

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy.orm import Session

from app.db import get_db
from app.media_urls import absolute_url_fn
from app.models import Student
from app.pagination import DEFAULT_LIMIT, MAX_LIMIT
from app.schemas.spotted import SpottedIn, SpottedPage, SpottedStatus
from app.security import get_current_user
from app.services import spotted as svc

router = APIRouter(prefix="/spotted-at", tags=["feed"])


@router.get("", response_model=SpottedPage, response_model_by_alias=True)
def get_ticker(
    request: Request,
    zone: int | None = Query(None, description="Only entries for this LocationTag tagId"),
    offset: int = Query(0, ge=0),
    limit: int = Query(DEFAULT_LIMIT, ge=1, le=MAX_LIMIT, description="Default 20, max 50"),
    _: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SpottedPage:
    return svc.ticker(db, zone, offset, limit, absolute_url_fn(request))


@router.put("", response_model=SpottedStatus, response_model_by_alias=True)
def put_status(
    body: SpottedIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> SpottedStatus:
    """The zone always comes from the preset list; the app never sends coordinates."""
    return svc.set_status(db, me, body.tag_id)
