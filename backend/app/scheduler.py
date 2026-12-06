"""Background checker for IBA Moment pushes (SCRUM-82).

Every MOMENT_PUSH_INTERVAL_SECONDS (default 30) the API looks for students whose own window just opened and
pushes them. It runs inside the API process, so the API must be awake: on Render's free plan, keep it awake
with an uptime monitor pinging /health every 5 minutes (see docs/environment.md).
"""

import asyncio
import contextlib
import logging
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.config import get_settings
from app.db import SessionLocal
from app.services.moments import notify_open_windows, utc_now
from app.services.push import get_push_sender

logger = logging.getLogger(__name__)


def check_once() -> int:
    with SessionLocal() as db:
        return notify_open_windows(db, utc_now(), get_push_sender())


async def _loop(interval: int) -> None:
    while True:
        try:
            sent = await asyncio.to_thread(check_once)
            if sent:
                print(f"IBA Moment push sent to {sent} student(s)", flush=True)
        except Exception:  # one bad round (e.g. the database blinked) must not stop the checker
            logger.exception("IBA Moment push check failed")
        await asyncio.sleep(interval)


@asynccontextmanager
async def lifespan(_: FastAPI) -> AsyncIterator[None]:
    interval = get_settings().moment_push_interval_seconds
    task = asyncio.create_task(_loop(interval)) if interval > 0 else None
    try:
        yield
    finally:
        if task:
            task.cancel()
            with contextlib.suppress(asyncio.CancelledError):
                await task
