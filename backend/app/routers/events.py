"""Campus calendar (SCRUM-85).

GET    /events              JWT: upcoming events, soonest first; ?society=<name> filters; offset/limit paging
                            -> {isMore, items[]}; 400 for an unknown society
POST   /events              admin only: add an event -> 201 EventOut; 400 invalid (over already, end before
                            start, unknown zone or society); 403 for students
DELETE /events/{eventId}    admin only: remove an event -> 204; 404 if it does not exist
Errors use the standard {code, message} body.
"""

from fastapi import APIRouter, Depends, Query, Response, status
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import Student
from app.pagination import DEFAULT_LIMIT, MAX_LIMIT
from app.schemas.events import EventIn, EventOut, EventPage
from app.security import get_current_user, require_admin
from app.services import events as svc

router = APIRouter(prefix="/events", tags=["events"])


@router.get("", response_model=EventPage, response_model_by_alias=True)
def list_events(
    society: str | None = Query(None, max_length=80, description="Only this society's events"),
    offset: int = Query(0, ge=0),
    limit: int = Query(DEFAULT_LIMIT, ge=1, le=MAX_LIMIT, description="Default 20, max 50"),
    _: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> EventPage:
    return svc.upcoming(db, society, offset, limit)


@router.post("", status_code=status.HTTP_201_CREATED, response_model=EventOut, response_model_by_alias=True)
def add_event(body: EventIn, admin: Student = Depends(require_admin), db: Session = Depends(get_db)) -> EventOut:
    return svc.create(db, admin, body)


@router.delete("/{event_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_event(event_id: int, _: Student = Depends(require_admin), db: Session = Depends(get_db)) -> Response:
    svc.delete(db, event_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
