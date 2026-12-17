"""SCRUM-56: backend support for the end-to-end app tests (DEV_FIXED_OTP, scripts/e2e_server.py)."""

from unittest.mock import patch

import pytest

from app.config import Settings, get_settings
from app.models import Student
from app.otp import issue_otp
from scripts import e2e_server

GOOD = {
    "email": "e2e.student@khi.iba.edu.pk",
    "password": "S3cure!pass",
    "confirmPassword": "S3cure!pass",
    "name": "E2E Student",
}


@pytest.fixture()
def fixed_otp(monkeypatch):
    def _set(code: str, environment: str = "development"):
        monkeypatch.setenv("DEV_FIXED_OTP", code)
        monkeypatch.setenv("ENVIRONMENT", environment)
        get_settings.cache_clear()

    yield _set
    get_settings.cache_clear()


def _student(db):
    s = Student(email="x@khi.iba.edu.pk", password_hash="x", name="X")
    db.add(s)
    db.commit()
    return s


def test_codes_are_random_by_default(db_session):
    s = _student(db_session)
    assert len({issue_otp(db_session, s) for _ in range(5)}) > 1


def test_fixed_code_is_used_off_production(db_session, fixed_otp):
    fixed_otp("123456")
    assert issue_otp(db_session, _student(db_session)) == "123456"


def test_fixed_code_is_ignored_in_production(db_session, fixed_otp):
    fixed_otp("123456", environment="production")
    s = _student(db_session)
    assert len({issue_otp(db_session, s) for _ in range(5)}) > 1


@pytest.mark.parametrize("bad", ["12345", "1234567", "abcdef"])
def test_fixed_code_must_be_six_digits(db_session, fixed_otp, bad):
    fixed_otp(bad)
    with pytest.raises(RuntimeError):
        issue_otp(db_session, _student(db_session))


def test_production_refuses_to_start_with_a_fixed_code():
    good = dict(
        environment="production",
        jwt_secret="x" * 40,
        database_url="postgresql://u:p@h/db",
        image_store="supabase",
        supabase_url="https://p.supabase.co",
        supabase_service_key="k",
        smtp_host="smtp.example.com",
        sightengine_api_user="test-user",
        sightengine_api_secret="test-secret",

    )
    assert Settings(**good).production_problems() == []
    assert Settings(**good, dev_fixed_otp="123456").production_problems() == [
        "DEV_FIXED_OTP is for end-to-end tests only; remove it"
    ]


def test_sign_up_and_verify_with_the_fixed_code(client, fixed_otp):
    """The flow the app's sign-up test drives: register, then verify with the known code."""
    fixed_otp("654321")
    with patch("app.routers.auth.send_otp_email"):
        assert client.post("/auth/register", json=GOOD).status_code == 201
    res = client.post("/auth/verify", json={"email": GOOD["email"], "code": "654321"})
    assert res.status_code == 200
    assert res.json()["token"]


def test_e2e_server_uses_its_own_database_and_test_settings():
    env = e2e_server.e2e_env()
    assert env["DATABASE_URL"].endswith("/e2e.db")
    assert env["DEV_FIXED_OTP"] == e2e_server.E2E_OTP
    assert env["SEED_PASSWORD"] == e2e_server.E2E_PASSWORD
    assert env["SMTP_HOST"] == "" and env["ENVIRONMENT"] == "development"
    assert env["MOMENT_PUSH_INTERVAL_SECONDS"] == "0"
