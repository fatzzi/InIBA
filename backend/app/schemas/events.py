"""Campus calendar (SCRUM-85). JSON keys are camelCase; times are ISO 8601.

A time sent without a UTC offset is read as campus time (Asia/Karachi); responses are always in UTC.
"""

from datetime import datetime

from pydantic import BaseModel, ConfigDict, Field, field_validator
from pydantic.alias_generators import to_camel

from app.schemas.posts import LocationTagOut

MAX_TITLE = 100
MAX_DESCRIPTION = 1000


class _Camel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


class EventIn(_Camel):
    """{"title", "description"?, "startsAt", "endsAt"?, "zoneId"?, "society"?}"""

    title: str = Field(min_length=1, max_length=MAX_TITLE)
    description: str | None = Field(None, max_length=MAX_DESCRIPTION)
    starts_at: datetime
    ends_at: datetime | None = None
    zone_id: int | None = Field(None, description="A preset campus zone (GET /locations)")
    society: str | None = Field(None, max_length=80, description="One of the preset society names")

    @field_validator("title")
    @classmethod
    def title_not_blank(cls, value: str) -> str:
        value = value.strip()
        if not value:
            raise ValueError("Title can't be blank")
        return value

    @field_validator("description", "society")
    @classmethod
    def blank_is_none(cls, value: str | None) -> str | None:
        value = (value or "").strip()
        return value or None


class EventOut(_Camel):
    event_id: int
    title: str
    description: str | None
    starts_at: datetime
    ends_at: datetime | None
    zone: LocationTagOut | None
    society: str | None


class EventPage(_Camel):
    is_more: bool
    items: list[EventOut]
