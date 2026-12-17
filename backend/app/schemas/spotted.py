"""Spotted at request/response models (API doc 4.7, 4.8 and SpottedEntry; SCRUM-38). JSON keys are camelCase."""

from datetime import datetime

from pydantic import BaseModel, ConfigDict
from pydantic.alias_generators import to_camel

from app.schemas.posts import Author


class _Camel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


class SpottedIn(_Camel):
    """PUT /spotted-at body. tagId is required; null clears the status."""

    tag_id: int | None


class SpottedStatus(_Camel):
    """PUT /spotted-at response. Every field is null when the status was cleared."""

    tag_id: int | None
    zone_name: str | None
    since: datetime | None
    expires_at: datetime | None


class SpottedEntry(_Camel):
    """One ticker row (API doc data model SpottedEntry)."""

    student: Author
    tag_id: int
    zone_name: str
    since: datetime
    expires_at: datetime


class SpottedPage(_Camel):
    is_more: bool
    items: list[SpottedEntry]
