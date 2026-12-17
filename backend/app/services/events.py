"""Campus calendar (SCRUM-85): list upcoming events, and let admins add or delete them.

"Upcoming" means not over yet: the end time (or, with no end time, the start time) is now or later, so an
event that is happening right now still shows. Events come soonest first.
"""

from datetime import datetime, timezone
from zoneinfo import ZoneInfo

from fastapi import HTTPException
from sqlalchemy import Select, func, or_, and_, select
from sqlalchemy.orm import Session

from app.models import Event, LocationTag, Society, Student
from app.pagination import DEFAULT_LIMIT, paginate
from app.schemas.events import EventIn, EventOut, EventPage
from app.schemas.posts import LocationTagOut

CAMPUS_TZ = ZoneInfo("Asia/Karachi")


def _as_utc(ts: datetime) -> datetime:
    """SQLite drops tzinfo; stored values are UTC."""
    return ts.replace(tzinfo=timezone.utc) if ts.tzinfo is None else ts.astimezone(timezone.utc)


def _from_client(ts: datetime) -> datetime:
    """A time with no offset is campus time (Asia/Karachi)."""
    return (ts.replace(tzinfo=CAMPUS_TZ) if ts.tzinfo is None else ts).astimezone(timezone.utc)


def _society_by_name(db: Session, name: str) -> Society:
    society = db.scalar(select(Society).where(func.lower(func.trim(Society.name)) == name.strip().lower()))
    if society is None:
        raise HTTPException(400, "Unknown society")
    return society


def to_out(event: Event) -> EventOut:
    return EventOut(
        event_id=event.id,
        title=event.title,
        description=event.description,
        starts_at=_as_utc(event.starts_at),
        ends_at=_as_utc(event.ends_at) if event.ends_at else None,
        zone=LocationTagOut(tag_id=event.zone.id, zone_name=event.zone.zone_name) if event.zone else None,
        society=event.society.name if event.society else None,
    )


def upcoming_query(now: datetime, society_id: int | None = None) -> Select:
    query = select(Event).where(
        or_(
            and_(Event.ends_at.is_not(None), Event.ends_at >= now),
            and_(Event.ends_at.is_(None), Event.starts_at >= now),
        )
    )
    if society_id is not None:
        query = query.where(Event.society_id == society_id)
    return query.order_by(Event.starts_at, Event.id)


def upcoming(
    db: Session,
    society: str | None = None,
    offset: int = 0,
    limit: int = DEFAULT_LIMIT,
    now: datetime | None = None,
) -> EventPage:
    society_id = _society_by_name(db, society).id if society and society.strip() else None
    page = paginate(db, upcoming_query(now or datetime.now(timezone.utc), society_id), offset, limit)
    return EventPage(is_more=page["isMore"], items=[to_out(e) for e in page["items"]])


def create(db: Session, admin: Student, body: EventIn, now: datetime | None = None) -> EventOut:
    now = now or datetime.now(timezone.utc)
    starts_at = _from_client(body.starts_at)
    ends_at = _from_client(body.ends_at) if body.ends_at else None
    if (ends_at or starts_at) < now:
        raise HTTPException(400, "Event is already over")
    if ends_at is not None and ends_at <= starts_at:
        raise HTTPException(400, "End time must be after the start time")
    if body.zone_id is not None and db.get(LocationTag, body.zone_id) is None:
        raise HTTPException(400, "Unknown zone")
    society = _society_by_name(db, body.society) if body.society else None

    event = Event(
        title=body.title,
        description=body.description,
        starts_at=starts_at,
        ends_at=ends_at,
        location_tag_id=body.zone_id,
        society_id=society.id if society else None,
        created_by=admin.id,
    )
    db.add(event)
    db.commit()
    db.refresh(event)
    return to_out(event)


def delete(db: Session, event_id: int) -> None:
    event = db.get(Event, event_id)
    if event is None:
        raise HTTPException(404, "Event not found")
    db.delete(event)
    db.commit()
