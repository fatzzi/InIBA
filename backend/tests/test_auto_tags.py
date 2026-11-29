"""SCRUM-35: posting streak and auto-generated tags on the profile (PROF-01, PROF-05)."""

from datetime import date, datetime, time, timedelta, timezone

import pytest

from app.main import app
from app.models import LocationTag, Post, Student
from app.security import get_current_user
from app.services.auto_tags import CAMPUS_TZ, MAX_TAGS, RULES, PostFact, compute_auto_tags, tags_for, window_start

MONDAY = date(2026, 11, 23)


def at(day: int, hour: int, minute: int = 0) -> datetime:
    """Campus local time, `day` days after Monday 23 Nov 2026."""
    return datetime.combine(MONDAY + timedelta(days=day), time(hour, minute), tzinfo=CAMPUS_TZ)


def facts(*stamps: datetime, **kw) -> list[PostFact]:
    return [PostFact(at=s, **kw) for s in stamps]


# ---------- rule engine ----------


def test_no_posts_no_tags():
    assert tags_for([], streak=0) == []


def test_on_fire_needs_a_week_long_streak():
    assert "on fire" in tags_for([], streak=7)
    assert "on fire" not in tags_for([], streak=6)


def test_night_owl_needs_most_posts_after_9pm():
    late = facts(at(0, 22), at(1, 23, 30), at(2, 12))
    assert "night owl" in tags_for(late, 0)
    assert "night owl" not in tags_for(facts(at(0, 22), at(1, 12), at(2, 12)), 0)


def test_night_owl_is_not_given_for_too_few_posts():
    assert "night owl" not in tags_for(facts(at(0, 22), at(1, 23)), 0)


def test_need_coffee_for_two_posts_after_midnight():
    assert tags_for(facts(at(0, 1), at(3, 4, 59)), 0) == ["need coffee"]
    assert "need coffee" not in tags_for(facts(at(0, 1), at(3, 6)), 0)


def test_early_bird():
    assert "early bird" in tags_for(facts(at(0, 7), at(1, 8, 30), at(2, 15)), 0)
    assert "early bird" not in tags_for(facts(at(0, 9), at(1, 9), at(2, 9)), 0)


def test_bookworm_counts_library_posts_ignoring_case():
    assert "bookworm" in tags_for(facts(at(0, 12), at(1, 12), at(2, 12), zone=" library "), 0)
    assert "bookworm" not in tags_for(facts(at(0, 12), at(1, 12), zone="Library"), 0)


def test_explorer_needs_four_zones():
    zones = ["Library", "CED", "Hostel", "Cafeteria"]
    posts = [PostFact(at=at(i, 12), zone=z) for i, z in enumerate(zones)]
    assert "explorer" in tags_for(posts, 0)
    assert "explorer" not in tags_for(posts[:3], 0)


def test_weekend_warrior():
    assert "weekend warrior" in tags_for(facts(at(5, 12), at(6, 12), at(0, 12)), 0)  # Sat, Sun, Mon
    assert "weekend warrior" not in tags_for(facts(at(5, 12), at(0, 12), at(1, 12)), 0)


def test_storyteller_needs_long_text_only_posts():
    assert "storyteller" in tags_for(facts(at(0, 12), at(1, 12), at(2, 12), text_len=100), 0)
    assert "storyteller" not in tags_for(facts(at(0, 12), at(1, 12), at(2, 12), text_len=99), 0)
    assert "storyteller" not in tags_for(facts(at(0, 12), at(1, 12), at(2, 12), text_len=300, has_photo=True), 0)


def test_moment_chaser():
    assert "moment chaser" in tags_for(facts(at(0, 12), at(1, 12), at(2, 12), is_moment=True), 0)


def test_regular_counts_distinct_days():
    assert "regular" in tags_for(facts(*(at(i, 12) for i in range(10))), 0)
    assert "regular" not in tags_for(facts(*(at(0, h) for h in range(10, 22))), 0)  # many posts, one day


def test_capped_in_priority_order():
    posts = facts(at(0, 1), at(1, 2), at(5, 22), at(6, 22), at(6, 23), is_moment=True)
    order = [tag for tag, _ in RULES]
    tags = tags_for(posts, streak=7)
    assert len(tags) == MAX_TAGS and tags == sorted(tags, key=order.index)
    assert tags == ["on fire", "night owl", "need coffee"]


def test_every_tag_fits_the_profile_tag_length():
    assert all(1 <= len(tag) <= 20 for tag, _ in RULES)


# ---------- database ----------


@pytest.fixture()
def sara(db_session):
    s = Student(email="sara.a@khi.iba.edu.pk", password_hash="x", name="Sara A.", is_verified=True, tags=["chai"])
    db_session.add(s)
    db_session.commit()
    return s


def _post(db, author, when: datetime, **kw) -> Post:
    p = Post(author_id=author.id, created_at=when.astimezone(timezone.utc), **kw)
    db.add(p)
    db.commit()
    return p


NOW = at(13, 12).astimezone(timezone.utc)  # day 14 of a window starting on Monday


def test_window_starts_at_campus_midnight_13_days_back():
    assert window_start(at(13, 12).date()) == at(0, 0).astimezone(timezone.utc)


def test_only_the_last_14_days_count(db_session, sara):
    for day in (-1, -2):  # before the window
        _post(db_session, sara, at(day, 23))
    _post(db_session, sara, at(0, 22))
    _post(db_session, sara, at(1, 22))
    assert compute_auto_tags(db_session, sara.id, 0, now=NOW) == []
    _post(db_session, sara, at(2, 22))
    assert compute_auto_tags(db_session, sara.id, 0, now=NOW) == ["night owl"]


def test_campus_time_not_utc_decides_the_hour(db_session, sara):
    # 00:30 and 01:30 in Karachi are 19:30 and 20:30 the previous day in UTC
    _post(db_session, sara, at(3, 0, 30))
    _post(db_session, sara, at(4, 1, 30))
    assert compute_auto_tags(db_session, sara.id, 0, now=NOW) == ["need coffee"]


def test_removed_posts_do_not_count(db_session, sara):
    _post(db_session, sara, at(3, 1))
    _post(db_session, sara, at(4, 1), is_removed=True)
    assert compute_auto_tags(db_session, sara.id, 0, now=NOW) == []


def test_zone_comes_from_the_location_tag(db_session, sara):
    library = LocationTag(zone_name="Library")
    db_session.add(library)
    db_session.commit()
    for day in range(3):
        _post(db_session, sara, at(day, 12), location_tag_id=library.id)
    assert compute_auto_tags(db_session, sara.id, 0, now=NOW) == ["bookworm"]


# ---------- API ----------


@pytest.fixture()
def api(client, sara):
    app.dependency_overrides[get_current_user] = lambda: sara
    return client


def test_profile_shows_streak_and_auto_tags_next_to_own_tags(api, db_session, sara):
    now = datetime.now(CAMPUS_TZ)
    _post(db_session, sara, now)  # today, at whatever time it is now
    for days_ago in range(1, 7):  # six more days in a row, all after 9pm: a week-long streak
        day = now.date() - timedelta(days=days_ago)
        _post(db_session, sara, datetime.combine(day, time(21, 30), tzinfo=CAMPUS_TZ))
    body = api.get(f"/profile/{sara.id}").json()
    assert body["streak"] == 7
    assert body["tags"] == ["chai"]
    assert body["autoTags"][:2] == ["on fire", "night owl"]


def test_new_student_has_empty_auto_tags(api, sara):
    body = api.get(f"/profile/{sara.id}").json()
    assert body["streak"] == 0 and body["autoTags"] == []


def test_auto_tags_cannot_be_set_by_patch(api, sara):
    res = api.patch(f"/profile/{sara.id}", json={"autoTags": ["on fire"]})
    assert res.status_code == 400
    assert api.get(f"/profile/{sara.id}").json()["autoTags"] == []


def test_patch_response_includes_auto_tags(api, sara):
    body = api.patch(f"/profile/{sara.id}", json={"bio": "hi"}).json()
    assert body["autoTags"] == []


def test_students_still_write_their_own_tags_next_to_auto_tags(api, db_session, sara):
    now = datetime.now(CAMPUS_TZ)
    for days_ago in range(7):
        _post(db_session, sara, now - timedelta(days=days_ago))
    body = api.patch(f"/profile/{sara.id}", json={"tags": ["chai lover", "library regular"]}).json()
    assert body["tags"] == ["chai lover", "library regular"] and "on fire" in body["autoTags"]
    body = api.get(f"/profile/{sara.id}").json()
    assert body["tags"] == ["chai lover", "library regular"] and "on fire" in body["autoTags"]
