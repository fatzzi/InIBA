"""SCRUM-85: campus calendar. GET /events (upcoming, soonest first, society filter), POST /events (admin only),
DELETE /events/{id} (admin only)."""

from datetime import datetime, timedelta, timezone

import pytest
from sqlalchemy import select

from app.main import app
from app.models import Event, LocationTag, Society, Student
from app.security import get_current_user

NOW = datetime.now(timezone.utc)


def iso(dt: datetime) -> str:
    return dt.isoformat()


@pytest.fixture()
def campus(db_session):
    db_session.add_all([LocationTag(zone_name="Library"), LocationTag(zone_name="CED")])
    db_session.add_all([Society(name="IEEE"), Society(name="Drama Society")])
    student = Student(email="sara.a@khi.iba.edu.pk", password_hash="x", name="Sara A.", is_verified=True)
    admin = Student(email="admin@khi.iba.edu.pk", password_hash="x", name="Admin", role="admin", is_verified=True)
    db_session.add_all([student, admin])
    db_session.commit()
    zones = {z.zone_name: z for z in db_session.scalars(select(LocationTag))}
    societies = {s.name: s for s in db_session.scalars(select(Society))}
    return {"student": student, "admin": admin, "zones": zones, "societies": societies}


def login(user):
    app.dependency_overrides[get_current_user] = lambda: user


def add(db, title, starts, ends=None, society=None, zone=None):
    e = Event(title=title, starts_at=starts, ends_at=ends,
              society_id=society.id if society else None, location_tag_id=zone.id if zone else None)
    db.add(e)
    db.commit()
    return e


# ---------- GET /events ----------

def test_needs_login(client):
    assert client.get("/events").status_code == 401


def test_empty_calendar(client, campus):
    login(campus["student"])
    res = client.get("/events")
    assert res.status_code == 200
    assert res.json() == {"isMore": False, "items": []}


def test_upcoming_soonest_first_and_past_hidden(client, db_session, campus):
    add(db_session, "Later", NOW + timedelta(days=3))
    add(db_session, "Soon", NOW + timedelta(hours=2))
    add(db_session, "Yesterday", NOW - timedelta(days=1))
    add(db_session, "Started, no end", NOW - timedelta(minutes=5))
    add(db_session, "Happening now", NOW - timedelta(hours=1), ends=NOW + timedelta(hours=1))
    add(db_session, "Ended", NOW - timedelta(hours=3), ends=NOW - timedelta(hours=1))
    login(campus["student"])
    titles = [e["title"] for e in client.get("/events").json()["items"]]
    assert titles == ["Happening now", "Soon", "Later"]


def test_event_fields(client, db_session, campus):
    starts = (NOW + timedelta(days=1)).replace(microsecond=0)
    e = add(db_session, "Robotics talk", starts, ends=starts + timedelta(hours=2),
            society=campus["societies"]["IEEE"], zone=campus["zones"]["CED"])
    e.description = "Bring your laptop"
    db_session.commit()
    login(campus["student"])
    item = client.get("/events").json()["items"][0]
    assert item["eventId"] == e.id
    assert item["title"] == "Robotics talk"
    assert item["description"] == "Bring your laptop"
    assert datetime.fromisoformat(item["startsAt"]) == starts
    assert datetime.fromisoformat(item["endsAt"]) == starts + timedelta(hours=2)
    assert item["zone"] == {"tagId": campus["zones"]["CED"].id, "zoneName": "CED"}
    assert item["society"] == "IEEE"


def test_filter_by_society(client, db_session, campus):
    add(db_session, "IEEE meetup", NOW + timedelta(days=1), society=campus["societies"]["IEEE"])
    add(db_session, "Play", NOW + timedelta(days=2), society=campus["societies"]["Drama Society"])
    add(db_session, "Open day", NOW + timedelta(days=3))
    login(campus["student"])
    res = client.get("/events", params={"society": "  drama society "})
    assert [e["title"] for e in res.json()["items"]] == ["Play"]
    assert len(client.get("/events").json()["items"]) == 3


def test_unknown_society_is_400(client, campus):
    login(campus["student"])
    res = client.get("/events", params={"society": "Chess Club"})
    assert res.status_code == 400
    assert res.json() == {"code": 400, "message": "Unknown society"}


def test_pagination(client, db_session, campus):
    for i in range(5):
        add(db_session, f"E{i}", NOW + timedelta(days=i + 1))
    login(campus["student"])
    first = client.get("/events", params={"limit": 2}).json()
    assert first["isMore"] is True and [e["title"] for e in first["items"]] == ["E0", "E1"]
    last = client.get("/events", params={"offset": 4, "limit": 2}).json()
    assert last["isMore"] is False and [e["title"] for e in last["items"]] == ["E4"]


# ---------- POST /events ----------

def test_admin_adds_event(client, db_session, campus):
    login(campus["admin"])
    starts = (NOW + timedelta(days=2)).replace(microsecond=0)
    res = client.post("/events", json={
        "title": "  Career fair ", "description": "Main hall", "startsAt": iso(starts),
        "endsAt": iso(starts + timedelta(hours=4)), "zoneId": campus["zones"]["Library"].id, "society": "ieee",
    })
    assert res.status_code == 201
    body = res.json()
    assert body["title"] == "Career fair"
    assert body["society"] == "IEEE"
    assert body["zone"]["zoneName"] == "Library"
    row = db_session.get(Event, body["eventId"])
    assert row.created_by == campus["admin"].id
    login(campus["student"])
    assert [e["title"] for e in client.get("/events").json()["items"]] == ["Career fair"]


def test_time_without_offset_is_campus_time(client, campus):
    login(campus["admin"])
    local = (NOW + timedelta(days=5)).astimezone(timezone(timedelta(hours=5))).replace(tzinfo=None, microsecond=0)
    res = client.post("/events", json={"title": "Concert", "startsAt": local.isoformat()})
    assert res.status_code == 201
    got = datetime.fromisoformat(res.json()["startsAt"])
    assert got == local.replace(tzinfo=timezone(timedelta(hours=5)))  # Asia/Karachi is UTC+5


def test_minimal_event(client, campus):
    login(campus["admin"])
    res = client.post("/events", json={"title": "Open mic", "startsAt": iso(NOW + timedelta(hours=1))})
    assert res.status_code == 201
    assert res.json()["description"] is None and res.json()["zone"] is None and res.json()["society"] is None


def test_student_cannot_add(client, campus):
    login(campus["student"])
    res = client.post("/events", json={"title": "Party", "startsAt": iso(NOW + timedelta(days=1))})
    assert res.status_code == 403


@pytest.mark.parametrize("change, message", [
    ({"title": "   "}, "Invalid input"),
    ({"title": "x" * 101}, "Invalid input"),
    ({"startsAt": "not a date"}, "Invalid input"),
    ({"description": "x" * 1001}, "Invalid input"),
    ({"startsAt": "PAST"}, "Event is already over"),
    ({"endsAt": "BEFORE"}, "End time must be after the start time"),
    ({"zoneId": 999}, "Unknown zone"),
    ({"society": "Chess Club"}, "Unknown society"),
])
def test_invalid_event_is_400(client, campus, change, message):
    login(campus["admin"])
    starts = NOW + timedelta(days=1)
    body = {"title": "Talk", "startsAt": iso(starts), **change}
    if body["startsAt"] == "PAST":
        body["startsAt"] = iso(NOW - timedelta(hours=1))
    if body.get("endsAt") == "BEFORE":
        body["endsAt"] = iso(starts - timedelta(hours=1))
    res = client.post("/events", json=body)
    assert res.status_code == 400
    assert res.json()["message"].startswith(message)


def test_missing_title_is_400(client, campus):
    login(campus["admin"])
    assert client.post("/events", json={"startsAt": iso(NOW + timedelta(days=1))}).status_code == 400


# ---------- DELETE /events/{id} ----------

def test_admin_deletes_event(client, db_session, campus):
    e = add(db_session, "Typo", NOW + timedelta(days=1))
    login(campus["admin"])
    assert client.delete(f"/events/{e.id}").status_code == 204
    assert client.delete(f"/events/{e.id}").status_code == 404
    login(campus["student"])
    assert client.get("/events").json()["items"] == []


def test_student_cannot_delete(client, db_session, campus):
    e = add(db_session, "Keep", NOW + timedelta(days=1))
    login(campus["student"])
    assert client.delete(f"/events/{e.id}").status_code == 403
