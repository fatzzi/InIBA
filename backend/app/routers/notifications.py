"""Push token registration (API doc 7.1; SCRUM-82).

The app sends its Firebase token after login and whenever Firebase changes it. A phone has one token, so if
someone else logs in on the same phone the token simply moves to them. Logging out (POST /auth/logout) deletes
all of the student's tokens, so a logged-out phone gets no pushes.
"""

from fastapi import APIRouter, Depends, Response, status
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import DeviceToken, Student
from app.schemas.notifications import DeviceTokenIn, DeviceTokenOut
from app.security import get_current_user

router = APIRouter(prefix="/notifications", tags=["notifications"])


@router.post("/device-token", response_model=DeviceTokenOut)
def register_device_token(
    body: DeviceTokenIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> DeviceTokenOut:
    """Store this phone's push token for the logged-in student. Sending the same token again has no effect."""
    device = db.scalar(select(DeviceToken).where(DeviceToken.token == body.token))
    if device is None:
        db.add(DeviceToken(student_id=me.id, token=body.token, platform=body.platform))
    else:
        device.student_id, device.platform = me.id, body.platform
    db.commit()
    return DeviceTokenOut(message="Device registered")


@router.delete("/device-token", status_code=status.HTTP_204_NO_CONTENT)
def unregister_device_token(
    body: DeviceTokenIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> Response:
    """Stop pushes to this phone (e.g. the student turned notifications off)."""
    db.execute(delete(DeviceToken).where(DeviceToken.student_id == me.id, DeviceToken.token == body.token))
    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)
