"""Push notification helper for IBA Moment alerts (SCRUM-43)."""

import logging
from datetime import datetime

from app.config import get_settings

logger = logging.getLogger(__name__)


def send_moment_push(
    *,
    student_id: int,
    tokens: list[str],
    closes_at: datetime,
) -> list[str]:
    """Send push notification to a student's device tokens; returns tokens to prune if invalid."""
    if not tokens:
        return []

    settings = get_settings()
    creds_path = getattr(settings, "fcm_credentials_path", "")

    title = "IBA Moment is live!"
    body = "You have 2 minutes to post your IBA Moment before the window closes."
    data = {
        "type": "iba_moment",
        "closes_at": closes_at.isoformat(),
    }

    if not creds_path:
        logger.info(
            "[SCRUM-43 DEV PUSH] student_id=%s title=%r body=%r tokens=%s data=%s",
            student_id,
            title,
            body,
            tokens,
            data,
        )
        return []

    import firebase_admin
    from firebase_admin import credentials, messaging

    if not firebase_admin._apps:
        cred = credentials.Certificate(creds_path)
        firebase_admin.initialize_app(cred)

    invalid_tokens: list[str] = []
    for token in tokens:
        msg = messaging.Message(
            notification=messaging.Notification(title=title, body=body),
            data=data,
            token=token,
            android=messaging.AndroidConfig(priority="high"),
            apns=messaging.APNSConfig(
                headers={"apns-priority": "10"},
                payload=messaging.APNSPayload(aps=messaging.Aps(sound="default")),
            ),
        )
        try:
            messaging.send(msg)
        except Exception as exc:
            err_text = str(exc).lower()
            if "registration-token-not-registered" in err_text or "not found" in err_text:
                invalid_tokens.append(token)
            else:
                logger.warning("Failed to send FCM push to token %s...: %s", token[:12], exc)

    return invalid_tokens