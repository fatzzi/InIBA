"""Manual moderation by the development team (API doc 6.1 and 6.2; Deliverable 3 use case 4.4.6;
SCRUM-53). Only role = admin may call these (app.security.require_admin, 403 for students).

A report's `status` column stores the decision: open (= pending), ignored, removed.
"""

from datetime import datetime, timezone

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.media_urls import UrlFn
from app.models import Post, Report, Student
from app.pagination import DEFAULT_LIMIT, paginate
from app.schemas.admin import DecisionOut, ReportItem, ReportQueue
from app.schemas.posts import Author
from app.services import posts as post_svc

PENDING = "open"
STATUS_FOR = {"ignore": "ignored", "remove": "removed"}


def _identity(url: str | None) -> str | None:
    return url


def queue(
    db: Session,
    admin: Student,
    target_type: str | None = None,
    offset: int = 0,
    limit: int = DEFAULT_LIMIT,
    url: UrlFn = _identity,
) -> ReportQueue:
    """GET /admin/reports: reports not decided yet, oldest first."""
    query = select(Report).where(Report.status == PENDING).order_by(Report.created_at.asc(), Report.id.asc())
    if target_type == "post":
        query = query.where(Report.post_id.is_not(None))
    elif target_type == "student":
        query = query.where(Report.reported_student_id.is_not(None))

    page = paginate(db, query, offset, limit)
    reports: list[Report] = list(page["items"])

    post_ids = {r.post_id for r in reports if r.post_id is not None}
    posts = {p.id: p for p in db.scalars(select(Post).where(Post.id.in_(post_ids)))} if post_ids else {}
    post_out = {o.post_id: o for o in post_svc.to_out_many(db, list(posts.values()), admin, url)}
    student_ids = {r.reported_student_id for r in reports if r.reported_student_id is not None}
    students = {s.id: s for s in db.scalars(select(Student).where(Student.id.in_(student_ids)))} if student_ids else {}

    items = []
    for r in reports:
        target = "post" if r.post_id is not None else "student"
        student = students.get(r.reported_student_id) if target == "student" else None
        items.append(
            ReportItem(
                report_id=r.id,
                target_type=target,
                reason=r.reason,
                reported_by=r.reporter_id,
                created_at=r.created_at,
                post=post_out.get(r.post_id) if target == "post" else None,
                student=Author(student_id=student.id, name=student.name, profile_photo=url(student.profile_photo))
                if student
                else None,
            )
        )
    return ReportQueue(is_more=page["isMore"], items=items)


def decide(db: Session, admin: Student, report_id: int, decision: str) -> DecisionOut:
    """POST /admin/reports/{reportId}/decision.
    remove: post report -> post.isRemoved = true (hidden from the feed);
            student report -> account suspended (login 403, hidden from the feed).
    ignore: nothing else changes."""
    report = db.get(Report, report_id)
    if report is None:
        raise HTTPException(404, "Report not found")
    if report.status != PENDING:
        raise HTTPException(409, "Report was already decided")

    target = "post" if report.post_id is not None else "student"
    effect = "none"
    if decision == "remove":
        if target == "post":
            post = db.get(Post, report.post_id)
            if post is not None:
                post.is_removed = True
            effect = "post_removed"
        else:
            student = db.get(Student, report.reported_student_id)
            if student is not None:
                student.is_suspended = True
            effect = "student_suspended"

    report.status = STATUS_FOR[decision]
    report.decided_by = admin.id
    report.decided_at = datetime.now(timezone.utc)
    db.commit()
    return DecisionOut(report_id=report.id, target_type=target, decision=decision, effect=effect)
