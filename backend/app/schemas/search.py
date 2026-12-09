"""GET /students/search models (API doc 3.1; SCRUM-27). JSON keys are camelCase."""

from pydantic import BaseModel, ConfigDict
from pydantic.alias_generators import to_camel


class _Camel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


class StudentResult(_Camel):
    student_id: int
    name: str | None
    batch: str | None
    department: str | None
    profile_photo: str | None


class StudentSearchPage(_Camel):
    is_more: bool
    items: list[StudentResult]
