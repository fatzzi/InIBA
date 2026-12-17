"""SCRUM-18: the seed script fills a fresh database and is safe to run again."""

from sqlalchemy import func, select

from app.models import LocationTag, Post, Society, Student
from scripts.seed import SAMPLE_STUDENTS, SOCIETIES, ZONES, seed

PASSWORD = "Seed-Pass-123"
DOMAIN = "khi.iba.edu.pk"


def count(db, model) -> int:
    return db.scalar(select(func.count()).select_from(model))


def test_fresh_database_gets_zones_societies_admin_and_sample_students(db_session):
    summary = seed(db_session, password=PASSWORD)

    assert sorted(z.zone_name for z in db_session.scalars(select(LocationTag))) == sorted(ZONES)
    assert sorted(s.name for s in db_session.scalars(select(Society))) == sorted(SOCIETIES)

    admin = db_session.scalar(select(Student).where(Student.email == f"admin@{DOMAIN}"))
    assert admin.role == "admin" and admin.is_verified

    students = list(db_session.scalars(select(Student).where(Student.role == "student")))
    assert len(students) == len(SAMPLE_STUDENTS)
    assert all(s.is_verified and s.batch and s.department and s.societies for s in students)
    # Spread across batches and departments, so every feed filter has something to show.
    assert len({s.batch for s in students}) >= 4
    assert len({s.department for s in students}) >= 4

    posts = list(db_session.scalars(select(Post)))
    assert len(posts) == sum(len(s.posts) for s in SAMPLE_STUDENTS) == summary.posts
    assert all(p.location_tag_id is not None for p in posts)
    assert summary.students == len(SAMPLE_STUDENTS) + 1


def test_running_twice_adds_nothing(db_session):
    seed(db_session, password=PASSWORD)
    before = [count(db_session, m) for m in (LocationTag, Society, Student, Post)]

    again = seed(db_session, password=PASSWORD)

    assert [count(db_session, m) for m in (LocationTag, Society, Student, Post)] == before
    assert (again.zones, again.societies, again.students, again.posts) == (0, 0, 0, 0)


def test_without_a_password_only_reference_data_is_added(db_session):
    seed(db_session)
    assert count(db_session, LocationTag) == len(ZONES)
    assert count(db_session, Society) == len(SOCIETIES)
    assert count(db_session, Student) == 0
    assert count(db_session, Post) == 0


def test_existing_zones_and_a_real_students_posts_are_left_alone(db_session):
    db_session.add(LocationTag(zone_name="Library"))
    sara = Student(email=f"sara.a@{DOMAIN}", password_hash="x", name="Sara (real)", is_verified=True)
    db_session.add(sara)
    db_session.flush()
    db_session.add(Post(author_id=sara.id, content="my own post"))
    db_session.commit()

    seed(db_session, password=PASSWORD)

    assert count(db_session, LocationTag) == len(ZONES)  # no duplicate Library
    assert sara.name == "Sara (real)"
    assert [p.content for p in db_session.scalars(select(Post).where(Post.author_id == sara.id))] == ["my own post"]


def test_seeded_student_can_log_in_and_see_zones_and_posts(client, db_session):
    seed(db_session, password=PASSWORD)

    res = client.post("/auth/login", json={"email": f"sara.a@{DOMAIN}", "password": PASSWORD})
    assert res.status_code == 200, res.text
    headers = {"Authorization": f"Bearer {res.json()['token']}"}

    zones = client.get("/locations", headers=headers)
    assert [z["zoneName"] for z in zones.json()["items"]] == ZONES

    # The feed is locked until the student has posted today (SCRUM-48). A seeded post made in the last hour
    # may fall on yesterday just after midnight, so post once if it is still locked.
    if client.get("/feed", headers=headers).status_code == 403:
        assert client.post("/posts", data={"content": "Back on campus"}, headers=headers).status_code == 201

    feed = client.get("/feed", headers=headers)
    assert feed.status_code == 200, feed.text
    assert len(feed.json()["items"]) > 0


def test_a_sample_account_whose_posts_were_deleted_gets_nothing_back(db_session):
    seed(db_session, password=PASSWORD)
    sara = db_session.scalar(select(Student).where(Student.email == f"sara.a@{DOMAIN}"))
    for post in db_session.scalars(select(Post).where(Post.author_id == sara.id)):
        db_session.delete(post)
    sara.societies.clear()
    sara.bio, sara.tags = "", []
    db_session.commit()

    again = seed(db_session, password=PASSWORD)  # the hosted API runs the seed on every restart

    assert count_posts(db_session, sara) == 0
    assert sara.societies == [] and sara.bio == "" and sara.tags == []
    assert (again.students, again.posts) == (0, 0)


def test_a_real_student_with_a_sample_email_is_not_given_sample_data(db_session):
    sara = Student(email=f"sara.a@{DOMAIN}", password_hash="x", name="Sara (real)", is_verified=True)
    db_session.add(sara)
    db_session.commit()

    seed(db_session, password=PASSWORD)

    assert count_posts(db_session, sara) == 0
    assert sara.societies == [] and not sara.bio and not sara.tags


def count_posts(db, student) -> int:
    return db.scalar(select(func.count()).select_from(Post).where(Post.author_id == student.id))
