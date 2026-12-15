"""SCRUM-88: "Frequently found" on the profile, the top 3 zones of the last 30 days of posts."""

from datetime import datetime, time, timedelta, timezone

import pytest

from app.main import app
from app.models import LocationTag, Post, Student
from app.security import get_current_user
from app.services.profile import CAMPUS_TZ, frequently_found


def _at(days_ago: int, hour: int = 12) -> datetime:
    day = datetime.now(CAMPUS_TZ).date() - timedelta(days=days_ago)
    return datetime.combine(day, time(hour), tzinfo=CAMPUS_TZ).astimezone(timezone.utc)


@pytest.fixture()
def world(db_session):
    sara = Student(email="sara.a@khi.iba.edu.pk", password_hash="x", name="Sara A.", is_verified=True)
    hamza = Student(email="hamza.k@khi.iba.edu.pk", password_hash="x", name="Hamza K.", is_verified=True)
    zones = {n: LocationTag(zone_name=n) for n in ["Library", "CED", "Cafeteria", "AMAN Tower", "Courtyard"]}
    db_session.add_all([sara, hamza, *zones.values()])
    db_session.commit()
    return sara, hamza, zones


def _post(db, author, zone, days_ago=0, hour=12, **kw):
    db.add(Post(author_id=author.id, content="x", location_tag_id=zone.id if zone else None,
                created_at=_at(days_ago, hour), **kw))
    db.commit()


def test_top_three_zones_most_posted_first(db_session, world):
    sara, _, z = world
    for _ in range(3):
        _post(db_session, sara, z["Library"])
    for _ in range(2):
        _post(db_session, sara, z["CED"])
    _post(db_session, sara, z["AMAN Tower"], days_ago=2)
    _post(db_session, sara, z["Cafeteria"], days_ago=5)
    _post(db_session, sara, None)  # untagged posts don't count
    assert frequently_found(db_session, sara.id) == ["Library", "CED", "AMAN Tower"]


def test_ignores_old_removed_and_other_students_posts(db_session, world):
    sara, hamza, z = world
    _post(db_session, sara, z["Library"], days_ago=31)
    _post(db_session, sara, z["CED"], is_removed=True)
    _post(db_session, hamza, z["Cafeteria"])
    _post(db_session, sara, z["Courtyard"], days_ago=29)
    assert frequently_found(db_session, sara.id) == ["Courtyard"]


def test_tie_goes_to_most_recent_zone(db_session, world):
    sara, _, z = world
    _post(db_session, sara, z["CED"], days_ago=3)
    _post(db_session, sara, z["Library"], days_ago=1)
    assert frequently_found(db_session, sara.id) == ["Library", "CED"]


def test_profile_returns_frequently_found(client, db_session, world):
    sara, hamza, z = world
    _post(db_session, sara, z["Library"])
    app.dependency_overrides[get_current_user] = lambda: hamza
    assert client.get(f"/profile/{sara.id}").json()["frequentlyFound"] == ["Library"]
    assert client.get(f"/profile/{hamza.id}").json()["frequentlyFound"] == []
