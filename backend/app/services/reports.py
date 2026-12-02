"""Reporting posts and students (Deliverable 3 use case 4.4.6 Report Post, 6.2.10 Report Content;
API doc 3.9 and 5.5; SCRUM-50).

A report adds the post or account to the development team's review queue (status "open" = pending).
Nothing is hidden yet: the post stays visible and the account stays active until reviewed
(the admin decision is a separate story, API doc 6.1 / 6.2).
"""

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models import Post, Report, Student

PENDING = "open"


def _pending(db: Session, query) -> Report | None:
    return db.scalar(query.where(Report.status == PENDING).limit(1))


def report_post(db: Session, me: Student, post_id: int, reason: str) -> Report:
    """POST /posts/{postId}/report. 404 if the post doesn't exist (or was already removed),
    409 if this student already has a pending report on it."""
    post = db.get(Post, post_id)
    if post is None or post.is_removed:
        raise HTTPException(404, "Post not found")
    if _pending(db, select(Report).where(Report.reporter_id == me.id, Report.post_id == post.id)):
        raise HTTPException(409, "You've already reported this post")
    report = Report(reporter_id=me.id, post_id=post.id, reason=reason)
    db.add(report)
    db.commit()
    return report


def report_student(db: Session, me: Student, student_id: int, reason: str) -> Report:
    """POST /students/{id}/report. 400 for reporting yourself, 404 if the student doesn't exist,
    409 if this student already has a pending report on that account."""
    if student_id == me.id:
        raise HTTPException(400, "You can't report yourself")
    target = db.get(Student, student_id)
    if target is None:
        raise HTTPException(404, "Student not found")
    if _pending(db, select(Report).where(Report.reporter_id == me.id, Report.reported_student_id == target.id)):
        raise HTTPException(409, "You've already reported this student")
    report = Report(reporter_id=me.id, reported_student_id=target.id, reason=reason)
    db.add(report)
    db.commit()
    return report
