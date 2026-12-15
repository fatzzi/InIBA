"""SCRUM-47: POST/GET /posts/{postId}/comments."""

from datetime import datetime, timedelta, timezone

import pytest

from app.main import app
from app.models import Comment, Post, Student
from app.security import get_current_user


@pytest.fixture()
def world(db_session):
    a = Student(email="sara.a@khi.iba.edu.pk", password_hash="x", name="Sara A.", is_verified=True,
                profile_photo="/media/profile/sara.jpg")
    b = Student(email="hamza.k@khi.iba.edu.pk", password_hash="x", name="Hamza K.", is_verified=True)
    db_session.add_all([a, b])
    db_session.commit()
    post = Post(author_id=a.id, content="chai?")
    removed = Post(author_id=a.id, content="gone", is_removed=True)
    db_session.add_all([post, removed])
    db_session.commit()
    return a, b, post, removed


@pytest.fixture()
def login(client):
    def as_(student):
        app.dependency_overrides[get_current_user] = lambda: student
        return client

    return as_


def test_add_comment_returns_it_with_author(login, world):
    a, b, post, _ = world
    res = login(a).post(f"/posts/{post.id}/comments", json={"text": "  Same table tomorrow?  "})
    assert res.status_code == 201
    body = res.json()
    assert set(body) == {"commentId", "postId", "studentId", "author", "text", "timestamp"}
    assert body["text"] == "Same table tomorrow?"
    assert body["postId"] == post.id and body["studentId"] == a.id
    assert body["author"] == {
        "studentId": a.id, "name": "Sara A.", "profilePhoto": "http://testserver/media/profile/sara.jpg",
    }
    assert body["timestamp"].endswith("Z")


@pytest.mark.parametrize("body", [{"text": ""}, {"text": "   "}, {"text": "x" * 301}, {}, {"text": 5}])
def test_bad_text_is_400(login, world, db_session, body):
    _, b, post, _ = world
    res = login(b).post(f"/posts/{post.id}/comments", json=body)
    assert res.status_code == 400 and res.json()["code"] == 400
    assert db_session.query(Comment).count() == 0


def test_exactly_300_characters_is_fine(login, world):
    _, b, post, _ = world
    assert login(b).post(f"/posts/{post.id}/comments", json={"text": "x" * 300}).status_code == 201


def test_unknown_or_removed_post_is_404(login, world):
    _, b, _, removed = world
    c = login(b)
    assert c.post("/posts/9999/comments", json={"text": "hi"}).status_code == 404
    assert c.post(f"/posts/{removed.id}/comments", json={"text": "hi"}).status_code == 404
    assert c.get("/posts/9999/comments").status_code == 404
    assert c.get(f"/posts/{removed.id}/comments").status_code == 404


def test_list_is_oldest_first_and_paginated(login, world, db_session):
    a, b, post, _ = world
    t0 = datetime(2026, 12, 1, 10, 0, tzinfo=timezone.utc)
    for i in range(5):
        db_session.add(Comment(post_id=post.id, author_id=a.id if i % 2 else b.id, text=f"c{i}",
                               created_at=t0 + timedelta(minutes=i)))
    db_session.commit()
    c = login(b)
    page1 = c.get(f"/posts/{post.id}/comments", params={"limit": 2}).json()
    assert page1["isMore"] is True and [x["text"] for x in page1["items"]] == ["c0", "c1"]
    page2 = c.get(f"/posts/{post.id}/comments", params={"offset": 2, "limit": 2}).json()
    assert page2["isMore"] is True and [x["text"] for x in page2["items"]] == ["c2", "c3"]
    page3 = c.get(f"/posts/{post.id}/comments", params={"offset": 4, "limit": 2}).json()
    assert page3["isMore"] is False and [x["text"] for x in page3["items"]] == ["c4"]
    assert page1["items"][1]["author"]["name"] == "Sara A."


def test_empty_thread_and_other_posts_excluded(login, world, db_session):
    a, b, post, _ = world
    other = Post(author_id=a.id, content="other")
    db_session.add(other)
    db_session.commit()
    db_session.add(Comment(post_id=other.id, author_id=a.id, text="elsewhere"))
    db_session.commit()
    assert login(b).get(f"/posts/{post.id}/comments").json() == {"isMore": False, "items": []}


def test_limit_is_capped_at_50(login, world, db_session):
    a, b, post, _ = world
    db_session.add_all([Comment(post_id=post.id, author_id=a.id, text=str(i)) for i in range(55)])
    db_session.commit()
    res = login(b).get(f"/posts/{post.id}/comments", params={"limit": 500}).json()
    assert len(res["items"]) == 50 and res["isMore"] is True


def test_count_shows_on_the_post(login, world):
    a, b, post, _ = world
    c = login(b)
    c.post(f"/posts/{post.id}/comments", json={"text": "one"})
    c.post(f"/posts/{post.id}/comments", json={"text": "two"})
    assert c.get(f"/posts/{post.id}").json()["commentCount"] == 2


def test_requires_login(client, world):
    _, _, post, _ = world
    app.dependency_overrides.pop(get_current_user, None)
    assert client.post(f"/posts/{post.id}/comments", json={"text": "hi"}).status_code == 401
    assert client.get(f"/posts/{post.id}/comments").status_code == 401


# SCRUM-87: comments can be turned off per post.

def test_comments_on_by_default_when_posting(login, world):
    _, b, _, _ = world
    body = login(b).post("/posts", data={"content": "Library grind"}).json()
    assert body["commentsEnabled"] is True


def test_post_with_comments_off_rejects_new_comments(login, world, db_session):
    a, b, _, _ = world
    body = login(a).post("/posts", data={"content": "No comments please", "commentsEnabled": "false"}).json()
    assert body["commentsEnabled"] is False
    assert db_session.get(Post, body["postId"]).comments_enabled is False

    res = login(b).post(f"/posts/{body['postId']}/comments", json={"text": "but why"})
    assert res.status_code == 403
    assert res.json()["code"] == 403
    assert db_session.query(Comment).count() == 0


def test_comments_off_still_lists_the_thread_and_shows_in_the_feed(login, world, db_session):
    a, b, post, _ = world
    db_session.add(Comment(post_id=post.id, author_id=b.id, text="before it was turned off"))
    post.comments_enabled = False
    db_session.commit()
    api = login(b)
    thread = api.get(f"/posts/{post.id}/comments")
    assert thread.status_code == 200 and len(thread.json()["items"]) == 1
    assert api.get(f"/posts/{post.id}").json()["commentsEnabled"] is False
