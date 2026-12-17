"""SCRUM-38: "Spotted at" ticker (API doc 4.7 GET /spotted-at, 4.8 PUT /spotted-at)."""

from datetime import timedelta

import pytest

from app.main import app
from app.models import LocationTag, SpottedAt, Student
from app.security import get_current_user
from app.services import spotted as svc

BASE = "http://testserver"


@pytest.fixture()
def zones(db_session):
    tags = [LocationTag(zone_name=z) for z in ("Library", "CED", "AMAN Tower")]
    db_session.add_all(tags)
    db_session.commit()
    return {t.zone_name: t for t in tags}


@pytest.fixture()
def people(db_session):
    sara = Student(email="sara@khi.iba.edu.pk", password_hash="x", name="Sara A.", is_verified=True,
                   profile_photo="/media/profile/sara.jpg")
    hamza = Student(email="hamza@khi.iba.edu.pk", password_hash="x", name="Hamza K.", is_verified=True)
    ali = Student(email="ali@khi.iba.edu.pk", password_hash="x", name="Ali", is_verified=True)
    db_session.add_all([sara, hamza, ali])
    db_session.commit()
    return sara, hamza, ali


@pytest.fixture()
def login(client):
    def _login(student: Student):
        app.dependency_overrides[get_current_user] = lambda: student
        return client

    return _login


def spot(c, tag_id):
    return c.put("/spotted-at", json={"tagId": tag_id})


# ---------- PUT /spotted-at (4.8) ----------

def test_set_status_returns_zone_since_and_expiry(people, zones, login):
    sara, _, _ = people

    res = spot(login(sara), zones["Library"].id)

    assert res.status_code == 200
    body = res.json()
    assert body["tagId"] == zones["Library"].id
    assert body["zoneName"] == "Library"
    assert body["since"] and body["expiresAt"]
    from datetime import datetime
    since = datetime.fromisoformat(body["since"].replace("Z", "+00:00"))
    expires = datetime.fromisoformat(body["expiresAt"].replace("Z", "+00:00"))
    assert expires - since == timedelta(hours=2)


def test_clear_with_null_returns_all_nulls_and_leaves_the_ticker(people, zones, login):
    sara, hamza, _ = people
    c = login(sara)
    spot(c, zones["Library"].id)

    res = spot(c, None)

    assert res.status_code == 200
    assert res.json() == {"tagId": None, "zoneName": None, "since": None, "expiresAt": None}
    assert login(hamza).get("/spotted-at").json()["items"] == []


def test_setting_again_moves_the_student_and_keeps_one_entry(db_session, people, zones, login):
    sara, _, _ = people
    c = login(sara)
    spot(c, zones["Library"].id)

    spot(c, zones["CED"].id)

    items = c.get("/spotted-at").json()["items"]
    assert [(i["student"]["studentId"], i["zoneName"]) for i in items] == [(sara.id, "CED")]
    assert db_session.query(SpottedAt).filter_by(student_id=sara.id).count() == 1


def test_unknown_tag_is_400(people, zones, login):
    sara, _, _ = people
    res = spot(login(sara), 9999)
    assert res.status_code == 400
    assert res.json()["message"] == "Unknown tagId"


@pytest.mark.parametrize("payload", [{}, {"tagId": "library"}, {"zone": 1}])
def test_bad_body_is_400(people, zones, login, payload):
    sara, _, _ = people
    assert login(sara).put("/spotted-at", json=payload).status_code == 400


def test_no_token_is_401(client):
    assert client.put("/spotted-at", json={"tagId": 1}).status_code == 401
    assert client.get("/spotted-at").status_code == 401


# ---------- GET /spotted-at (4.7) ----------

def test_ticker_lists_opted_in_students_newest_first(db_session, people, zones, login):
    sara, hamza, ali = people
    spot(login(hamza), zones["AMAN Tower"].id)
    spot(login(sara), zones["Library"].id)
    # Ali never set a status, so he is not on the ticker (opt-in only).

    res = login(ali).get("/spotted-at")

    assert res.status_code == 200
    body = res.json()
    assert body["isMore"] is False
    assert [i["student"]["name"] for i in body["items"]] == ["Sara A.", "Hamza K."]
    first = body["items"][0]
    assert first["student"] == {"studentId": sara.id, "name": "Sara A.", "profilePhoto": f"{BASE}/media/profile/sara.jpg"}
    assert first["tagId"] == zones["Library"].id
    assert first["zoneName"] == "Library"
    assert set(first) == {"student", "tagId", "zoneName", "since", "expiresAt"}


def test_entries_expire_after_2_hours(db_session, people, zones, login):
    sara, hamza, _ = people
    spot(login(sara), zones["Library"].id)
    row = db_session.query(SpottedAt).filter_by(student_id=sara.id).one()
    row.updated_at = svc.utc_now() - timedelta(hours=2, minutes=1)
    db_session.commit()

    assert login(hamza).get("/spotted-at").json()["items"] == []


def test_entry_just_under_2_hours_is_still_shown(db_session, people, zones, login):
    sara, hamza, _ = people
    spot(login(sara), zones["Library"].id)
    row = db_session.query(SpottedAt).filter_by(student_id=sara.id).one()
    row.updated_at = svc.utc_now() - timedelta(hours=1, minutes=59)
    db_session.commit()

    assert len(login(hamza).get("/spotted-at").json()["items"]) == 1


def test_zone_filter(people, zones, login):
    sara, hamza, ali = people
    spot(login(sara), zones["Library"].id)
    spot(login(hamza), zones["CED"].id)

    items = login(ali).get(f"/spotted-at?zone={zones['CED'].id}").json()["items"]

    assert [i["student"]["name"] for i in items] == ["Hamza K."]


def test_unknown_zone_filter_is_400(people, zones, login):
    sara, _, _ = people
    res = login(sara).get("/spotted-at?zone=9999")
    assert res.status_code == 400
    assert res.json()["message"] == "Invalid zone"


def test_paging_with_offset_and_limit(db_session, zones, login):
    students = [Student(email=f"s{i}@khi.iba.edu.pk", password_hash="x", name=f"S{i}", is_verified=True) for i in range(3)]
    db_session.add_all(students)
    db_session.commit()
    for s in students:
        spot(login(s), zones["Library"].id)
    c = login(students[0])

    first = c.get("/spotted-at?limit=2").json()
    second = c.get("/spotted-at?limit=2&offset=2").json()

    assert first["isMore"] is True and len(first["items"]) == 2
    assert second["isMore"] is False and len(second["items"]) == 1


@pytest.mark.parametrize("query", ["limit=0", "limit=51", "offset=-1"])
def test_bad_paging_is_400(people, zones, login, query):
    sara, _, _ = people
    assert login(sara).get(f"/spotted-at?{query}").status_code == 400


def test_suspended_students_are_hidden(db_session, people, zones, login):
    sara, hamza, _ = people
    spot(login(sara), zones["Library"].id)
    sara.is_suspended = True
    db_session.commit()

    assert login(hamza).get("/spotted-at").json()["items"] == []
