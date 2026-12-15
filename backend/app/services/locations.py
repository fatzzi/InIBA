"""Campus heat map (SCRUM-86; project proposal: posts with a location tag "can be grouped into a live campus heat
map of where students are posting from").

Counts today's posts per preset zone. "Today" is the campus (Karachi) day, as for the IBA Moment and the feed lock.
Only posts the feed would show are counted (not removed; author verified and not suspended), so a zone's number
matches what the feed filtered to that zone shows. Zones with no posts today are included with 0.
"""

from datetime import datetime, time, timedelta, timezone

from sqlalchemy import and_, func, select
from sqlalchemy.orm import Session

from app.models import LocationTag, Post, Student
from app.schemas.posts import CampusActivity, ZoneActivity
from app.services.profile import CAMPUS_TZ


def campus_day(now: datetime) -> tuple[datetime, datetime, str]:
    """UTC start and end of the campus day that contains [now], and that day as YYYY-MM-DD."""
    day = now.astimezone(CAMPUS_TZ).date()
    start = datetime.combine(day, time.min, CAMPUS_TZ).astimezone(timezone.utc)
    return start, start + timedelta(days=1), day.isoformat()


def activity(db: Session, now: datetime | None = None) -> CampusActivity:
    start, end, day = campus_day(now or datetime.now(timezone.utc))
    visible_today = (
        select(Post.location_tag_id.label("tag_id"), func.count(Post.id).label("n"))
        .join(Post.author)
        .where(
            Post.location_tag_id.is_not(None),
            Post.created_at >= start,
            Post.created_at < end,
            Post.is_removed.is_(False),
            Student.is_verified.is_(True),
            Student.is_suspended.is_(False),
        )
        .group_by(Post.location_tag_id)
        .subquery()
    )
    rows = db.execute(
        select(LocationTag.id, LocationTag.zone_name, func.coalesce(visible_today.c.n, 0))
        .outerjoin(visible_today, and_(visible_today.c.tag_id == LocationTag.id))
        .order_by(LocationTag.id)
    ).all()
    items = [ZoneActivity(tag_id=tag_id, zone_name=name, post_count=n) for tag_id, name, n in rows]
    return CampusActivity(date=day, total=sum(i.post_count for i in items), items=items)
