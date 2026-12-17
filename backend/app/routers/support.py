"""Help & FAQ and feedback (SCRUM-81; API doc endpoint summary; wireframes 5.7 and 5.8).

GET  /support/faq   public: FAQ items and the team's contact email
POST /feedback      JWT: {"rating"?: 1-5, "message"?: text} -> 201 {feedbackId, message}; 400 when both are
                    missing or invalid; 401 without a token. Errors use the standard {code, message} body.
"""

from fastapi import APIRouter, Depends, status
from sqlalchemy.orm import Session

from app.config import get_settings
from app.db import get_db
from app.models import Feedback, Student
from app.schemas.support import FaqItem, FaqOut, FeedbackIn, FeedbackOut
from app.security import get_current_user

router = APIRouter(tags=["support"])

# Wireframe 5.7. The report answer describes the shipped app ("···" menu), not the wireframe's flag icon.
FAQ = [
    FaqItem(question="What is IBA Moment?", answer="A daily random time when everyone has 2 minutes to post."),
    FaqItem(question="Why only @khi.iba.edu.pk?", answer="InIBA is a closed community for IBA students."),
    FaqItem(question="How do I report a post?", answer="Tap ··· on any post, then Report post."),
]


@router.get("/support/faq", response_model=FaqOut, response_model_by_alias=True)
def faq() -> FaqOut:
    """Public: the app can show help before anyone logs in."""
    return FaqOut(contact_email=get_settings().support_email.strip() or None, items=FAQ)


@router.post(
    "/feedback",
    status_code=status.HTTP_201_CREATED,
    response_model=FeedbackOut,
    response_model_by_alias=True,
)
def send_feedback(
    body: FeedbackIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> FeedbackOut:
    """Store the rating and/or message with the student's id, for the team to read."""
    row = Feedback(student_id=me.id, rating=body.rating, message=body.message)
    db.add(row)
    db.commit()
    return FeedbackOut(feedback_id=row.id, message="Thanks for your feedback!")
