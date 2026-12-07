"""Admin queue and moderation actions for reported posts (FastAPI + SQLAlchemy 2.0)."""
from datetime import datetime

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel
from sqlalchemy import delete, func, select, update
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import Post, Report, Student
from app.security import require_admin


# ---------- Response shapes ----------
class QueueItem(BaseModel):
    post_id: int
    content: str
    author_id: int
    report_count: int
    reasons: dict[str, int]  # e.g. {"spam": 3, "harassment": 1}
    latest_report_at: datetime


class QueuePage(BaseModel):
    total: int
    items: list[QueueItem]


router = APIRouter(prefix="/admin", tags=["admin"])


@router.get("/reports", response_model=QueuePage)
def report_queue(
    limit: int = Query(20, ge=1, le=100),
    offset: int = Query(0, ge=0),
    db: Session = Depends(get_db),
    _admin: Student = Depends(require_admin),
):
    pending = Report.status == "pending"

    total = db.scalar(select(func.count(func.distinct(Report.post_id))).where(pending))

    # One row per reported post, most reported first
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

    # Reason breakdown for just the posts on this page
    reasons: dict[int, dict[str, int]] = {}
    post_ids = [post.id for post, _, _ in rows]
    if post_ids:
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
                reasons=reasons.get(post.id, {}),
                latest_report_at=latest,
            )
            for post, count, latest in rows
        ],
    )


@router.post("/posts/{post_id}/ignore")
def ignore_reports(
    post_id: int,
    db: Session = Depends(get_db),
    _admin: Student = Depends(require_admin),
):
    """Reports were not valid: clear them from the queue, keep the post."""
    updated = db.execute(
        update(Report)
        .where(Report.post_id == post_id, Report.status == "pending")
        .values(status="ignored")
    ).rowcount
    if updated == 0:
        raise HTTPException(status_code=404, detail="No pending reports for this post")
    db.commit()
    return {"post_id": post_id, "ignored_reports": updated}


@router.delete("/posts/{post_id}")
def remove_post(
    post_id: int,
    db: Session = Depends(get_db),
    _admin: Student = Depends(require_admin),
):
    """Reports were valid: delete the post (and its reports) so the feed is safe."""
    post = db.get(Post, post_id)
    if post is None:
        raise HTTPException(status_code=404, detail="Post not found")
    removed = db.execute(delete(Report).where(Report.post_id == post_id)).rowcount
    db.delete(post)
    db.commit()
    return {"post_id": post_id, "removed": True, "reports_cleared": removed}
