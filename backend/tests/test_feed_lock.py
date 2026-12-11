"""SCRUM-48: GET /feed is locked (403) until the caller has published a post today (API doc 4.1)."""

from datetime import datetime, timedelta, timezone

import pytest

from app.main import app
from app.models import Post, Student
from app.security import get_current_user
from app.services.profile import CAMPUS_TZ

LOCKED = {"code": 403, "message": "Post something today to unlock the feed"}


@pytest.fixture()
def sara(db_session):
    s = Student(email="sara.a@khi.iba.edu.pk", password_hash="x", name="Sara A.", is_verified=True)
    db_session.add(s)
    db_session.commit()
    app.dependency_overrides[get_current_user] = lambda: s
    return s


def _post(db, author, created_at=None, **kw):
    p = Post(author_id=author.id, created_at=created_at or datetime.now(timezone.utc), **kw)
    db.add(p)
    db.commit()
    return p


def _start_of_campus_day():
    now = datetime.now(CAMPUS_TZ)
    return now.replace(hour=0, minute=0, second=0, microsecond=0).astimezone(timezone.utc)


def test_feed_is_locked_before_posting_today(client, sara):
    res = client.get("/feed")
    assert res.status_code == 403
    assert res.json() == LOCKED


def test_yesterdays_post_does_not_unlock(client, sara, db_session):
    _post(db_session, sara, _start_of_campus_day() - timedelta(minutes=1))
    assert client.get("/feed").status_code == 403


def test_a_text_post_today_unlocks(client, sara, db_session):
    _post(db_session, sara, content="Anyone up for chai?")
    res = client.get("/feed")
    assert res.status_code == 200
    assert [i["content"] for i in res.json()["items"]] == ["Anyone up for chai?"]


def test_a_post_removed_by_moderation_still_unlocks(client, sara, db_session):
    _post(db_session, sara, content="oops", is_removed=True)
    assert client.get("/feed").status_code == 200


def test_someone_elses_post_does_not_unlock(client, sara, db_session):
    other = Student(email="hamza.k@khi.iba.edu.pk", password_hash="x", name="Hamza K.", is_verified=True)
    db_session.add(other)
    db_session.commit()
    _post(db_session, other, content="mine")
    assert client.get("/feed").status_code == 403


def test_lock_matches_moments_current(client, sara, db_session):
    assert client.get("/moments/current").json()["feedLocked"] is True
    assert client.get("/feed").status_code == 403
    _post(db_session, sara, content="hi")
    assert client.get("/moments/current").json()["feedLocked"] is False
    assert client.get("/feed").status_code == 200


def test_locked_feed_is_403_before_filters_are_checked(client, sara):
    assert client.get("/feed?zone=999").status_code == 403
