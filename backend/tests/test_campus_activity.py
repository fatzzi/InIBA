"""SCRUM-86: GET /locations/activity, today's post count per campus zone (the campus heat map)."""

from datetime import datetime, timedelta, timezone

import pytest

from app.main import app
from app.models import LocationTag, Post, Student
from app.security import get_current_user
from app.services import locations as svc
from app.services.profile import CAMPUS_TZ

# 2026-12-15 12:00 in Karachi (UTC+5) = 07:00 UTC.
NOON = datetime(2026, 12, 15, 12, 0, tzinfo=CAMPUS_TZ).astimezone(timezone.utc)


@pytest.fixture()
def zones(db_session):
    tags = [LocationTag(zone_name=n) for n in ["Library", "CED", "Hostel"]]
    db_session.add_all(tags)
    db_session.commit()
    return tags


@pytest.fixture()
def people(db_session):
    def make(name, **kw):
        s = Student(email=f"{name.lower()}@khi.iba.edu.pk", password_hash="x", name=name,
                    is_verified=kw.pop("is_verified", True), **kw)
        db_session.add(s)
        return s

    sara, hamza = make("Sara"), make("Hamza")
    db_session.commit()
    return sara, hamza


def post(db, author, zone, at, **kw):
    """Posts are stored in UTC, like the app does (POST /posts)."""
    at = at.astimezone(timezone.utc)
    p = Post(author_id=author.id, content="hi", location_tag_id=zone.id if zone else None, created_at=at, **kw)
    db.add(p)
    db.commit()
    return p


def counts(result):
    return {i.zone_name: i.post_count for i in result.items}


def test_counts_todays_posts_per_zone_and_keeps_quiet_zones(db_session, zones, people):
    library, ced, hostel = zones
    sara, hamza = people
    post(db_session, sara, library, NOON - timedelta(hours=2))
    post(db_session, hamza, library, NOON - timedelta(hours=1))
    post(db_session, sara, ced, NOON)
    post(db_session, hamza, None, NOON)  # no zone tag: not on the map

    result = svc.activity(db_session, now=NOON)

    assert result.date == "2026-12-15"
    assert counts(result) == {"Library": 2, "CED": 1, "Hostel": 0}  # Hostel is quiet, not hidden
    assert [i.tag_id for i in result.items] == [library.id, ced.id, hostel.id]
    assert result.total == 3


def test_today_is_the_campus_karachi_day(db_session, zones, people):
    library = zones[0]
    sara = people[0]
    midnight_pkt = datetime(2026, 12, 15, 0, 0, tzinfo=CAMPUS_TZ)
    post(db_session, sara, library, midnight_pkt - timedelta(minutes=30))  # 11:30 pm yesterday (PKT)
    post(db_session, sara, library, midnight_pkt + timedelta(minutes=5))  # 12:05 am today (PKT) = 19:05 UTC "yesterday"
    post(db_session, sara, library, midnight_pkt + timedelta(days=1, minutes=1))  # tomorrow

    assert counts(svc.activity(db_session, now=NOON))["Library"] == 1
    # Late evening in Karachi is already the next UTC day; it is still the same campus day.
    late = datetime(2026, 12, 15, 23, 30, tzinfo=CAMPUS_TZ)
    assert svc.activity(db_session, now=late).date == "2026-12-15"


def test_only_posts_the_feed_shows_are_counted(db_session, zones, people):
    library = zones[0]
    sara, _ = people
    hidden = [
        Student(email="sus@khi.iba.edu.pk", password_hash="x", name="Sus", is_verified=True, is_suspended=True),
        Student(email="new@khi.iba.edu.pk", password_hash="x", name="New", is_verified=False),
    ]
    db_session.add_all(hidden)
    db_session.commit()
    post(db_session, sara, library, NOON)
    post(db_session, sara, library, NOON, is_removed=True)  # removed by moderation
    for s in hidden:
        post(db_session, s, library, NOON)

    assert counts(svc.activity(db_session, now=NOON))["Library"] == 1


def test_no_zones_and_no_posts(db_session):
    result = svc.activity(db_session, now=NOON)
    assert (result.items, result.total) == ([], 0)


def test_endpoint_returns_camel_case_for_today(client, db_session, zones, people):
    sara = people[0]
    post(db_session, sara, zones[1], datetime.now(timezone.utc))
    app.dependency_overrides[get_current_user] = lambda: sara

    res = client.get("/locations/activity")

    assert res.status_code == 200
    body = res.json()
    assert body["date"] == datetime.now(timezone.utc).astimezone(CAMPUS_TZ).date().isoformat()
    assert body["total"] == 1
    assert body["items"] == [
        {"tagId": zones[0].id, "zoneName": "Library", "postCount": 0},
        {"tagId": zones[1].id, "zoneName": "CED", "postCount": 1},
        {"tagId": zones[2].id, "zoneName": "Hostel", "postCount": 0},
    ]


def test_endpoint_needs_a_token(client):
    res = client.get("/locations/activity")
    assert res.status_code == 401
    assert set(res.json()) >= {"code", "message"}
