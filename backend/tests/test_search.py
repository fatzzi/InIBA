"""SCRUM-27: GET /students/search (API doc 3.1; FR 6; use case 4.2.1)."""

import pytest

from app.main import app
from app.models import Student
from app.security import get_current_user


def _student(db, name, batch="2027", department="Computer Science", **kw):
    email = name.lower().replace(" ", ".").replace("..", ".") + "@khi.iba.edu.pk"
    s = Student(email=email, password_hash="x", name=name,
                batch=batch, department=department, is_verified=kw.pop("is_verified", True), **kw)
    db.add(s)
    db.commit()
    return s


@pytest.fixture()
def me(db_session):
    return _student(db_session, "Zunaira F.", batch="2027")


@pytest.fixture()
def c(client, me):
    app.dependency_overrides[get_current_user] = lambda: me
    return client


def test_finds_part_of_a_name_case_insensitive(db_session, c):
    sara = _student(db_session, "Sara Ahmed", batch="2026", department="Business")
    _student(db_session, "Hamza Khan", batch="2026")

    res = c.get("/students/search", params={"q": "SAR"})

    assert res.status_code == 200
    assert res.json() == {
        "isMore": False,
        "items": [{"studentId": sara.id, "name": "Sara Ahmed", "batch": "2026",
                   "department": "Business", "profilePhoto": None}],
    }


def test_finds_by_batch(db_session, c, me):
    hamza = _student(db_session, "Hamza Khan", batch="2026")
    _student(db_session, "Sara Ahmed", batch="2028")

    items = c.get("/students/search", params={"q": "2026"}).json()["items"]

    assert [i["studentId"] for i in items] == [hamza.id]


def test_only_verified_and_not_suspended(db_session, c):
    _student(db_session, "Ali Unverified", is_verified=False)
    _student(db_session, "Ali Suspended", is_suspended=True)  # API doc 6.2: gone from search
    ok = _student(db_session, "Ali Raza")

    items = c.get("/students/search", params={"q": "ali"}).json()["items"]

    assert [i["studentId"] for i in items] == [ok.id]


def test_no_match_is_200_with_empty_items(c):
    res = c.get("/students/search", params={"q": "zzz"})
    assert res.status_code == 200
    assert res.json() == {"isMore": False, "items": []}  # the app shows its empty state (SCRUM-31)


@pytest.mark.parametrize("params", [{}, {"q": ""}, {"q": "   "}])
def test_empty_q_is_400(c, params):
    res = c.get("/students/search", params=params)
    assert res.status_code == 400


def test_pages_with_offset_and_limit_sorted_by_name(db_session, c):
    for n in ["Bilal", "Ayesha", "Danish", "Comil"]:
        _student(db_session, f"{n} Test")

    first = c.get("/students/search", params={"q": "test", "limit": 3}).json()
    rest = c.get("/students/search", params={"q": "test", "offset": 3, "limit": 3}).json()

    assert [i["name"] for i in first["items"]] == ["Ayesha Test", "Bilal Test", "Comil Test"]
    assert first["isMore"] is True
    assert [i["name"] for i in rest["items"]] == ["Danish Test"] and rest["isMore"] is False
    assert c.get("/students/search", params={"q": "test", "limit": 51}).status_code == 400


def test_wildcards_in_q_match_literally(db_session, c):
    _student(db_session, "Ali Raza")
    assert c.get("/students/search", params={"q": "%"}).json()["items"] == []
    assert c.get("/students/search", params={"q": "_"}).json()["items"] == []


def test_profile_photo_is_a_full_url(db_session, c):
    _student(db_session, "Sara Ahmed", profile_photo="/media/profile/2.jpg")
    photo = c.get("/students/search", params={"q": "sara"}).json()["items"][0]["profilePhoto"]
    assert photo.startswith("http") and photo.endswith("/media/profile/2.jpg")


def test_needs_a_token(client):
    assert client.get("/students/search", params={"q": "sara"}).status_code == 401
