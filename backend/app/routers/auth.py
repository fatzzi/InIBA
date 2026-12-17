"""E1 authentication endpoints (API doc section 2)."""

from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy import delete, select
from sqlalchemy.orm import Session

from app.config import get_settings
from app.db import get_db
from app.models import DeviceToken, Student
from app.otp import enforce_resend_cooldown, issue_otp, send_otp_email, verify_otp_code
from app.schemas.auth import (
    AuthResponse,
    LoginRequest,
    LogoutResponse,
    RegisterRequest,
    RegisterResponse,
    ResendOtpRequest,
    ResendOtpResponse,
    StudentSummary,
    VerifyOtpRequest,
)
from app.security import create_access_token, get_current_user, hash_password, verify_password

router = APIRouter(prefix="/auth", tags=["auth"])


@router.post("/register", status_code=status.HTTP_201_CREATED, response_model=RegisterResponse)
def register(body: RegisterRequest, db: Session = Depends(get_db)) -> RegisterResponse:
    """SCRUM-19. Create a pending (unverified) account and send a 6-digit OTP.

    - non-IBA email, short password, mismatched passwords -> 400 (schema validation)
    - email already belongs to a verified account -> 409
    - email belongs to a pending account that never verified -> that account is reused with the
      new password/name and a fresh OTP, so the student is not locked out (API doc 2.1)
    """
    student = db.scalar(select(Student).where(Student.email == body.email))

    if student is not None and student.is_verified:
        raise HTTPException(status.HTTP_409_CONFLICT, "Email already registered")

    if student is None:
        student = Student(email=body.email, password_hash=hash_password(body.password), name=body.name)
        db.add(student)
    else:
        #scrum57
        enforce_resend_cooldown(db, student)  # NEW
        student.password_hash = hash_password(body.password)
        student.name = body.name
    db.flush()  # assigns student.id so the OTP row can reference it

    code = issue_otp(db, student)
    db.commit()

    send_otp_email(student.email, code)
    return RegisterResponse(
        message=f"OTP sent to {student.email}",
        expires_in_minutes=get_settings().otp_expire_minutes,
    )


@router.post("/resend-otp", response_model=ResendOtpResponse)
def resend_otp(body: ResendOtpRequest, db: Session = Depends(get_db)) -> ResendOtpResponse:
    """SCRUM-20. 404 unknown account, 409 already verified, 429 too soon, 200 fresh code sent."""
    student = db.scalar(select(Student).where(Student.email == body.email))
    if student is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Account not found")
    if student.is_verified:
        raise HTTPException(status.HTTP_409_CONFLICT, "Account already verified")

    enforce_resend_cooldown(db, student)  # before issue_otp deletes the old code
    code = issue_otp(db, student)
    db.commit()

    send_otp_email(student.email, code)
    return ResendOtpResponse(
        message=f"OTP sent to {student.email}",
        expires_in_minutes=get_settings().otp_expire_minutes,
    )
@router.post("/verify", response_model=AuthResponse)
def verify_otp(body: VerifyOtpRequest, db: Session = Depends(get_db)) -> AuthResponse:
    """SCRUM-21. Verify 6-digit OTP, activate account, and issue a 24h JWT."""
    student = db.scalar(select(Student).where(Student.email == body.email))
    if student is None or student.is_verified:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No pending account for this email")

    verify_otp_code(db, student, body.code)
    student.is_verified = True
    db.commit()
    db.refresh(student)

    return _auth_response(student)


def _auth_response(student: Student) -> AuthResponse:
    """JWT + student summary, shared by verify and login. The token carries token_version so
    logging out (SCRUM-70) revokes it."""
    settings = get_settings()
    token = create_access_token(student.id, role=student.role, token_version=student.token_version or 0)
    return AuthResponse(
        token=token,
        expires_in=settings.jwt_expire_hours * 3600,
        student=StudentSummary(
            student_id=student.id,
            name=student.name,
            batch=student.batch,
            department=student.department,
            profile_photo=student.profile_photo,
        ),
    )


@router.post("/login", response_model=AuthResponse)
def login(body: LoginRequest, db: Session = Depends(get_db)) -> AuthResponse:
    """API doc 2.4. Log in a verified student and return a 24h JWT.

    401 for a wrong email OR a wrong password (same message, so nobody can test which emails
    exist). 403 when the account isn't verified yet, or is suspended.
    """
    student = db.scalar(select(Student).where(Student.email == body.email))
    if student is None or not verify_password(body.password, student.password_hash):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Incorrect email or password")
    if not student.is_verified:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Please verify your email first")
    if student.is_suspended:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Account is suspended")
    return _auth_response(student)


@router.post("/logout", response_model=LogoutResponse)
def logout(current_user: Student = Depends(get_current_user), db: Session = Depends(get_db)) -> LogoutResponse:
    """SCRUM-70. End the session so nobody else can use this account on the device.

    Bumps the student's token_version, so the JWT the app was holding (and any copy of it)
    gets 401 from now on. The app also deletes its stored JWT. Because the version is per
    student, this signs the student out on every device, not just this one.
    """
    current_user.token_version = (current_user.token_version or 0) + 1
    # SCRUM-82: a logged-out phone must not keep getting IBA Moment pushes for this account.
    db.execute(delete(DeviceToken).where(DeviceToken.student_id == current_user.id))
    db.commit()
    return LogoutResponse(message="Logged out")
