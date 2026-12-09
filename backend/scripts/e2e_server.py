"""Start a fresh backend for the end-to-end app tests (SCRUM-56).

Usage (from backend/):
    python -m scripts.e2e_server            then run the app tests (see docs/e2e-tests.md)

Every run starts clean, so the tests can be re-run the same day:
  1. deletes and re-creates a separate SQLite database, e2e.db (your normal iniba_dev.db is not touched);
  2. seeds the zones, societies and sample students (all with password E2E_PASSWORD);
  3. opens today's IBA Moment for every sample student for an hour;
  4. serves the API on 0.0.0.0:8000 with OTP emails off and every OTP = E2E_OTP.

These settings override your backend/.env for this run only.
Never point this at the shared/hosted database: step 1 only ever uses the local e2e.db file.
"""

import os
import subprocess
import sys
from pathlib import Path

BACKEND = Path(__file__).resolve().parent.parent
DB_FILE = BACKEND / "e2e.db"

# Keep these in sync with the defaults in mobile/integration_test/support.dart.
E2E_OTP = os.environ.get("E2E_OTP", "123456")
E2E_PASSWORD = os.environ.get("E2E_PASSWORD", "e2e-pass-123")
PORT = os.environ.get("E2E_PORT", "8000")
MOMENT_SECONDS = "3600"


def e2e_env() -> dict[str, str]:
    env = dict(os.environ)
    env.update(
        ENVIRONMENT="development",
        DATABASE_URL=f"sqlite:///{DB_FILE.as_posix()}",
        IMAGE_STORE="local",
        SMTP_HOST="",  # no emails: the OTP is printed and fixed
        BREVO_API_KEY="",  # no Brevo emails either (SCRUM-20)
        DEV_FIXED_OTP=E2E_OTP,
        SEED_PASSWORD=E2E_PASSWORD,
        MOMENT_PUSH_INTERVAL_SECONDS="0",  # no push checker
        FIREBASE_CREDENTIALS="",
        OTP_RESEND_COOLDOWN_SECONDS="0",
    )
    return env


def run(*args: str, env: dict[str, str]) -> None:
    print("$", " ".join(args), flush=True)
    subprocess.run([sys.executable, *args], cwd=BACKEND, env=env, check=True)


def main() -> int:
    env = e2e_env()
    DB_FILE.unlink(missing_ok=True)
    run("-m", "alembic", "upgrade", "head", env=env)
    run("-m", "scripts.seed", env=env)
    run("-m", "scripts.open_moment", "--all", MOMENT_SECONDS, env=env)
    print(f"\nE2E backend ready on http://0.0.0.0:{PORT}  (OTP {E2E_OTP}, password {E2E_PASSWORD}). Ctrl+C to stop.\n",
          flush=True)
    try:
        run("-m", "uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", PORT, env=env)
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == "__main__":
    sys.exit(main())
