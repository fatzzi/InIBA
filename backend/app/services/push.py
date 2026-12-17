"""Push notifications through Firebase Cloud Messaging (SCRUM-82).

`get_push_sender()` returns a sender for the current settings: Firebase when FIREBASE_CREDENTIALS holds a
service-account JSON, otherwise a dev sender that only writes the push to the log (so a laptop or the tests
never need Firebase). Senders return the tokens Firebase says are dead, so the caller can delete them.
"""

import json
import logging
from dataclasses import dataclass, field
from functools import lru_cache
from typing import Protocol

from app.config import get_settings

logger = logging.getLogger(__name__)

MOMENT_TITLE = "Your IBA Moment is open!"
MOMENT_BODY = "You have 2 minutes to post what you're up to. Tap to open the camera."


@dataclass(frozen=True)
class PushMessage:
    title: str
    body: str
    data: dict[str, str] = field(default_factory=dict)  # FCM data values must be strings


class PushSender(Protocol):
    def send(self, tokens: list[str], message: PushMessage) -> list[str]:
        """Send to every token; return the ones that are no longer valid."""


class LogPushSender:
    """Dev mode: no Firebase configured, so just log what would have been sent."""

    def send(self, tokens: list[str], message: PushMessage) -> list[str]:
        # print, like the dev OTP: shows in the uvicorn window and in Render's logs without logging setup
        print(f"[DEV PUSH] {message.title} -> {len(tokens)} device(s) {message.data}", flush=True)
        return []


class FirebasePushSender:
    def __init__(self, credentials_json: str) -> None:
        import firebase_admin
        from firebase_admin import credentials

        info = json.loads(credentials_json)
        self._app = firebase_admin.initialize_app(credentials.Certificate(info), name="iniba-push")

    def send(self, tokens: list[str], message: PushMessage) -> list[str]:
        from firebase_admin import exceptions, messaging

        dead: list[str] = []
        for token in tokens:
            msg = messaging.Message(
                token=token,
                notification=messaging.Notification(title=message.title, body=message.body),
                data=message.data,
                # High priority so the phone shows it straight away, even in battery saver.
                android=messaging.AndroidConfig(priority="high", ttl=120),
                apns=messaging.APNSConfig(headers={"apns-priority": "10"}),
            )
            try:
                messaging.send(msg, app=self._app)
            except (messaging.UnregisteredError, messaging.SenderIdMismatchError):
                dead.append(token)  # app uninstalled, or the token belongs to another Firebase project
            except exceptions.InvalidArgumentError:
                dead.append(token)  # malformed token
            except exceptions.FirebaseError as exc:
                # Never log the whole token: it is enough to address the phone.
                logger.warning("Push to %s... failed: %s", token[:10], exc)
        return dead


@lru_cache
def get_push_sender() -> PushSender:
    credentials_json = get_settings().firebase_credentials.strip()
    if not credentials_json:
        return LogPushSender()
    try:
        return FirebasePushSender(credentials_json)
    except Exception:  # a bad secret must not take the API down; log without echoing it
        logger.exception("FIREBASE_CREDENTIALS is set but could not be loaded; pushes are only logged")
        return LogPushSender()


def moment_message(closes_at_iso: str) -> PushMessage:
    return PushMessage(MOMENT_TITLE, MOMENT_BODY, {"type": "iba_moment", "closesAt": closes_at_iso})
