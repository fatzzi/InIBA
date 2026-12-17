"""SQLAlchemy models. Mirrors docs/class-model.md and docs/erd.md; IDs are integers (API doc 1.2)."""

from datetime import date, datetime, timezone

from sqlalchemy import (
    Boolean,
    Date,
    DateTime,
    JSON,
    Index,
    ForeignKey,
    Integer,
    String,
    Text,
    UniqueConstraint,
    text,
    true as sa_true,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base

REACTION_KINDS = ("heart", "fire", "laugh", "wow", "sad", "clap")


def _now() -> datetime:
    return datetime.now(timezone.utc)


class Student(Base):
    __tablename__ = "students"

    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(String(255), unique=True, index=True)
    password_hash: Mapped[str] = mapped_column(String(255))
    name: Mapped[str | None] = mapped_column(String(120), index=True)
    batch: Mapped[str | None] = mapped_column(String(10), index=True)
    department: Mapped[str | None] = mapped_column(String(80), index=True)
    bio: Mapped[str | None] = mapped_column(String(280))
    profile_photo: Mapped[str | None] = mapped_column(String(500))
    mood_sticker: Mapped[str | None] = mapped_column(String(40))
    mood_set_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    tags: Mapped[list[str]] = mapped_column(JSON, default=list, server_default=text("'[]'"))  # student-written, max 5 (API doc 3.3)
    role: Mapped[str] = mapped_column(String(10), default="student")  # student | admin
    is_verified: Mapped[bool] = mapped_column(Boolean, default=False)
    is_suspended: Mapped[bool] = mapped_column(Boolean, default=False)
    streak_count: Mapped[int] = mapped_column(Integer, default=0)  # unused: streak is computed from posts
    # SCRUM-70: bumped on logout so every JWT issued before it stops working.
    token_version: Mapped[int] = mapped_column(Integer, default=0, server_default=text("0"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    societies: Mapped[list["Society"]] = relationship(secondary="student_societies", back_populates="members")
    posts: Mapped[list["Post"]] = relationship(back_populates="author")


class Society(Base):
    __tablename__ = "societies"

    id: Mapped[int] = mapped_column(primary_key=True)
    name: Mapped[str] = mapped_column(String(80), unique=True)
    members: Mapped[list[Student]] = relationship(secondary="student_societies", back_populates="societies")


class StudentSociety(Base):
    __tablename__ = "student_societies"

    student_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"), primary_key=True)
    society_id: Mapped[int] = mapped_column(ForeignKey("societies.id", ondelete="CASCADE"), primary_key=True)


class OtpCode(Base):
    __tablename__ = "otp_codes"

    id: Mapped[int] = mapped_column(primary_key=True)
    student_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"), index=True)
    code_hash: Mapped[str] = mapped_column(String(255))
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    attempts: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class LocationTag(Base):
    __tablename__ = "location_tags"

    id: Mapped[int] = mapped_column(primary_key=True)
    zone_name: Mapped[str] = mapped_column(String(60), unique=True)


class Post(Base):
    __tablename__ = "posts"

    id: Mapped[int] = mapped_column(primary_key=True)
    author_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"), index=True)
    content: Mapped[str | None] = mapped_column(Text)
    image_front: Mapped[str | None] = mapped_column(String(500))
    image_back: Mapped[str | None] = mapped_column(String(500))
    location_tag_id: Mapped[int | None] = mapped_column(ForeignKey("location_tags.id"), index=True)
    is_moment: Mapped[bool] = mapped_column(Boolean, default=False)
    is_removed: Mapped[bool] = mapped_column(Boolean, default=False)
    # SCRUM-87: the author can turn the comment thread off when posting; reactions always stay on.
    comments_enabled: Mapped[bool] = mapped_column(Boolean, default=True, server_default=sa_true())
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now, index=True)

    author: Mapped[Student] = relationship(back_populates="posts")
    location_tag: Mapped[LocationTag | None] = relationship()
    reactions: Mapped[list["Reaction"]] = relationship(back_populates="post", cascade="all, delete-orphan")
    comments: Mapped[list["Comment"]] = relationship(back_populates="post", cascade="all, delete-orphan")


class Reaction(Base):
    __tablename__ = "reactions"
    __table_args__ = (UniqueConstraint("post_id", "student_id", name="uq_reaction_post_student"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    post_id: Mapped[int] = mapped_column(ForeignKey("posts.id", ondelete="CASCADE"), index=True)
    student_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"))
    kind: Mapped[str] = mapped_column(String(10))  # one of REACTION_KINDS
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    post: Mapped[Post] = relationship(back_populates="reactions")


class Comment(Base):
    __tablename__ = "comments"

    id: Mapped[int] = mapped_column(primary_key=True)
    post_id: Mapped[int] = mapped_column(ForeignKey("posts.id", ondelete="CASCADE"), index=True)
    author_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"))
    text: Mapped[str] = mapped_column(String(500))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    post: Mapped[Post] = relationship(back_populates="comments")
    author: Mapped[Student] = relationship()


class Report(Base):
    __tablename__ = "reports"
    # SCRUM-50: a student may have only one *pending* (status "open") report per post or account
    # (API doc 3.9 / 5.5, 409). They may report again after the team decided, so this is checked in
    # code (app/services/reports.py), not with a unique constraint (migration 0006 removed those).
    __table_args__ = (
        Index("ix_reports_reporter_post", "reporter_id", "post_id"),
        Index("ix_reports_reporter_student", "reporter_id", "reported_student_id"),
    )

    id: Mapped[int] = mapped_column(primary_key=True)
    reporter_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"))
    post_id: Mapped[int | None] = mapped_column(ForeignKey("posts.id", ondelete="CASCADE"), index=True)
    reported_student_id: Mapped[int | None] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"))
    reason: Mapped[str] = mapped_column(String(200))
    status: Mapped[str] = mapped_column(String(10), default="open")  # open | ignored | removed
    decided_by: Mapped[int | None] = mapped_column(ForeignKey("students.id"))
    decided_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class Feedback(Base):
    """SCRUM-81: feedback or an app rating sent from Settings (API doc: POST /feedback; Deliverable 3 6.2.11;
    wireframe 5.8). At least one of rating (1-5 stars) and message is set; the service checks that."""

    __tablename__ = "feedback"

    id: Mapped[int] = mapped_column(primary_key=True)
    student_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"), index=True)
    rating: Mapped[int | None] = mapped_column(Integer)
    message: Mapped[str | None] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class Event(Base):
    """SCRUM-85: a campus calendar event. Admins add them; students see the upcoming ones.

    An event is past once its end (or, with no end, its start) is before now; GET /events hides past events."""

    __tablename__ = "events"

    id: Mapped[int] = mapped_column(primary_key=True)
    title: Mapped[str] = mapped_column(String(100))
    description: Mapped[str | None] = mapped_column(Text)
    starts_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), index=True)
    ends_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    location_tag_id: Mapped[int | None] = mapped_column(ForeignKey("location_tags.id", ondelete="SET NULL"))
    society_id: Mapped[int | None] = mapped_column(ForeignKey("societies.id", ondelete="SET NULL"), index=True)
    created_by: Mapped[int | None] = mapped_column(ForeignKey("students.id", ondelete="SET NULL"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)

    zone: Mapped["LocationTag | None"] = relationship()
    society: Mapped["Society | None"] = relationship()


class Highlight(Base):
    __tablename__ = "highlights"

    id: Mapped[int] = mapped_column(primary_key=True)
    owner_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"), index=True)
    title: Mapped[str] = mapped_column(String(60))
    cover_url: Mapped[str | None] = mapped_column(String(500))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class HighlightPost(Base):
    __tablename__ = "highlight_posts"

    highlight_id: Mapped[int] = mapped_column(ForeignKey("highlights.id", ondelete="CASCADE"), primary_key=True)
    post_id: Mapped[int] = mapped_column(ForeignKey("posts.id", ondelete="CASCADE"), primary_key=True)
    # SCRUM-37: order of posts inside the highlight; position 0 is the cover.
    position: Mapped[int] = mapped_column(Integer, default=0, server_default=text("0"))


class SpottedAt(Base):
    __tablename__ = "spotted_at"

    id: Mapped[int] = mapped_column(primary_key=True)
    student_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"), unique=True)
    location_tag_id: Mapped[int | None] = mapped_column(ForeignKey("location_tags.id"))
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class DeviceToken(Base):
    __tablename__ = "device_tokens"

    id: Mapped[int] = mapped_column(primary_key=True)
    student_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"), index=True)
    token: Mapped[str] = mapped_column(String(500), unique=True)
    platform: Mapped[str] = mapped_column(String(10))  # android | ios
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class MomentWindow(Base):
    """One row per student per day: the random time their IBA Moment opens and the 2-minute close."""

    __tablename__ = "moment_windows"
    __table_args__ = (UniqueConstraint("student_id", "day", name="uq_moment_window_student_day"),)

    id: Mapped[int] = mapped_column(primary_key=True)
    student_id: Mapped[int] = mapped_column(ForeignKey("students.id", ondelete="CASCADE"))
    day: Mapped[date] = mapped_column(Date)
    opens_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    closes_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    # SCRUM-82: set once the "your IBA Moment is open" push was sent, so it goes out only once per day.
    notified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
