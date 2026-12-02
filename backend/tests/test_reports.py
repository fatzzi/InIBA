"""SCRUM-50: report a post or a student with a reason (API doc 5.5 and 3.9; use case 4.4.6)."""

import pytest

from app.main import app
from app.models import Post, Report, Student
from app.security import get_current_user


@pytest.fixture()
def people(db_session):
    sara = Student(email="sara@khi.iba.edu.pk", password_hash="x", name="Sara", is_verified=True)
    hamza = Student(email="hamza@khi.iba.edu.pk", password_hash="x", name="Hamza", is_verified=True)
    db_session.add_all([sara, hamza])
    db_session.commit()
    return sara, hamza


@pytest.fixture()
def post(db_session, people):
    _, hamza = people
    p = Post(author_id=hamza.id, content="hello campus")
    db_session.add(p)
    db_session.commit()
    return p


@pytest.fixture()
def login(client):
    def _login(student: Student):
        app.dependency_overrides[get_current_user] = lambda: student
        return client

    return _login


# ---------- POST /posts/{postId}/report (5.5) ----------

def test_report_post_returns_200_and_queues_it(db_session, people, post, login):
    sara, _ = people

    res = login(sara).post(f"/posts/{post.id}/report", json={"reason": "Inappropriate image"})

    assert res.status_code == 200
    body = res.json()
    assert body["message"] == "Report submitted"
    report = db_session.get(Report, body["reportId"])
    assert (report.reporter_id, report.post_id, report.reported_student_id) == (sara.id, post.id, None)
    assert report.reason == "Inappropriate image"
    assert report.status == "open"  # pending in the review queue


def test_reported_post_stays_visible_until_reviewed(db_session, people, post, login):
    sara, _ = people
    c = login(sara)
    c.post(f"/posts/{post.id}/report", json={"reason": "Spam"})

    db_session.refresh(post)
    assert post.is_removed is False
    assert c.get(f"/posts/{post.id}").status_code == 200


def test_reason_is_trimmed(db_session, people, post, login):
    sara, _ = people
    rid = login(sara).post(f"/posts/{post.id}/report", json={"reason": "  Spam  "}).json()["reportId"]
    assert db_session.get(Report, rid).reason == "Spam"


@pytest.mark.parametrize("payload", [{}, {"reason": ""}, {"reason": "   "}, {"reason": "x" * 201}, {"reason": 5}])
def test_missing_or_bad_reason_is_400(people, post, login, payload):
    sara, _ = people
    res = login(sara).post(f"/posts/{post.id}/report", json=payload)
    assert res.status_code == 400
    assert res.json()["code"] == 400


def test_duplicate_pending_report_is_409(db_session, people, post, login):
    sara, _ = people
    c = login(sara)
    assert c.post(f"/posts/{post.id}/report", json={"reason": "Spam"}).status_code == 200

    res = c.post(f"/posts/{post.id}/report", json={"reason": "Harassment or bullying"})

    assert res.status_code == 409
    assert res.json()["message"] == "You've already reported this post"
    assert db_session.query(Report).count() == 1


def test_can_report_again_after_the_team_decided(db_session, people, post, login):
    """409 is only for a *pending* report (API doc 5.5)."""
    sara, _ = people
    c = login(sara)
    rid = c.post(f"/posts/{post.id}/report", json={"reason": "Spam"}).json()["reportId"]
    db_session.get(Report, rid).status = "ignored"
    db_session.commit()

    res = c.post(f"/posts/{post.id}/report", json={"reason": "Spam"})

    assert res.status_code == 200
    assert db_session.query(Report).count() == 2


def test_two_students_can_report_the_same_post(people, post, login, db_session):
    sara, hamza = people
    assert login(sara).post(f"/posts/{post.id}/report", json={"reason": "Spam"}).status_code == 200
    assert login(hamza).post(f"/posts/{post.id}/report", json={"reason": "Spam"}).status_code == 200
    assert db_session.query(Report).count() == 2


def test_unknown_or_removed_post_is_404(db_session, people, post, login):
    sara, _ = people
    c = login(sara)
    assert c.post("/posts/9999/report", json={"reason": "Spam"}).status_code == 404
    post.is_removed = True
    db_session.commit()
    res = c.post(f"/posts/{post.id}/report", json={"reason": "Spam"})
    assert res.status_code == 404
    assert res.json()["message"] == "Post not found"


def test_report_post_without_token_is_401(client, post):
    assert client.post(f"/posts/{post.id}/report", json={"reason": "Spam"}).status_code == 401


# ---------- POST /students/{id}/report (3.9) ----------

def test_report_student_returns_200_and_queues_it(db_session, people, login):
    sara, hamza = people

    res = login(sara).post(f"/students/{hamza.id}/report", json={"reason": "Offensive profile photo"})

    assert res.status_code == 200
    report = db_session.get(Report, res.json()["reportId"])
    assert (report.reporter_id, report.reported_student_id, report.post_id) == (sara.id, hamza.id, None)
    assert report.status == "open"
    db_session.refresh(hamza)
    assert hamza.is_suspended is False  # stays active until reviewed


def test_reporting_yourself_is_400(people, login):
    sara, _ = people
    res = login(sara).post(f"/students/{sara.id}/report", json={"reason": "Spam"})
    assert res.status_code == 400
    assert res.json()["message"] == "You can't report yourself"


def test_report_student_missing_reason_is_400(people, login):
    sara, hamza = people
    assert login(sara).post(f"/students/{hamza.id}/report", json={}).status_code == 400


def test_unknown_student_is_404(people, login):
    sara, _ = people
    res = login(sara).post("/students/9999/report", json={"reason": "Spam"})
    assert res.status_code == 404
    assert res.json()["message"] == "Student not found"


def test_duplicate_pending_student_report_is_409(people, login):
    sara, hamza = people
    c = login(sara)
    assert c.post(f"/students/{hamza.id}/report", json={"reason": "Spam"}).status_code == 200
    res = c.post(f"/students/{hamza.id}/report", json={"reason": "Spam"})
    assert res.status_code == 409
    assert res.json()["message"] == "You've already reported this student"


def test_post_and_student_reports_are_separate(people, post, login):
    """Reporting Hamza's post does not count as reporting Hamza."""
    sara, hamza = people
    c = login(sara)
    assert c.post(f"/posts/{post.id}/report", json={"reason": "Spam"}).status_code == 200
    assert c.post(f"/students/{hamza.id}/report", json={"reason": "Spam"}).status_code == 200


def test_report_student_without_token_is_401(client, people):
    _, hamza = people
    assert client.post(f"/students/{hamza.id}/report", json={"reason": "Spam"}).status_code == 401
