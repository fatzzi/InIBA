"""Help & FAQ and feedback (SCRUM-81). JSON keys are camelCase.

The API doc lists GET /support/faq and POST /feedback without request/response fields (Test Strategy gap 10),
so these follow wireframes 5.7 (question/answer cards) and 5.8 (1-5 stars and a text box) and
Deliverable 3 6.2.8 (a contact email) / 6.2.11 ("send feedback or rate the app").
"""

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator
from pydantic.alias_generators import to_camel

MAX_MESSAGE = 1000


class _Camel(BaseModel):
    model_config = ConfigDict(alias_generator=to_camel, populate_by_name=True)


class FaqItem(_Camel):
    question: str
    answer: str


class FaqOut(_Camel):
    contact_email: str | None
    items: list[FaqItem]


class FeedbackIn(_Camel):
    """{"rating": 4, "message": "..."}: either one, or both ("send feedback or rate the app")."""

    rating: int | None = Field(None, ge=1, le=5, description="1-5 stars")
    message: str | None = Field(None, max_length=MAX_MESSAGE)

    @field_validator("message")
    @classmethod
    def blank_is_none(cls, value: str | None) -> str | None:
        value = (value or "").strip()
        return value or None

    @model_validator(mode="after")
    def rating_or_message(self) -> "FeedbackIn":
        if self.rating is None and self.message is None:
            raise ValueError("Add a rating or a message")
        return self


class FeedbackOut(_Camel):
    feedback_id: int
    message: str
