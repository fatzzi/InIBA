"""SCRUM-81: GET /support/faq and POST /feedback (Test Strategy SUP-01, SUP-02; wireframes 5.7, 5.8)."""

import pytest
from sqlalchemy import select

from app.config import get_settings
from app.main import app
from app.models import Feedback, Student
from app.security import get_current_user


@pytest.fixture()
def me(db_session):
    s = Student(email="zunaira.f@khi.iba.edu.pk", password_hash="x", name="Zunaira F.", is_verified=True)
    db_session.add(s)
    db_session.commit()
    return s


@pytest.fixture()
def logged_in(client, me):
    app.dependency_overrides[get_current_user] = lambda: me
    return client


# ---------- GET /support/faq (SUP-01) ----------

def test_faq_loads_without_login(client):
    res = client.get("/support/faq")
    assert res.status_code == 200
    body = res.json()
    assert [i["question"] for i in body["items"]] == [
        "What is IBA Moment?",
        "Why only @khi.iba.edu.pk?",
        "How do I report a post?",
    ]
    assert all(i["answer"] for i in body["items"])
    assert body["contactEmail"] is None  # SUPPORT_EMAIL not set


def test_faq_shows_the_contact_email_when_set(client, monkeypatch):
    monkeypatch.setenv("SUPPORT_EMAIL", "team@example.com")
    get_settings.cache_clear()
    try:
        assert client.get("/support/faq").json()["contactEmail"] == "team@example.com"
    finally:
        get_settings.cache_clear()


# ---------- POST /feedback (SUP-02) ----------

def test_feedback_with_rating_and_message_is_stored_with_the_student_id(logged_in, me, db_session):
    res = logged_in.post("/feedback", json={"rating": 4, "message": "  Love the IBA Moment!  "})

    assert res.status_code == 201
    body = res.json()
    assert body["message"] == "Thanks for your feedback!"
    row = db_session.get(Feedback, body["feedbackId"])
    assert (row.student_id, row.rating, row.message) == (me.id, 4, "Love the IBA Moment!")
    assert row.created_at is not None


@pytest.mark.parametrize("payload", [{"rating": 5}, {"message": "Dark mode please"}])
def test_a_rating_or_a_message_alone_is_enough(logged_in, payload):
    assert logged_in.post("/feedback", json=payload).status_code == 201


@pytest.mark.parametrize(
    "payload",
    [{}, {"message": "   "}, {"rating": 0}, {"rating": 6}, {"rating": "five"}, {"message": "x" * 1001}],
)
def test_invalid_feedback_is_400_with_the_standard_error_body(logged_in, db_session, payload):
    res = logged_in.post("/feedback", json=payload)
    assert res.status_code == 400
    assert set(res.json()) >= {"code", "message"}
    assert db_session.scalars(select(Feedback)).all() == []


def test_empty_feedback_says_what_is_missing(logged_in):
    assert "rating or a message" in logged_in.post("/feedback", json={}).json()["message"]


def test_feedback_needs_a_token(client, db_session):
    res = client.post("/feedback", json={"rating": 3})
    assert res.status_code == 401
    assert set(res.json()) >= {"code", "message"}
    assert db_session.scalars(select(Feedback)).all() == []
