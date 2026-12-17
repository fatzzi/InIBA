"""Auto-generated profile tags (SCRUM-35): short, playful labels derived from how a student posts.

Rule-based, no ML. Only the last WINDOW_DAYS campus days (Asia/Karachi) of non-removed posts count, so tags follow
recent habits. At most MAX_TAGS tags are shown, in the fixed priority order of RULES. These are separate from the
`tags` a student writes on their own profile (API doc 3.3) and cannot be edited.
"""

from collections.abc import Callable, Sequence
from dataclasses import dataclass
from datetime import date, datetime, timedelta, timezone
from zoneinfo import ZoneInfo

from sqlalchemy import select
from sqlalchemy.orm import Session, selectinload

from app.models import Post

CAMPUS_TZ = ZoneInfo("Asia/Karachi")
WINDOW_DAYS = 14
MAX_TAGS = 3
MIN_POSTS = 3  # share-based rules need at least this many posts, so one late post is not a habit
LONG_TEXT = 100  # characters for a text-only post to count as a story


@dataclass(frozen=True)
class PostFact:
    """What the rules need from one post. `at` is campus local time."""

    at: datetime
    zone: str | None = None
    text_len: int = 0
    has_photo: bool = False
    is_moment: bool = False


@dataclass(frozen=True)
class Habits:
    posts: Sequence[PostFact]
    streak: int

    def share(self, pred: Callable[[PostFact], bool]) -> float:
        return sum(map(pred, self.posts)) / len(self.posts) if self.posts else 0.0

    def count(self, pred: Callable[[PostFact], bool]) -> int:
        return sum(map(pred, self.posts))

    @property
    def enough(self) -> bool:
        return len(self.posts) >= MIN_POSTS


def _hour_in(start: int, end: int) -> Callable[[PostFact], bool]:
    return lambda p: start <= p.at.hour < end


def _zone_is(name: str) -> Callable[[PostFact], bool]:
    return lambda p: (p.zone or "").strip().lower() == name


RULES: list[tuple[str, Callable[[Habits], bool]]] = [
    ("on fire", lambda h: h.streak >= 7),
    ("night owl", lambda h: h.enough and h.share(_hour_in(21, 24)) >= 0.5),
    ("need coffee", lambda h: h.count(_hour_in(0, 6)) >= 2),
    ("early bird", lambda h: h.enough and h.share(_hour_in(6, 9)) >= 0.5),
    ("bookworm", lambda h: h.count(_zone_is("library")) >= 3),
    ("explorer", lambda h: len({p.zone for p in h.posts if p.zone}) >= 4),
    ("weekend warrior", lambda h: h.enough and h.share(lambda p: p.at.weekday() >= 5) >= 0.5),
    ("storyteller", lambda h: h.count(lambda p: not p.has_photo and p.text_len >= LONG_TEXT) >= 3),
    ("moment chaser", lambda h: h.count(lambda p: p.is_moment) >= 3),
    ("regular", lambda h: len({p.at.date() for p in h.posts}) >= 10),
]


def tags_for(posts: Sequence[PostFact], streak: int) -> list[str]:
    """The pure rule engine: every matching tag in priority order, capped at MAX_TAGS."""
    habits = Habits(posts=posts, streak=streak)
    return [tag for tag, rule in RULES if rule(habits)][:MAX_TAGS]


def _local(ts: datetime) -> datetime:
    if ts.tzinfo is None:  # SQLite drops tzinfo; values are stored in UTC
        ts = ts.replace(tzinfo=timezone.utc)
    return ts.astimezone(CAMPUS_TZ)


def window_start(today: date) -> datetime:
    """UTC start of the first campus day in the window (today counts as day 1)."""
    first = today - timedelta(days=WINDOW_DAYS - 1)
    return datetime.combine(first, datetime.min.time(), tzinfo=CAMPUS_TZ).astimezone(timezone.utc)


def compute_auto_tags(db: Session, student_id: int, streak: int, now: datetime | None = None) -> list[str]:
    now = now or datetime.now(timezone.utc)
    posts = db.scalars(
        select(Post)
        .where(
            Post.author_id == student_id,
            Post.is_removed.is_(False),
            Post.created_at >= window_start(_local(now).date()),
        )
        .options(selectinload(Post.location_tag))
    ).all()
    facts = [
        PostFact(
            at=_local(p.created_at),
            zone=p.location_tag.zone_name if p.location_tag else None,
            text_len=len((p.content or "").strip()),
            has_photo=bool(p.image_back or p.image_front),
            is_moment=bool(p.is_moment),
        )
        for p in posts
    ]
    return tags_for(facts, streak)
