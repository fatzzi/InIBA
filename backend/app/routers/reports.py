"""Report a post or a student (API doc 5.5 and 3.9; SCRUM-50).

POST /posts/{postId}/report   {"reason": "..."} -> 200 {"reportId", "message"}
POST /students/{id}/report    {"reason": "..."} -> 200 {"reportId", "message"}
"""

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import Student
from app.schemas.reports import ReportIn, ReportOut
from app.security import get_current_user
from app.services import reports as svc

router = APIRouter(tags=["reports"])


@router.post("/posts/{post_id}/report", response_model=ReportOut, response_model_by_alias=True)
def report_post(
    post_id: int,
    body: ReportIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ReportOut:
    """Flags the post for the team's review queue. The post stays visible until reviewed."""
    return ReportOut(report_id=svc.report_post(db, me, post_id, body.reason).id)


@router.post("/students/{student_id}/report", response_model=ReportOut, response_model_by_alias=True)
def report_student(
    student_id: int,
    body: ReportIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> ReportOut:
    """Flags the account for the same review queue. The account stays active until reviewed."""
    return ReportOut(report_id=svc.report_student(db, me, student_id, body.reason).id)
