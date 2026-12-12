"""One-time codes for email verification.

SCRUM-19 creates and hashes the 6-digit code. SCRUM-20 sends it by email and enforces the resend
cooldown (429). Email goes through Brevo's HTTP API when BREVO_API_KEY is set, else SMTP when SMTP_HOST
is set, else (dev) the code is printed in the server log.
"""

import json
import math
import secrets
import smtplib
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from email.message import EmailMessage

from fastapi import HTTPException
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.config import get_settings
from app.models import OtpCode, Student
from app.security import hash_password, verify_password

def generate_code() -> str:
    """6-digit code from a cryptographically secure source (not random.randint)."""
    return f"{secrets.randbelow(1_000_000):06d}"


def _fixed_code() -> str | None:
    """SCRUM-56: DEV_FIXED_OTP for end-to-end tests; never used in production."""
    settings = get_settings()
    code = settings.dev_fixed_otp.strip()
    if not code or settings.environment == "production":
        return None
    if len(code) != 6 or not code.isdigit():
        raise RuntimeError("DEV_FIXED_OTP must be exactly 6 digits")
    return code


def issue_otp(db: Session, student: Student) -> str:
    """Invalidate any previous codes for this student and store a fresh hashed one. Returns the plain code."""
    db.execute(delete(OtpCode).where(OtpCode.student_id == student.id))
    code = _fixed_code() or generate_code()
    db.add(
        OtpCode(
            student_id=student.id,
            code_hash=hash_password(code),  # stored hashed, like a password
            expires_at=datetime.now(timezone.utc) + timedelta(minutes=get_settings().otp_expire_minutes),
            attempts=0,
        )
    )
    return code


def as_utc(value: datetime) -> datetime:
    """Public on purpose: SCRUM-21 imports it.

    SQLite returns datetimes without a timezone; PostgreSQL returns them with one.
    Comparing the two kinds raises an error, so attach UTC when it's missing.
    """
    return value.replace(tzinfo=timezone.utc) if value.tzinfo is None else value


def enforce_resend_cooldown(db: Session, student: Student) -> None:
    """Raise 429 if the latest code was issued too recently.

    Must run BEFORE issue_otp, which deletes the old row this check reads.
    """
    cooldown = get_settings().otp_resend_cooldown_seconds
    latest = db.scalar(
        select(OtpCode)
        .where(OtpCode.student_id == student.id)
        .order_by(OtpCode.created_at.desc())
        .limit(1)
    )
    if latest is None:
        return
    elapsed = (datetime.now(timezone.utc) - as_utc(latest.created_at)).total_seconds()
    if elapsed < cooldown:
        wait = math.ceil(cooldown - elapsed)
        raise HTTPException(429, f"Please wait {wait} seconds before requesting another code")



def verify_otp_code(db: Session, student: Student, code: str) -> None:
    """SCRUM-21. Validate the 6-digit code, track failed attempts, and delete on success."""
    settings = get_settings()
    otp = db.scalar(
        select(OtpCode)
        .where(OtpCode.student_id == student.id)
        .order_by(OtpCode.created_at.desc())
        .limit(1)
    )
    if otp is None:
        raise HTTPException(400, "No active verification code; request a new one")

    if otp.attempts >= settings.otp_max_attempts:
        raise HTTPException(429, "Too many failed attempts; please request a new code")

    if as_utc(otp.expires_at) <= datetime.now(timezone.utc):
        db.delete(otp)
        db.commit()
        raise HTTPException(400, "Verification code has expired")

    if not verify_password(code, otp.code_hash):
        otp.attempts += 1
        db.commit()
        if otp.attempts >= settings.otp_max_attempts:
            raise HTTPException(429, "Too many failed attempts; please request a new code")
        raise HTTPException(400, "Invalid verification code")

    db.delete(otp)
BREVO_SEND_URL = "https://api.brevo.com/v3/smtp/email"

# The app waits 10 s for an answer, so give up on the email provider before that and return a clear 503.
EMAIL_TIMEOUT_SECONDS = 8
BREVO_USER_AGENT = "InIBA-API/1.0 (+https://iniba-api.onrender.com)"


def _send_with_brevo(settings, email: str, code: str) -> None:
    """Brevo transactional email API. Uses the API key (xkeysib-...), not an SMTP key."""
    body = {
        "sender": {"name": settings.email_from_name, "email": settings.smtp_from_email},
        "to": [{"email": email}],
        "subject": "Your InIBA verification code",
        "textContent": (
            f"Your InIBA verification code is {code}. It expires in {settings.otp_expire_minutes} minutes."
        ),
    }
    request = urllib.request.Request(
        BREVO_SEND_URL,
        data=json.dumps(body).encode(),
        method="POST",
        headers={
            # Paste errors in the host's settings often add spaces or a newline around the key.
            "api-key": settings.brevo_api_key.strip(),
            "Content-Type": "application/json",
            "Accept": "application/json",
            # Brevo's firewall can refuse Python's default "Python-urllib/x.y" client name.
            "User-Agent": BREVO_USER_AGENT,
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=EMAIL_TIMEOUT_SECONDS) as response:
            if response.status >= 300:
                _log_email_failure(f"HTTP {response.status}")
                raise HTTPException(503, "Could not send verification email")
    except urllib.error.HTTPError as err:
        # Bad key 401, unverified sender 400, blocked client 403. Log Brevo's reason (it never contains the key)
        # so the team can see it in the server logs; the app still only gets the generic 503.
        _log_email_failure(f"HTTP {err.code} {_brevo_reason(err)}")
        raise HTTPException(503, "Could not send verification email")
    except (urllib.error.URLError, OSError) as err:
        _log_email_failure(type(err).__name__)
        raise HTTPException(503, "Could not send verification email")


def _brevo_reason(err: urllib.error.HTTPError) -> str:
    """Brevo's error code and message, e.g. 'unauthorized: Key not found'. Short, and never includes the key."""
    try:
        data = json.loads(err.read() or b"{}")
        return f"{data.get('code', '')}: {data.get('message', '')}"[:200]
    except (ValueError, OSError):
        return ""


def _log_email_failure(reason: str) -> None:
    print(f"OTP email via Brevo failed: {reason}", flush=True)


def send_otp_email(email: str, code: str) -> None:
    settings = get_settings()
    if settings.brevo_api_key:
        _send_with_brevo(settings, email, code)
        return
    if not settings.smtp_host:
        # Keep this exact format: the code must be the last word on the line (an existing test parses it).
        print(f"[DEV] OTP for {email}: {code}", flush=True)
        return

    message = EmailMessage()
    message["Subject"] = "Your InIBA verification code"
    message["From"] = settings.smtp_from_email
    message["To"] = email
    message.set_content(
        f"Your InIBA verification code is {code}. It expires in {settings.otp_expire_minutes} minutes."
    )

    try:
        with smtplib.SMTP(settings.smtp_host, settings.smtp_port, timeout=EMAIL_TIMEOUT_SECONDS) as server:
            if settings.smtp_use_tls:
                server.starttls()
            if settings.smtp_username:
                server.login(settings.smtp_username, settings.smtp_password)
            server.send_message(message)
    except (smtplib.SMTPException, OSError):
        # Never put the raw error or the password in the response; the API doc wants {code, message}.
        raise HTTPException(503, "Could not send verification email")


