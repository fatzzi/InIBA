"""Tests for SCRUM-43: IBA Moment push notifications and device token endpoints."""

from datetime import datetime, timedelta, timezone
from unittest.mock import patch

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.db import Base, get_db
from app.main import app
from app.models import DeviceToken, MomentWindow, Student
from app.security import create_access_token, hash_password
from app.services import moments as moments_svc


@pytest.fixture()
def session_and_client():
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    TestingSessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)
    Base.metadata.create_all(bind=engine)

    def override_get_db():
        db = TestingSessionLocal()
        try:
            yield db
        finally:
            db.close()

    app.dependency_overrides[get_db] = override_get_db
    client = TestClient(app)
    db = TestingSessionLocal()
    try:
        yield db, client
    finally:
        db.close()
        app.dependency_overrides.clear()


def _create_student(db: Session, email: str = "ali.cs26@iba.edu.pk") -> Student:
    student = Student(
        email=email,
        password_hash=hash_password("StrongPass123!"),
        name="Test Student",
        batch="2026",
        department="CS",
        role="student",
        is_verified=True,
        is_suspended=False,
    )
    db.add(student)
    db.commit()
    db.refresh(student)
    return student


def test_register_upsert_and_unregister_device_token(session_and_client):
    db, client = session_and_client
    student = _create_student(db)
    token_jwt = create_access_token(student.id)
    headers = {"Authorization": f"Bearer {token_jwt}"}

    # 1. Register token
    res = client.post(
        "/notifications/device-token",
        json={"token": "fcm-tok-1", "platform": "android"},
        headers=headers,
    )
    assert res.status_code == 200
    assert res.json() == {"status": "registered"}

    rows = db.query(DeviceToken).filter(DeviceToken.student_id == student.id).all()
    assert len(rows) == 1
    assert rows[0].token == "fcm-tok-1"
    assert rows[0].platform == "android"

    # 2. Upsert same token with updated platform
    res_upsert = client.post(
        "/notifications/device-token",
        json={"token": "fcm-tok-1", "platform": "ios"},
        headers=headers,
    )
    assert res_upsert.status_code == 200
    db.expire_all()
    rows = db.query(DeviceToken).filter(DeviceToken.student_id == student.id).all()
    assert len(rows) == 1
    assert rows[0].platform == "ios"

    # 3. Unregister token on logout
    res_del = client.request(
        "DELETE",
        "/notifications/device-token",
        json={"token": "fcm-tok-1"},
        headers=headers,
    )
    assert res_del.status_code == 204
    assert db.query(DeviceToken).filter(DeviceToken.token == "fcm-tok-1").count() == 0


def test_notify_due_moments_triggers_once_and_dev_mode(session_and_client, caplog):
    db, _ = session_and_client
    student = _create_student(db, email="sana.cs26@iba.edu.pk")
    db.add(DeviceToken(student_id=student.id, token="fcm-sana-1", platform="android"))
    db.commit()

    base_now = datetime(2026, 11, 28, 7, 0, 0, tzinfo=timezone.utc)  # 12:00 PM PKT
    window = moments_svc.window_for_today(db, student, base_now)

    # Pin a deterministic open window [t_open, t_close)
    t_open = base_now + timedelta(minutes=5)
    window.opens_at = t_open
    window.closes_at = t_open + timedelta(seconds=120)
    window.notified_at = None
    db.commit()

    # Before window opens -> 0 sent
    assert moments_svc.notify_due_moments(db, t_open - timedelta(seconds=1)) == 0

    # Inside window in dev mode (no FCM creds set) -> logs & sends once
    with caplog.at_level("INFO"):
        first_sent = moments_svc.notify_due_moments(db, t_open + timedelta(seconds=2))
    assert first_sent == 1
    assert any("SCRUM-43 DEV PUSH" in rec.message for rec in caplog.records)

    db.refresh(window)
    assert window.notified_at is not None

    # Second call during same window -> 0 sent (idempotent, no duplicate push)
    second_sent = moments_svc.notify_due_moments(db, t_open + timedelta(seconds=30))
    assert second_sent == 0

    # After window closes -> 0 sent
    assert moments_svc.notify_due_moments(db, window.closes_at + timedelta(seconds=1)) == 0


def test_notify_due_moments_prunes_invalid_fcm_token(session_and_client):
    db, _ = session_and_client
    student = _create_student(db, email="zain.cs26@iba.edu.pk")
    db.add(DeviceToken(student_id=student.id, token="stale-fcm-token", platform="android"))
    db.commit()

    t_open = datetime(2026, 11, 28, 8, 0, 0, tzinfo=timezone.utc)
    db.add(
        MomentWindow(
            student_id=student.id,
            day=t_open.astimezone(moments_svc.CAMPUS_TZ).date(),
            opens_at=t_open,
            closes_at=t_open + timedelta(seconds=120),
            notified_at=None,
        )
    )
    db.commit()

    with patch("app.services.moments.send_moment_push", return_value=["stale-fcm-token"]):
        sent = moments_svc.notify_due_moments(db, t_open + timedelta(seconds=1))

    assert sent == 1
    assert db.query(DeviceToken).filter(DeviceToken.token == "stale-fcm-token").count() == 0