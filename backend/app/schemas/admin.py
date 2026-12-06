"""Admin review queue models (API doc 6.1 and 6.2; SCRUM-53). JSON keys are camelCase."""

from datetime import datetime
from typing import Literal

from pydantic import BaseModel, ConfigDict
from pydantic.alias_generators import to_camel

from app.schemas.posts import Author, PostOut

TargetType = Literal["post", "student"]
Decision = Literal["ignore", "remove"]
Effect = Literal["post_removed", "student_suspended", "none"]


class _Camel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


class ReportItem(_Camel):
    """One pending report. A post report carries `post`, a student report carries `student`."""

    report_id: int
    target_type: TargetType
    reason: str
    reported_by: int
    created_at: datetime
    post: PostOut | None = None
    student: Author | None = None


class ReportQueue(_Camel):
    is_more: bool
    items: list[ReportItem]


class DecisionIn(_Camel):
    """{"decision": "remove"} or {"decision": "ignore"}; anything else is 400 Invalid decision."""

    decision: Decision


class DecisionOut(_Camel):
    report_id: int
    target_type: TargetType
    decision: Decision
    effect: Effect
