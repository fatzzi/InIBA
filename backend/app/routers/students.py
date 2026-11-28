"""Student search endpoint (SCRUM-27)."""

from typing import Optional

from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import or_
from sqlalchemy.orm import Session

from app.db import get_db
from app.media_urls import absolute_url_fn
from app.models import Student
from app.pagination import DEFAULT_LIMIT
from app.schemas.profile import StudentSearchOut
from app.security import get_current_user

router = APIRouter(prefix="/students", tags=["students"])


@router.get("/search", response_model=list[StudentSearchOut])
def search_students(
    request: Request,
    q: Optional[str] = Query(None, description="Search by student name or batch"),
    name: Optional[str] = Query(None, description="Filter by student name"),
    batch: Optional[str] = Query(None, description="Filter by batch"),
    limit: int = Query(DEFAULT_LIMIT, ge=1, le=50),
    offset: int = Query(0, ge=0),
    db: Session = Depends(get_db),
    current_student: Student = Depends(get_current_user),
):
    q = q.strip() if q else None
    name = name.strip() if name else None
    batch = batch.strip() if batch else None

    if not any([q, name, batch]):
        return []

    query = db.query(Student).filter(
        Student.id != current_student.id,
        Student.is_verified.is_(True),
        Student.is_suspended.is_(False),
    )

    if q:
        query = query.filter(
            or_(
                Student.name.ilike(f"%{q}%"),
                Student.batch.ilike(f"%{q}%"),
            )
        )
    if name:
        query = query.filter(Student.name.ilike(f"%{name}%"))
    if batch:
        query = query.filter(Student.batch.ilike(f"%{batch}%"))

    students = (
        query.order_by(Student.name.asc().nulls_last())
        .offset(offset)
        .limit(limit)
        .all()
    )

    url_fn = absolute_url_fn(request)

    return [
        StudentSearchOut(
            student_id=s.id,
            name=s.name,
            batch=s.batch,
            department=s.department,
            profile_photo=url_fn(s.profile_photo) if s.profile_photo else None,
            mood_sticker=s.mood_sticker,
        )
        for s in students
    ]
