"""Device push token registration endpoints (SCRUM-43)."""

from typing import Literal

from fastapi import APIRouter, Depends, Response, status
from pydantic import BaseModel, Field
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.db import get_db
from app.models import DeviceToken, Student
from app.security import get_current_user

router = APIRouter(prefix="/notifications", tags=["notifications"])


class DeviceTokenIn(BaseModel):
    token: str = Field(min_length=1, max_length=500)
    platform: Literal["android", "ios"] = "android"


class DeviceTokenDeleteIn(BaseModel):
    token: str = Field(min_length=1, max_length=500)


@router.post("/device-token", status_code=status.HTTP_200_OK)
def register_device_token(
    payload: DeviceTokenIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> dict[str, str]:
    existing = db.scalar(select(DeviceToken).where(DeviceToken.token == payload.token))
    if existing is not None:
        existing.student_id = me.id
        existing.platform = payload.platform
    else:
        db.add(
            DeviceToken(
                student_id=me.id,
                token=payload.token,
                platform=payload.platform,
            )
        )
    db.commit()
    return {"status": "registered"}


@router.delete("/device-token", status_code=status.HTTP_204_NO_CONTENT)
def unregister_device_token(
    payload: DeviceTokenDeleteIn,
    me: Student = Depends(get_current_user),
    db: Session = Depends(get_db),
) -> Response:
    db.execute(
        delete(DeviceToken).where(
            DeviceToken.student_id == me.id,
            DeviceToken.token == payload.token,
        )
    )
    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)