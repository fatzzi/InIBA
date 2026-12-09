"""POST/DELETE /notifications/device-token (API doc 7.1; SCRUM-82)."""

from typing import Literal

from pydantic import BaseModel, Field, field_validator


class DeviceTokenIn(BaseModel):
    token: str = Field(min_length=1, max_length=500)
    platform: Literal["android", "ios"]

    @field_validator("token")
    @classmethod
    def no_blank_token(cls, value: str) -> str:
        value = value.strip()
        if not value or any(c.isspace() for c in value):
            raise ValueError("Invalid token")
        return value


class DeviceTokenOut(BaseModel):
    message: str
