"""GET /locations (API doc 4.6; SCRUM-29): the preset campus zones used for tagging posts, feed filters and Spotted at.
GET /locations/activity (SCRUM-86): today's post count per zone, for the campus heat map."""

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import LocationTag, Student
from app.schemas.posts import CampusActivity, LocationTagOut, Zones
from app.services import locations as svc
from app.security import get_current_user

router = APIRouter(prefix="/locations", tags=["feed"])


@router.get("", response_model=Zones, response_model_by_alias=True)
def list_locations(_: Student = Depends(get_current_user), db: Session = Depends(get_db)) -> Zones:
    """Every preset zone, in id order. Zones are created by `python -m scripts.seed`, which runs on every start."""
    tags = db.scalars(select(LocationTag).order_by(LocationTag.id)).all()
    return Zones(items=[LocationTagOut(tag_id=t.id, zone_name=t.zone_name) for t in tags])


@router.get("/activity", response_model=CampusActivity, response_model_by_alias=True)
def campus_activity(_: Student = Depends(get_current_user), db: Session = Depends(get_db)) -> CampusActivity:
    """Campus heat map: every zone with today's post count (campus day, Karachi time), in id order.
    Zones with no posts today are included with postCount 0 ("quiet"). Counts only posts the feed shows."""
    return svc.activity(db)
