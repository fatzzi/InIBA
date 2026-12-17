"""SCRUM-53: admin review queue and decisions (API doc 6.1, 6.2) plus the review page."""

from datetime import datetime, timedelta, timezone

import pytest

from app.main import app
from app.models import Post, Report, Student
from app.security import get_current_user, hash_password


@pytest.fixture(autouse=True)
def _feed_unlocked(monkeypatch):
    """The feed lock (SCRUM-48) has its own tests; here the feed only shows what moderation hides."""
    monkeypatch.setattr("app.services.feed.has_posted_today", lambda *a, **k: True)


@pytest.fixture()
def people(db_session):
    admin = Student(email="admin@khi.iba.edu.pk", password_hash="x", name="Admin", role="admin", is_verified=True)
    sara = Student(email="sara@khi.iba.edu.pk", password_hash="x", name="Sara", is_verified=True)
    zed = Student(email="zed@khi.iba.edu.pk", password_hash=hash_password("secret123"), name="Zed T.", is_verified=True)
    db_session.add_all([admin, sara, zed])
    db_session.commit()
    return admin, sara, zed


@pytest.fixture()
def post(db_session, people):
    _, _, zed = people
    p = Post(author_id=zed.id, content="hello campus")
    db_session.add(p)
    db_session.commit()
    return p


@pytest.fixture()
def login(client):
    def _login(student: Student):
        app.dependency_overrides[get_current_user] = lambda: student
        return client

    return _login


def _report(db, reporter, *, post=None, student=None, reason="Inappropriate content", minutes_ago=0, status="open"):
    r = Report(
        reporter_id=reporter.id,
        post_id=post.id if post else None,
        reported_student_id=student.id if student else None,
        reason=reason,
        status=status,
        created_at=datetime.now(timezone.utc) - timedelta(minutes=minutes_ago),
    )
    db.add(r)
    db.commit()
    return r


# ---------- GET /admin/reports (6.1) ----------

def test_queue_lists_pending_reports_oldest_first(db_session, people, post, login):
    admin, sara, zed = people
    newer = _report(db_session, sara, student=zed, reason="Harassment", minutes_ago=1)
    older = _report(db_session, sara, post=post, minutes_ago=10)
    _report(db_session, sara, post=post, status="ignored", minutes_ago=20)  # decided: not listed

    res = login(admin).get("/admin/reports")

    assert res.status_code == 200
    body = res.json()
    assert body["isMore"] is False
    assert [i["reportId"] for i in body["items"]] == [older.id, newer.id]
    p, s = body["items"]
    assert p["targetType"] == "post" and p["reason"] == "Inappropriate content" and p["reportedBy"] == sara.id
    assert p["post"]["postId"] == post.id and p["post"]["author"]["name"] == "Zed T." and p["student"] is None
    assert s["targetType"] == "student" and s["post"] is None
    assert s["student"] == {"studentId": zed.id, "name": "Zed T.", "profilePhoto": None}
    assert "createdAt" in p


def test_queue_filters_by_target_type(db_session, people, post, login):
    admin, sara, zed = people
    _report(db_session, sara, post=post)
    _report(db_session, sara, student=zed)
    c = login(admin)
    assert [i["targetType"] for i in c.get("/admin/reports?targetType=post").json()["items"]] == ["post"]
    assert [i["targetType"] for i in c.get("/admin/reports?targetType=student").json()["items"]] == ["student"]
    assert c.get("/admin/reports?targetType=comment").status_code == 400


def test_queue_paginates(db_session, people, post, login):
    admin, sara, _ = people
    for i in range(3):
        _report(db_session, sara, post=post, minutes_ago=10 - i)
    c = login(admin)
    first = c.get("/admin/reports?limit=2").json()
    assert first["isMore"] is True and len(first["items"]) == 2
    rest = c.get("/admin/reports?offset=2&limit=2").json()
    assert rest["isMore"] is False and len(rest["items"]) == 1
    assert c.get("/admin/reports?limit=51").status_code == 400


def test_student_gets_403_on_admin_endpoints(db_session, people, post, login):
    _, sara, _ = people
    r = _report(db_session, sara, post=post)
    c = login(sara)
    assert c.get("/admin/reports").status_code == 403
    assert c.post(f"/admin/reports/{r.id}/decision", json={"decision": "remove"}).status_code == 403
    db_session.refresh(post)
    assert post.is_removed is False


def test_no_token_is_401(client):
    assert client.get("/admin/reports").status_code == 401
    assert client.post("/admin/reports/1/decision", json={"decision": "ignore"}).status_code == 401


# ---------- POST /admin/reports/{reportId}/decision (6.2) ----------

def test_remove_post_report_removes_the_post(db_session, people, post, login):
    admin, sara, _ = people
    r = _report(db_session, sara, post=post)

    res = login(admin).post(f"/admin/reports/{r.id}/decision", json={"decision": "remove"})

    assert res.status_code == 200
    assert res.json() == {"reportId": r.id, "targetType": "post", "decision": "remove", "effect": "post_removed"}
    db_session.refresh(post)
    db_session.refresh(r)
    assert post.is_removed is True
    assert (r.status, r.decided_by) == ("removed", admin.id) and r.decided_at is not None
    assert login(admin).get("/admin/reports").json()["items"] == []


def test_remove_student_report_suspends_the_account(db_session, people, post, login, client):
    admin, sara, zed = people
    r = _report(db_session, sara, student=zed, reason="Harassment")

    res = login(admin).post(f"/admin/reports/{r.id}/decision", json={"decision": "remove"})

    assert res.json()["effect"] == "student_suspended"
    db_session.refresh(zed)
    assert zed.is_suspended is True
    # Their posts leave the feed ...
    assert post.id not in [p["postId"] for p in login(sara).get("/feed").json()["items"]]
    # ... and they can no longer log in (API doc 2.4: 403).
    app.dependency_overrides.pop(get_current_user, None)
    assert client.post("/auth/login", json={"email": zed.email, "password": "secret123"}).status_code == 403


def test_ignore_changes_nothing_else(db_session, people, post, login):
    admin, sara, zed = people
    r1 = _report(db_session, sara, post=post)
    r2 = _report(db_session, sara, student=zed)
    c = login(admin)

    assert c.post(f"/admin/reports/{r1.id}/decision", json={"decision": "ignore"}).json()["effect"] == "none"
    assert c.post(f"/admin/reports/{r2.id}/decision", json={"decision": "ignore"}).json() == {
        "reportId": r2.id, "targetType": "student", "decision": "ignore", "effect": "none"}
    db_session.refresh(post)
    db_session.refresh(zed)
    db_session.refresh(r1)
    assert post.is_removed is False and zed.is_suspended is False and r1.status == "ignored"


def test_already_decided_is_409(db_session, people, post, login):
    admin, sara, _ = people
    r = _report(db_session, sara, post=post)
    c = login(admin)
    c.post(f"/admin/reports/{r.id}/decision", json={"decision": "ignore"})

    res = c.post(f"/admin/reports/{r.id}/decision", json={"decision": "remove"})

    assert res.status_code == 409
    assert res.json()["message"] == "Report was already decided"
    db_session.refresh(post)
    assert post.is_removed is False


def test_unknown_report_is_404(people, login):
    admin, _, _ = people
    res = login(admin).post("/admin/reports/9999/decision", json={"decision": "ignore"})
    assert res.status_code == 404
    assert res.json()["message"] == "Report not found"


@pytest.mark.parametrize("payload", [{}, {"decision": "pending"}, {"decision": "delete"}, {"decision": 1}])
def test_invalid_decision_is_400(db_session, people, post, login, payload):
    admin, sara, _ = people
    r = _report(db_session, sara, post=post)
    assert login(admin).post(f"/admin/reports/{r.id}/decision", json=payload).status_code == 400
    db_session.refresh(r)
    assert r.status == "open"


# ---------- review page (SCRUM-53) ----------

def test_review_page_is_served(client):
    res = client.get("/admin/review")
    assert res.status_code == 200
    assert res.headers["content-type"].startswith("text/html")
    html = res.text
    assert "/admin/reports" in html and "/decision" in html and "/auth/login" in html
