"""Spotted at: where on campus students choose to say they are (API doc 4.7, 4.8; SCRUM-38).

- A student sets their own zone from the preset list (GET /locations) or clears it.
- An entry expires 2 hours after it was set.
- Only students who set a status appear on the ticker (opt-in, Deliverable 3 §6.2.1 Privacy).
- The server only ever receives a zone id, never coordinates (API doc 4.8).
"""

from datetime import datetime, timedelta, timezone

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.media_urls import UrlFn
from app.models import LocationTag, SpottedAt, Student
from app.pagination import DEFAULT_LIMIT, paginate
from app.schemas.posts import Author
from app.schemas.spotted import SpottedEntry, SpottedPage, SpottedStatus

EXPIRES_AFTER = timedelta(hours=2)


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def _as_utc(ts: datetime) -> datetime:
    if ts.tzinfo is None:  # SQLite drops tzinfo; values are stored in UTC
        return ts.replace(tzinfo=timezone.utc)
    return ts.astimezone(timezone.utc)


def _identity(url: str | None) -> str | None:
    return url


def set_status(db: Session, me: Student, tag_id: int | None) -> SpottedStatus:
    """PUT /spotted-at. A zone sets (or moves) the status and restarts the 2 hours; null clears it."""
    tag = None
    if tag_id is not None:
        tag = db.get(LocationTag, tag_id)
        if tag is None:
            raise HTTPException(400, "Unknown tagId")

    row = db.scalar(select(SpottedAt).where(SpottedAt.student_id == me.id))
    if row is None:
        row = SpottedAt(student_id=me.id)
        db.add(row)
    row.location_tag_id = tag.id if tag else None
    row.updated_at = utc_now()
    db.commit()

    if tag is None:
        return SpottedStatus(tag_id=None, zone_name=None, since=None, expires_at=None)
    since = _as_utc(row.updated_at)
    return SpottedStatus(tag_id=tag.id, zone_name=tag.zone_name, since=since, expires_at=since + EXPIRES_AFTER)


def ticker(
    db: Session,
    zone: int | None = None,
    offset: int = 0,
    limit: int = DEFAULT_LIMIT,
    url: UrlFn = _identity,
) -> SpottedPage:
    """GET /spotted-at. Active entries (set less than 2 hours ago), most recently set first."""
    if zone is not None and db.get(LocationTag, zone) is None:
        raise HTTPException(400, "Invalid zone")

    query = (
        select(SpottedAt)
        .join(Student, Student.id == SpottedAt.student_id)
        .where(
            SpottedAt.location_tag_id.is_not(None),
            SpottedAt.updated_at > utc_now() - EXPIRES_AFTER,
            Student.is_verified.is_(True),
            Student.is_suspended.is_(False),
        )
        .order_by(SpottedAt.updated_at.desc(), SpottedAt.id.desc())
    )
    if zone is not None:
        query = query.where(SpottedAt.location_tag_id == zone)

    page = paginate(db, query, offset, limit)  # caps limit at 50
    rows: list[SpottedAt] = list(page["items"])
    students = {s.id: s for s in db.scalars(select(Student).where(Student.id.in_([r.student_id for r in rows])))}
    tags = {t.id: t for t in db.scalars(select(LocationTag).where(LocationTag.id.in_([r.location_tag_id for r in rows])))}

    items = []
    for r in rows:
        student, tag, since = students[r.student_id], tags[r.location_tag_id], _as_utc(r.updated_at)
        items.append(
            SpottedEntry(
                student=Author(student_id=student.id, name=student.name, profile_photo=url(student.profile_photo)),
                tag_id=tag.id,
                zone_name=tag.zone_name,
                since=since,
                expires_at=since + EXPIRES_AFTER,
            )
        )
    return SpottedPage(is_more=page["isMore"], items=items)
