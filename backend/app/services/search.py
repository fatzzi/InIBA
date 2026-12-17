"""Find people (API doc 3.1; FR 6; Deliverable 3 use case 4.2.1; SCRUM-27).

A direct lookup against the verified-student table: q matches part of a name (case-insensitive) or
a batch. Suspended accounts are left out (API doc 6.2: a removed student disappears from search).
Started from Oliya's feature/SCRUM-27-student-search branch.
"""

from fastapi import HTTPException
from sqlalchemy import or_, select
from sqlalchemy.orm import Session

from app.media_urls import UrlFn
from app.models import Student
from app.pagination import DEFAULT_LIMIT, paginate
from app.schemas.search import StudentResult, StudentSearchPage


def _identity(url: str | None) -> str | None:
    return url


def _like(text: str) -> str:
    """'%text%' with the LIKE wildcards in the text escaped, so "50%" or "a_b" match literally."""
    return "%" + text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_") + "%"


def search(
    db: Session, q: str, offset: int = 0, limit: int = DEFAULT_LIMIT, url: UrlFn = _identity
) -> StudentSearchPage:
    q = q.strip()
    if not q:
        raise HTTPException(400, "q is empty")
    pattern = _like(q)
    query = (
        select(Student)
        .where(
            Student.is_verified.is_(True),
            Student.is_suspended.is_(False),
            or_(Student.name.ilike(pattern, escape="\\"), Student.batch.ilike(pattern, escape="\\")),
        )
        .order_by(Student.name.asc(), Student.id.asc())
    )
    page = paginate(db, query, offset, limit)
    return StudentSearchPage(
        is_more=page["isMore"],
        items=[
            StudentResult(
                student_id=s.id,
                name=s.name,
                batch=s.batch,
                department=s.department,
                profile_photo=url(s.profile_photo),
            )
            for s in page["items"]
        ],
    )
