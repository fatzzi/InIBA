"""Admin queue of reported posts (FastAPI + SQLAlchemy 2.0)."""
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel
from sqlalchemy import ForeignKey, String, UniqueConstraint, func, select
from sqlalchemy.orm import Mapped, Session, mapped_column

# CHANGE THESE imports to match your project
# CHANGE THESE imports to match your project
from app.db import Base, get_db
from app.security import get_current_user
from app.models import Post, Report, Report as ExistingReport, Student as User
# ---------- Table (move to your models file if you prefer) ----------
#class Report(Base):
    ##__tablename__ = "reports"
    # one student can report the same post only once
   ### __table_args__ = (UniqueConstraint("post_id", "reporter_id"),)

    #id: Mapped[int] = mapped_column(primary_key=True)
    #post_id: Mapped[int] = mapped_column(ForeignKey("posts.id"), index=True)
    #reporter_id: Mapped[int] = mapped_column(ForeignKey("users.id"))
    #reason: Mapped[str] = mapped_column(String(50))
    #status: Mapped[str] = mapped_column(String(20), default="pending")
    #created_at: Mapped[datetime] = mapped_column(server_default=func.now())#


# ---------- Response shapes ----------
class QueueItem(BaseModel):
    post_id: int
    content: str
    author_id: int
    report_count: int
    reasons: dict[str, int]      # e.g. {"spam": 3, "harassment": 1}
    latest_report_at: datetime


class QueuePage(BaseModel):
    total: int
    items: list[QueueItem]


# ---------- Admin check ----------
def require_admin(user: User = Depends(get_current_user)) -> User:
    if user.role != "admin":
        raise HTTPException(status_code=403, detail="Admins only")
    return user

router = APIRouter(prefix="/admin", tags=["admin"])


@router.get("/reports", response_model=QueuePage)
def report_queue(
    limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0),
    db: Session = Depends(get_db),
    _admin: User = Depends(require_admin),
):
    pending = Report.status == "pending"

    total = db.scalar(select(func.count(func.distinct(Report.post_id))).where(pending))

    # one row per reported post, most reported first
    grouped = (
        select(
            Report.post_id,
            func.count(Report.id).label("report_count"),
            func.max(Report.created_at).label("latest"),
        )
        .where(pending)
        .group_by(Report.post_id)
        .subquery()
    )
    rows = db.execute(
        select(Post, grouped.c.report_count, grouped.c.latest)
        .join(grouped, grouped.c.post_id == Post.id)
        .order_by(grouped.c.report_count.desc(), grouped.c.latest.desc(), Post.id)
        .limit(limit)
        .offset(offset)
    ).all()

    # reason breakdown for just the posts on this page
    reasons: dict[int, dict[str, int]] = {}
    post_ids = [post.id for post, _, _ in rows]
    for post_id, reason, n in db.execute(
        select(Report.post_id, Report.reason, func.count())
        .where(pending, Report.post_id.in_(post_ids))
        .group_by(Report.post_id, Report.reason)
    ):
        reasons.setdefault(post_id, {})[reason] = n

    return QueuePage(
        total=total or 0,
        items=[
            QueueItem(
                post_id=post.id,
                content=post.content,
                author_id=post.author_id,
                report_count=count,
                reasons=reasons[post.id],
                latest_report_at=latest,
            )
            for post, count, latest in rows
        ],
    )