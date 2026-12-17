"""Report request/response models (API doc 3.9 and 5.5; SCRUM-50). JSON keys are camelCase."""

from typing import Annotated

from pydantic import BaseModel, ConfigDict, StringConstraints
from pydantic.alias_generators import to_camel

REASON_MAX = 200  # reports.reason is String(200)

Reason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=REASON_MAX)]


class _Camel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


class ReportIn(_Camel):
    """{"reason": "Inappropriate image"}. Required; blank counts as missing (400)."""

    reason: Reason


class ReportOut(_Camel):
    """{"reportId": 9, "message": "Report submitted"}"""

    report_id: int
    message: str = "Report submitted"
