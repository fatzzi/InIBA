from fastapi import Depends, FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.config import get_settings
from app.routers import admin  # SCRUM-53
from app.db import get_db
from app.errors import install_error_handlers
from app.routers import auth, feed, highlights, moments, posts, profile, notifications 

from app.routers import auth, feed, highlights, locations, moments, posts, profile
from app.storage import MEDIA_ROOT, MEDIA_URL
from app.routers import spotted  # SCRUM-38
from app.routers import comments  # SCRUM-47
from app.routers import reactions  # SCRUM-46
from app.routers import reports  # SCRUM-50
from app.routers import notifications  # SCRUM-82
from app.routers import students  # SCRUM-27
from app.routers import support  # SCRUM-81
from app.routers import events  # SCRUM-85
from app.scheduler import lifespan  # SCRUM-82: IBA Moment push checker

_settings = get_settings()
if problems := _settings.production_problems():
    raise RuntimeError("Refusing to start in production:\n- " + "\n- ".join(problems))

app = FastAPI(title="InIBA API", version="0.1.0", lifespan=lifespan)
install_error_handlers(app)
# Lets the Flutter app run in Chrome (flutter run -d chrome) call the API on localhost, plus any origins in
# CORS_ORIGINS (e.g. a hosted web build). The Android/iOS apps are not browsers and need no CORS entry.
app.add_middleware(
    CORSMiddleware,
    allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
    allow_origins=[o.strip() for o in _settings.cors_origins.split(",") if o.strip()],
    allow_methods=["*"],
    allow_headers=["*"],
)
app.include_router(auth.router)
app.include_router(spotted.router)  # SCRUM-38: GET/PUT /spotted-at
app.include_router(reports.router)  # SCRUM-50: POST /posts/{id}/report, /students/{id}/report
app.include_router(profile.router)
app.include_router(students.router)
app.include_router(posts.router)
app.include_router(reactions.router)  # SCRUM-46
app.include_router(comments.router)  # SCRUM-47
app.include_router(feed.router)
app.include_router(moments.router)
app.include_router(notifications.router)
app.include_router(highlights.router)
app.include_router(locations.router)
app.include_router(admin.router)  # SCRUM-53: /admin/reports, /admin/reports/{id}/decision, /admin/review
app.include_router(notifications.router)  # SCRUM-82: POST/DELETE /notifications/device-token
app.include_router(students.router)  # SCRUM-27: GET /students/search
app.include_router(support.router)  # SCRUM-81: GET /support/faq, POST /feedback
app.include_router(events.router)  # SCRUM-85: GET/POST /events, DELETE /events/{id}

# Local image storage (see app/storage.py). A cloud store will serve its own URLs instead.
MEDIA_ROOT.mkdir(parents=True, exist_ok=True)
app.mount(MEDIA_URL, StaticFiles(directory=MEDIA_ROOT), name="media")


@app.get("/health")
def health(db: Session = Depends(get_db)) -> dict[str, str]:
    """Liveness plus a database round-trip. Used by hosting health checks and CI."""
    db.execute(text("SELECT 1"))
    return {"status": "ok"}


# Feature routers are added per sprint (see docs/api-doc.pdf):
#   auth (E1), students/profile (E3, profile done), moments (E4, posts + feed done), search+filter (E2), admin (E5)
