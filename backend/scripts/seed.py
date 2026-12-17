"""Seed the database so the app is usable and demo-ready (SCRUM-18).

Always: the preset campus zones and societies. The app needs these (zone picker, feed filters, profile
setup), so the hosted API runs this script on every start (see backend/Dockerfile).

With SEED_PASSWORD set, also: one admin and sample students across batches, departments and societies,
each with a few text posts tagged with a campus zone, so the feed, filters, search and profiles have
something to show. Every sample account uses SEED_PASSWORD; on the hosted API pick a long random one.

Usage (from backend/):  python -m scripts.seed
Safe to re-run: anything that already exists is left as it is. Societies, posts and profile details are only
added to sample accounts created in the same run, so an existing account (a sample one whose posts were deleted,
or a real student who registered with a sample email) is never changed.
"""

import os
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone

import bcrypt
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.config import get_settings
from app.models import LocationTag, Post, Society, Student

# Names are matched by the app (kKnownSocieties in mobile/lib/features/profile/profile_repository.dart),
# so add new ones at the end rather than renaming.
ZONES = ["Library", "CED", "AMAN Tower", "Hostel", "Sports Complex", "Cafeteria", "Main Gate"]
SOCIETIES = ["Debating Society", "Drama Society", "IEEE", "Music Society", "Entrepreneurship Club"]


@dataclass(frozen=True)
class SampleStudent:
    handle: str  # email is <handle>@<ALLOWED_EMAIL_DOMAIN>
    name: str
    batch: str
    department: str
    societies: tuple[str, ...]
    posts: tuple[tuple[int, str, str], ...]  # (days ago, zone, text)


SAMPLE_STUDENTS = [
    SampleStudent("sara.a", "Sara A.", "2027", "Business", ("Debating Society", "IEEE"), (
        (0, "Library", "Library grind before midterms"),
        (1, "Cafeteria", "Chai at the cafeteria with the group"),
        (2, "AMAN Tower", "Debate practice ran late again"),
        (5, "Main Gate", "First day of the semester!"),
    )),
    SampleStudent("hamza.k", "Hamza K.", "2026", "Computer Science", ("IEEE",), (
        (0, "CED", "Pulled an all-nighter on the OS project"),
        (3, "Sports Complex", "Futsal after class, we lost 4-2"),
    )),
    SampleStudent("ayesha.r", "Ayesha R.", "2028", "Economics", ("Drama Society",), (
        (0, "AMAN Tower", "Rehearsals for the spring play start today"),
        (2, "Library", "Found the quiet corner on the second floor"),
    )),
    SampleStudent("bilal.m", "Bilal M.", "2025", "Accounting and Finance", ("Entrepreneurship Club",), (
        (1, "CED", "Pitch deck review with the E-Club"),
    )),
    SampleStudent("fatima.z", "Fatima Z.", "2026", "Business", ("Music Society", "Debating Society"), (
        (0, "Cafeteria", "Open mic tonight, who's coming?"),
        (4, "Hostel", "Hostel movie night"),
    )),
    SampleStudent("usman.t", "Usman T.", "2027", "Computer Science", ("IEEE", "Entrepreneurship Club"), (
        (1, "CED", "Hackathon team forming, need a designer"),
    )),
    SampleStudent("zara.h", "Zara H.", "2028", "Social Sciences", ("Drama Society", "Music Society"), (
        (0, "Main Gate", "Rain at the main gate, everyone stuck"),
    )),
    SampleStudent("ali.s", "Ali S.", "2025", "Economics", ("Debating Society",), (
        (2, "Sports Complex", "Cricket nets are finally open"),
    )),
]

# Extra profile details for the first sample student, so the profile screen has everything to show.
SAMPLE_PROFILE = {
    "bio": "need coffee before 9am classes",
    "mood_sticker": "sleepy",
    "tags": ["need coffee", "library regular", "night owl"],
}


@dataclass
class SeedSummary:
    zones: int = 0
    societies: int = 0
    students: int = 0
    posts: int = 0


def _ensure_reference_data(db: Session, summary: SeedSummary) -> None:
    for zone in ZONES:
        if not db.scalar(select(LocationTag).where(LocationTag.zone_name == zone)):
            db.add(LocationTag(zone_name=zone))
            summary.zones += 1
    for name in SOCIETIES:
        if not db.scalar(select(Society).where(Society.name == name)):
            db.add(Society(name=name))
            summary.societies += 1
    db.flush()


def _ensure_student(
    db: Session, email: str, password_hash: str, summary: SeedSummary, **fields
) -> tuple[Student, bool]:
    """Return the account with this email and whether this run created it."""
    student = db.scalar(select(Student).where(Student.email == email))
    if student is not None:
        return student, False
    student = Student(email=email, password_hash=password_hash, is_verified=True, **fields)
    db.add(student)
    db.flush()
    summary.students += 1
    return student, True


def _seed_sample(db: Session, sample: SampleStudent, student: Student, summary: SeedSummary) -> None:
    """Societies and posts for a sample account this run just created."""
    student.societies.extend(db.scalars(select(Society).where(Society.name.in_(sample.societies))))
    zones = {z.zone_name: z.id for z in db.scalars(select(LocationTag))}
    now = datetime.now(timezone.utc)
    for days_ago, zone, text in sample.posts:
        db.add(
            Post(
                author_id=student.id,
                content=text,
                location_tag_id=zones.get(zone),
                created_at=now - timedelta(days=days_ago, hours=1),
            )
        )
        summary.posts += 1


def _seed_profile(db: Session, student: Student) -> None:
    student.bio = SAMPLE_PROFILE["bio"]
    student.mood_sticker = SAMPLE_PROFILE["mood_sticker"]
    student.mood_set_at = datetime.now(timezone.utc)
    student.tags = SAMPLE_PROFILE["tags"]


def seed(db: Session, password: str = "", admin_email: str | None = None) -> SeedSummary:
    """Fill `db` and commit. Returns what was added (all zeros on a second run)."""
    settings = get_settings()
    domain = settings.allowed_email_domain
    summary = SeedSummary()

    _ensure_reference_data(db, summary)

    if password:
        hashed = bcrypt.hashpw(password.encode(), bcrypt.gensalt()).decode()
        _ensure_student(db, admin_email or f"admin@{domain}", hashed, summary, name="Admin", role="admin")
        for i, sample in enumerate(SAMPLE_STUDENTS):
            student, created = _ensure_student(
                db, f"{sample.handle}@{domain}", hashed, summary,
                name=sample.name, batch=sample.batch, department=sample.department, role="student",
            )
            if not created:  # already there: never re-add posts or overwrite what the student changed
                continue
            _seed_sample(db, sample, student, summary)
            if i == 0:
                _seed_profile(db, student)

    db.commit()
    return summary


def main() -> None:
    from app.db import SessionLocal

    password = os.environ.get("SEED_PASSWORD", "")
    with SessionLocal() as db:
        summary = seed(db, password=password, admin_email=os.environ.get("SEED_ADMIN_EMAIL") or None)
    print(
        f"Seed complete: added {summary.zones} zones, {summary.societies} societies, "
        f"{summary.students} accounts, {summary.posts} posts."
    )
    if not password:
        print("SEED_PASSWORD not set: zones and societies only (no sample accounts).")


if __name__ == "__main__":
    main()
