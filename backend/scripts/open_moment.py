"""Open today's IBA Moment right now, for demos and manual testing.

Usage (from backend/):
    python -m scripts.open_moment you@khi.iba.edu.pk [seconds]   only that student (safe on the shared database)
    python -m scripts.open_moment --all [seconds]                 every student

The push checker (SCRUM-82) then sends "Your IBA Moment is open!" to the student's phone within
MOMENT_PUSH_INTERVAL_SECONDS. `seconds` defaults to the configured window length (120).
"""

import sys
from datetime import timedelta

from sqlalchemy import select

from app.config import get_settings
from app.db import SessionLocal
from app.models import Student
from app.services.moments import utc_now, window_for_today

USAGE = "Usage: python -m scripts.open_moment <email> [seconds]   or   python -m scripts.open_moment --all [seconds]"


def open_moment(db, email: str | None, seconds: int) -> int:
    """Open the window now for `email` (or every student when None). Returns how many students."""
    query = select(Student)
    if email is not None:
        query = query.where(Student.email == email.strip().lower())
    students = db.scalars(query).all()
    now = utc_now()
    for student in students:
        window = window_for_today(db, student, now)
        window.opens_at, window.closes_at = now, now + timedelta(seconds=seconds)
        window.notified_at = None  # SCRUM-82: the push checker sends the notification again
    db.commit()
    return len(students)


def main(argv: list[str]) -> int:
    if not argv or argv[0] in ("-h", "--help"):
        print(USAGE)
        return 1
    target = argv[0]
    seconds = int(argv[1]) if len(argv) > 1 else get_settings().moment_duration_seconds
    email = None if target == "--all" else target
    with SessionLocal() as db:
        count = open_moment(db, email, seconds)
    if count == 0:
        print(f"No student with the email {email}. Nothing opened.")
        return 1
    who = "every student" if email is None else email
    print(f"IBA Moment open for {seconds} seconds for {who} ({count} account(s)). The push follows within "
          f"MOMENT_PUSH_INTERVAL_SECONDS ({get_settings().moment_push_interval_seconds} s).")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
