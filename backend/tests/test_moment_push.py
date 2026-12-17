"""SCRUM-82: device tokens (API doc 7.1) and the "your IBA Moment is open" push."""

from datetime import date, datetime, timedelta, timezone

import pytest
from firebase_admin import exceptions as fb_exceptions
from firebase_admin import messaging
from sqlalchemy import func, select

from app.models import DeviceToken, MomentWindow, Post, Student
from app.security import create_access_token, hash_password
from app.services import push
from app.services.moments import notify_open_windows
from app.services.push import FirebasePushSender, LogPushSender, PushMessage

DAY = date(2026, 11, 26)
OPENS = datetime(2026, 11, 26, 9, 0, tzinfo=timezone.utc)  # 14:00 in Karachi
CLOSES = OPENS + timedelta(seconds=120)


class RecordingSender:
    def __init__(self, dead: tuple[str, ...] = ()) -> None:
        self.sent: list[tuple[list[str], PushMessage]] = []
        self.dead = dead

    def send(self, tokens, message):
        self.sent.append((list(tokens), message))
        return [t for t in tokens if t in self.dead]


def make_student(db, email="sara.a@khi.iba.edu.pk", **extra) -> Student:
    s = Student(email=email, password_hash=hash_password("password123"), name="Sara", is_verified=True, **extra)
    db.add(s)
    db.commit()
    return s


def auth(s: Student) -> dict[str, str]:
    return {"Authorization": f"Bearer {create_access_token(s.id, token_version=s.token_version)}"}


def tokens_of(db, s: Student) -> list[str]:
    return list(db.scalars(select(DeviceToken.token).where(DeviceToken.student_id == s.id)))


def open_window(db, s: Student, opens=OPENS, closes=CLOSES) -> MomentWindow:
    w = MomentWindow(student_id=s.id, day=DAY, opens_at=opens, closes_at=closes)
    db.add(w)
    db.commit()
    return w


def add_token(db, s: Student, token="tok-1") -> None:
    db.add(DeviceToken(student_id=s.id, token=token, platform="android"))
    db.commit()


# ---------- POST / DELETE /notifications/device-token (API doc 7.1) ----------


def test_register_stores_the_token(client, db_session):
    s = make_student(db_session)
    res = client.post("/notifications/device-token", json={"token": "fcm-abc", "platform": "android"}, headers=auth(s))
    assert res.status_code == 200
    assert res.json() == {"message": "Device registered"}
    assert tokens_of(db_session, s) == ["fcm-abc"]


def test_registering_the_same_token_again_has_no_effect(client, db_session):
    s = make_student(db_session)
    for _ in range(2):
        client.post("/notifications/device-token", json={"token": "fcm-abc", "platform": "android"}, headers=auth(s))
    assert db_session.scalar(select(func.count()).select_from(DeviceToken)) == 1


def test_a_phone_that_changes_hands_moves_to_the_new_student(client, db_session):
    sara, ali = make_student(db_session), make_student(db_session, email="ali@khi.iba.edu.pk")
    body = {"token": "shared-phone", "platform": "android"}
    client.post("/notifications/device-token", json=body, headers=auth(sara))
    client.post("/notifications/device-token", json=body, headers=auth(ali))
    assert tokens_of(db_session, sara) == []
    assert tokens_of(db_session, ali) == ["shared-phone"]


@pytest.mark.parametrize(
    "body",
    [{"token": "", "platform": "android"}, {"token": "has space", "platform": "android"},
     {"token": "ok", "platform": "windows"}, {"platform": "android"}],
)
def test_invalid_token_is_400(client, db_session, body):
    s = make_student(db_session)
    assert client.post("/notifications/device-token", json=body, headers=auth(s)).status_code == 400


def test_register_needs_login(client):
    assert client.post("/notifications/device-token", json={"token": "x", "platform": "android"}).status_code == 401


def test_delete_removes_only_my_token(client, db_session):
    sara, ali = make_student(db_session), make_student(db_session, email="ali@khi.iba.edu.pk")
    add_token(db_session, sara, "sara-phone")
    add_token(db_session, ali, "ali-phone")
    res = client.request("DELETE", "/notifications/device-token", json={"token": "ali-phone", "platform": "android"},
                         headers=auth(sara))
    assert res.status_code == 204
    assert tokens_of(db_session, ali) == ["ali-phone"]  # not Sara's to remove
    client.request("DELETE", "/notifications/device-token", json={"token": "sara-phone", "platform": "android"},
                   headers=auth(sara))
    assert tokens_of(db_session, sara) == []


def test_logout_removes_the_students_tokens(client, db_session):
    s = make_student(db_session)
    add_token(db_session, s, "phone-1")
    add_token(db_session, s, "phone-2")
    assert client.post("/auth/logout", headers=auth(s)).status_code == 200
    assert tokens_of(db_session, s) == []


# ---------- notify_open_windows ----------


def test_open_window_pushes_once_with_a_tap_target(db_session):
    s = make_student(db_session)
    add_token(db_session, s, "tok-1")
    w = open_window(db_session, s)
    sender = RecordingSender()

    assert notify_open_windows(db_session, OPENS + timedelta(seconds=10), sender) == 1
    assert notify_open_windows(db_session, OPENS + timedelta(seconds=40), sender) == 0  # only once

    [(tokens, message)] = sender.sent
    assert tokens == ["tok-1"]
    assert message.data["type"] == "iba_moment"
    assert message.data["closesAt"] == CLOSES.isoformat()
    assert "2 minutes" in message.body
    db_session.refresh(w)
    assert w.notified_at is not None


def test_no_push_before_the_window_opens_or_after_it_closes(db_session):
    s = make_student(db_session)
    add_token(db_session, s)
    open_window(db_session, s)
    sender = RecordingSender()
    notify_open_windows(db_session, OPENS - timedelta(seconds=1), sender)
    notify_open_windows(db_session, CLOSES, sender)  # a late push for a closed window is useless
    assert sender.sent == []


def test_students_without_a_phone_are_skipped(db_session):
    s = make_student(db_session)
    open_window(db_session, s)
    sender = RecordingSender()
    assert notify_open_windows(db_session, OPENS + timedelta(seconds=5), sender) == 0
    assert sender.sent == []


def test_no_push_if_todays_moment_is_already_posted(db_session):
    s = make_student(db_session)
    add_token(db_session, s)
    open_window(db_session, s)
    db_session.add(Post(author_id=s.id, content="early", is_moment=True, created_at=OPENS))
    db_session.commit()
    sender = RecordingSender()
    notify_open_windows(db_session, OPENS + timedelta(seconds=5), sender)
    assert sender.sent == []


def test_suspended_or_unverified_students_get_no_push(db_session):
    suspended = make_student(db_session, email="s@khi.iba.edu.pk", is_suspended=True)
    pending = make_student(db_session, email="p@khi.iba.edu.pk")
    pending.is_verified = False
    db_session.commit()
    for i, s in enumerate((suspended, pending)):
        add_token(db_session, s, f"tok-{i}")
        open_window(db_session, s)
    sender = RecordingSender()
    notify_open_windows(db_session, OPENS + timedelta(seconds=5), sender)
    assert sender.sent == []


def test_dead_tokens_are_deleted_and_live_ones_kept(db_session):
    s = make_student(db_session)
    add_token(db_session, s, "old-phone")
    add_token(db_session, s, "new-phone")
    open_window(db_session, s)
    notify_open_windows(db_session, OPENS + timedelta(seconds=5), RecordingSender(dead=("old-phone",)))
    assert tokens_of(db_session, s) == ["new-phone"]


def test_each_student_is_pushed_on_their_own_window(db_session):
    sara, ali = make_student(db_session), make_student(db_session, email="ali@khi.iba.edu.pk")
    add_token(db_session, sara, "sara-phone")
    add_token(db_session, ali, "ali-phone")
    open_window(db_session, sara)
    open_window(db_session, ali, OPENS + timedelta(hours=3), CLOSES + timedelta(hours=3))
    sender = RecordingSender()
    notify_open_windows(db_session, OPENS + timedelta(seconds=5), sender)
    assert [t for t, _ in sender.sent] == [["sara-phone"]]


# ---------- senders ----------


def test_firebase_sender_reports_unregistered_tokens_as_dead(monkeypatch):
    def fake_send(msg, app=None):
        if msg.token == "gone":
            raise messaging.UnregisteredError("not registered")
        if msg.token == "flaky":
            raise fb_exceptions.UnavailableError("try later")
        assert msg.android.priority == "high"

    monkeypatch.setattr(messaging, "send", fake_send)
    sender = object.__new__(FirebasePushSender)  # skip loading real credentials
    sender._app = None
    dead = sender.send(["ok", "gone", "flaky"], PushMessage("t", "b", {"type": "iba_moment"}))
    assert dead == ["gone"]  # a temporary failure keeps the token


def test_bad_firebase_credentials_fall_back_to_logging(monkeypatch):
    class FakeSettings:
        firebase_credentials = "{not json"

    monkeypatch.setattr(push, "get_settings", lambda: FakeSettings())
    push.get_push_sender.cache_clear()
    try:
        assert isinstance(push.get_push_sender(), LogPushSender)
    finally:
        push.get_push_sender.cache_clear()


def test_without_credentials_pushes_are_only_printed(capsys):
    push.get_push_sender.cache_clear()
    sender = push.get_push_sender()
    assert isinstance(sender, LogPushSender)
    assert sender.send(["t"], PushMessage("Open!", "b", {"type": "iba_moment"})) == []
    assert "[DEV PUSH] Open! -> 1 device(s)" in capsys.readouterr().out


# ---------- scripts/open_moment ----------


def test_open_moment_for_one_student_only(db_session):
    from scripts.open_moment import open_moment

    sara, ali = make_student(db_session), make_student(db_session, email="ali@khi.iba.edu.pk")
    assert open_moment(db_session, " Sara.A@khi.iba.edu.pk ", 120) == 1

    windows = {w.student_id: w for w in db_session.scalars(select(MomentWindow))}
    assert set(windows) == {sara.id}  # Ali untouched: no surprise push to the rest of the team
    assert windows[sara.id].notified_at is None


def test_open_moment_unknown_email_opens_nothing(db_session):
    from scripts.open_moment import open_moment

    make_student(db_session)
    assert open_moment(db_session, "nobody@khi.iba.edu.pk", 120) == 0
    assert db_session.scalar(select(func.count()).select_from(MomentWindow)) == 0


def test_open_moment_needs_an_email_or_all():
    from scripts.open_moment import main

    assert main([]) == 1  # prints the usage, opens nothing
