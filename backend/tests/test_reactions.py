"""SCRUM-46: POST/DELETE /posts/{postId}/reactions."""

import pytest
from sqlalchemy import func, select

from app.main import app
from app.models import Post, Reaction, Student
from app.security import get_current_user


@pytest.fixture()
def world(db_session):
    a = Student(email="sara.a@khi.iba.edu.pk", password_hash="x", name="Sara A.", is_verified=True)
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


def _rows(db, post):
    return db.scalar(select(func.count()).select_from(Reaction).where(Reaction.post_id == post.id))


def test_react_returns_count_and_own_reaction(login, world, db_session):
    a, b, post, _ = world
    res = login(b).post(f"/posts/{post.id}/reactions", json={"emoji": "fire"})
    assert res.status_code == 200
    assert res.json() == {"postId": post.id, "reactionCount": 1, "yourReaction": "fire"}
    res = login(a).post(f"/posts/{post.id}/reactions", json={"emoji": "heart"})
    assert res.json() == {"postId": post.id, "reactionCount": 2, "yourReaction": "heart"}


@pytest.mark.parametrize("emoji", ["heart", "fire", "laugh", "wow", "sad", "clap"])
def test_every_allowed_emoji(login, world, emoji):
    _, b, post, _ = world
    assert login(b).post(f"/posts/{post.id}/reactions", json={"emoji": emoji}).json()["yourReaction"] == emoji


def test_reacting_again_replaces_not_adds(login, world, db_session):
    _, b, post, _ = world
    c = login(b)
    c.post(f"/posts/{post.id}/reactions", json={"emoji": "fire"})
    res = c.post(f"/posts/{post.id}/reactions", json={"emoji": "clap"})
    assert res.json() == {"postId": post.id, "reactionCount": 1, "yourReaction": "clap"}
    assert _rows(db_session, post) == 1


def test_same_emoji_twice_is_idempotent(login, world, db_session):
    _, b, post, _ = world
    c = login(b)
    c.post(f"/posts/{post.id}/reactions", json={"emoji": "wow"})
    res = c.post(f"/posts/{post.id}/reactions", json={"emoji": "wow"})
    assert res.json()["reactionCount"] == 1 and _rows(db_session, post) == 1


@pytest.mark.parametrize("body", [{"emoji": "thumbsup"}, {"emoji": ""}, {"emoji": "FIRE"}, {}, {"emoji": 3}])
def test_bad_emoji_is_400(login, world, db_session, body):
    _, b, post, _ = world
    res = login(b).post(f"/posts/{post.id}/reactions", json=body)
    assert res.status_code == 400
    assert res.json()["code"] == 400
    assert _rows(db_session, post) == 0


def test_unknown_and_removed_posts_are_404(login, world):
    _, b, _, removed = world
    c = login(b)
    assert c.post("/posts/9999/reactions", json={"emoji": "fire"}).status_code == 404
    assert c.post(f"/posts/{removed.id}/reactions", json={"emoji": "fire"}).status_code == 404
    assert c.delete("/posts/9999/reactions").status_code == 404


def test_remove_own_reaction(login, world, db_session):
    a, b, post, _ = world
    login(a).post(f"/posts/{post.id}/reactions", json={"emoji": "heart"})
    c = login(b)
    c.post(f"/posts/{post.id}/reactions", json={"emoji": "fire"})
    res = c.delete(f"/posts/{post.id}/reactions")
    assert res.status_code == 200
    assert res.json() == {"postId": post.id, "reactionCount": 1, "yourReaction": None}  # a's survives
    assert _rows(db_session, post) == 1


def test_remove_without_reacting_is_404(login, world):
    _, b, post, _ = world
    assert login(b).delete(f"/posts/{post.id}/reactions").status_code == 404


def test_requires_login(client, world):
    _, _, post, _ = world
    app.dependency_overrides.pop(get_current_user, None)
    assert client.post(f"/posts/{post.id}/reactions", json={"emoji": "fire"}).status_code == 401
    assert client.delete(f"/posts/{post.id}/reactions").status_code == 401


def test_feed_and_post_view_show_the_new_counts(login, world):
    a, b, post, _ = world
    login(a).post(f"/posts/{post.id}/reactions", json={"emoji": "laugh"})
    c = login(b)
    c.post(f"/posts/{post.id}/reactions", json={"emoji": "sad"})
    got = c.get(f"/posts/{post.id}").json()
    assert got["reactionCount"] == 2 and got["yourReaction"] == "sad"
    c.delete(f"/posts/{post.id}/reactions")
    got = c.get(f"/posts/{post.id}").json()
    assert got["reactionCount"] == 1 and got["yourReaction"] is None
