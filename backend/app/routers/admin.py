"""Admin moderation (API doc 6.1, 6.2) and the review page (SCRUM-53).

GET  /admin/reports                       review queue (admin only; students get 403)
POST /admin/reports/{reportId}/decision   {"decision": "ignore" | "remove"}
GET  /admin/review                        the review web page (wireframes 5.5 / 5.6); it logs in
                                          with POST /auth/login and calls the two endpoints above
"""

from pathlib import Path

from fastapi import APIRouter, Depends, Query, Request
from fastapi.responses import FileResponse
from sqlalchemy.orm import Session

from app.db import get_db
from app.media_urls import absolute_url_fn
from app.models import Student
from app.pagination import DEFAULT_LIMIT, MAX_LIMIT
from app.schemas.admin import DecisionIn, DecisionOut, ReportQueue, TargetType
from app.security import require_admin
from app.services import admin as svc

router = APIRouter(prefix="/admin", tags=["admin"])

REVIEW_PAGE = Path(__file__).resolve().parent.parent / "static" / "admin_review.html"


@router.get("/reports", response_model=ReportQueue, response_model_by_alias=True)
def review_queue(
    request: Request,
    target_type: TargetType | None = Query(None, alias="targetType", description="post or student"),
    offset: int = Query(0, ge=0),
    limit: int = Query(DEFAULT_LIMIT, ge=1, le=MAX_LIMIT, description="Default 20, max 50"),
    admin: Student = Depends(require_admin),
    db: Session = Depends(get_db),
) -> ReportQueue:
    return svc.queue(db, admin, target_type, offset, limit, absolute_url_fn(request))


@router.post("/reports/{report_id}/decision", response_model=DecisionOut, response_model_by_alias=True)
def decide(
    report_id: int,
    body: DecisionIn,
    admin: Student = Depends(require_admin),
    db: Session = Depends(get_db),
) -> DecisionOut:
    return svc.decide(db, admin, report_id, body.decision)


@router.get("/review", include_in_schema=False)
def review_page() -> FileResponse:
    """The page itself is public; everything it shows comes from the admin-only endpoints."""
    return FileResponse(REVIEW_PAGE, media_type="text/html")
