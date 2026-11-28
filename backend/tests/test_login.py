"""POST /auth/login (API doc 2.4): connects the app's Log In screen to the backend."""

import jwt
import pytest

from app.config import get_settings
from app.models import Student
from app.security import hash_password

EMAIL = "zunaira@khi.iba.edu.pk"
PASSWORD = "password123"


def _student(db, **kw) -> Student:
    s = Student(
        email=kw.pop("email", EMAIL),
        password_hash=hash_password(PASSWORD),
        name="Zunaira",
        is_verified=kw.pop("is_verified", True),
        **kw,
    )
    db.add(s)
    db.commit()
    return s


def _login(client, email=EMAIL, password=PASSWORD):
    return client.post("/auth/login", json={"email": email, "password": password})


def test_login_returns_token_and_student(client, db_session):
    s = _student(db_session, batch="2027", department="Computer Science")

    res = _login(client)

    assert res.status_code == 200
    body = res.json()
    assert body["expiresIn"] == get_settings().jwt_expire_hours * 3600
    assert body["student"] == {
        "studentId": s.id,
        "name": "Zunaira",
        "batch": "2027",
        "department": "Computer Science",
        "profilePhoto": None,
    }
    claims = jwt.decode(body["token"], get_settings().jwt_secret, algorithms=["HS256"])
    assert claims["sub"] == str(s.id)


def test_login_token_works_on_protected_routes(client, db_session):
    s = _student(db_session)
    token = _login(client).json()["token"]

    res = client.get(f"/profile/{s.id}", headers={"Authorization": f"Bearer {token}"})

    assert res.status_code == 200


def test_email_is_case_and_space_insensitive(client, db_session):
    _student(db_session)
    assert _login(client, email="  Zunaira@KHI.iba.edu.pk ").status_code == 200


@pytest.mark.parametrize(
    "email,password",
    [(EMAIL, "wrong-password"), ("nobody@khi.iba.edu.pk", PASSWORD), ("someone@gmail.com", PASSWORD)],
)
def test_wrong_email_or_password_is_401_with_same_message(client, db_session, email, password):
    _student(db_session)

    res = _login(client, email, password)

    assert res.status_code == 401
    assert res.json() == {"code": 401, "message": "Incorrect email or password"}


def test_unverified_account_is_403(client, db_session):
    _student(db_session, is_verified=False)

    res = _login(client)

    assert res.status_code == 403
    assert res.json()["message"] == "Please verify your email first"


def test_suspended_account_is_403(client, db_session):
    _student(db_session, is_suspended=True)

    res = _login(client)

    assert res.status_code == 403
    assert res.json()["message"] == "Account is suspended"


@pytest.mark.parametrize("payload", [{}, {"email": EMAIL}, {"password": PASSWORD}, {"email": "", "password": ""}])
def test_missing_fields_are_400(client, payload):
    assert client.post("/auth/login", json=payload).status_code == 400


def test_login_after_logout_gives_a_working_token(client, db_session):
    """Logout bumps token_version; a fresh login must issue a token with the new version."""
    s = _student(db_session)
    old = _login(client).json()["token"]
    client.post("/auth/logout", headers={"Authorization": f"Bearer {old}"})

    new = _login(client).json()["token"]

    assert client.get(f"/profile/{s.id}", headers={"Authorization": f"Bearer {old}"}).status_code == 401
    assert client.get(f"/profile/{s.id}", headers={"Authorization": f"Bearer {new}"}).status_code == 200
