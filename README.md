# InIBA

An IBA-exclusive, BeReal-inspired mobile app that gives verified students one place for low-pressure social content and campus updates.

The app is a Flutter client (`mobile/`) talking to a FastAPI backend (`backend/`) over a JSON REST API. The public backend runs on Render with a Supabase PostgreSQL database and Supabase Storage for photos.

## Features

- **Sign up and log in:** `@khi.iba.edu.pk` email only, a 6-digit OTP by email, JWT sessions, log out on every device.
- **IBA Moment:** each student gets one random 2-minute window a day, announced by a push notification. They take a front and a back photo inside the countdown, add a caption and an optional campus zone, and post. Text posts work at any time.
- **Feed:** newest first, locked until you have posted something today. It can be filtered by zone, department, society and batch, and has emoji reactions, comments (which the author can turn off), reports and a campus heat map.
- **Profiles:** photo, bio, mood sticker, societies, your own tags plus automatic tags, streak, a daily timeline, "Frequently found" zones and "Spotted at".
- **Search:** find students by name or batch.
- **Campus calendar:** upcoming events, filterable by society.
- **Help & FAQ and feedback:** both in Settings.
- **Moderation:** post and profile photos are screened automatically for explicit or violent content. Students report posts and profiles, and admins decide on reports and manage campus events on a web review page.

## Download the app

To install the app, you need an Android phone (Android 8.0+) or an Android emulator.

1. Open [Releases](https://github.com/fatzzi/InIBA/releases) and download the `.apk` file from the latest release.
2. Open the file on your phone, or drag it onto the running emulator, and allow the install when Android asks.

The release APK uses the hosted API, so you don't need to run the backend yourself. To build the app from source instead, see the sections below.

## Repo layout

| Path | What |
|---|---|
| `mobile/` | Flutter app (Android 8.0+, iOS 15+) |
| `backend/` | FastAPI + SQLAlchemy 2.0 + Alembic API, with its tests in `backend/tests/` |
| `docs/` | API doc, use-case view, ERD, class model, test strategy, environment guide, wireframes |
| `docker-compose.yml` | Optional local PostgreSQL |
| `render.yaml` | Render blueprint for the hosted API |
| `.github/` | CI workflow, PR template and branch rules |

## Prerequisites

| Tool | Version | Needed for |
|---|---|---|
| Git | any | cloning |
| Python | 3.12 | the backend |
| Flutter | 3.47.5, stable channel (Dart 3.13), the version CI uses | the app |
| Android Studio with an emulator, or an Android phone | Android 8.0+ | running the app on Android |
| Xcode on a Mac | iOS 15+ | running the app on iPhone (optional) |
| Docker Desktop | any | only if you want PostgreSQL locally (optional) |

Check Flutter with `flutter doctor`.

The commands below are for PowerShell on Windows. On macOS or Linux, use `source .venv/bin/activate` instead of `.venv\Scripts\activate`, `cp` instead of `copy`, and `export NAME=value` instead of `$env:NAME = "value"`.

## 1. Run the backend

From the repo root:

```powershell
cd backend
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
copy .env.example .env
```

Edit `backend/.env`:

- **`JWT_SECRET`:** set it to a long random value. Generate one with `python -c "import secrets; print(secrets.token_urlsafe(48))"`.
- **`DATABASE_URL`:** choose a database.
  - **SQLite (simplest):** delete or comment out the `DATABASE_URL` line. The backend then uses a local file, `backend/iniba_dev.db`.
  - **PostgreSQL:** keep the line as it is and start the database from the repo root with `docker compose up -d db`.
- **Email and push:** leave `BREVO_API_KEY`, `SMTP_HOST` and `FIREBASE_CREDENTIALS` empty for local work. OTP codes and push messages are then printed in the backend's terminal instead of being sent.

Create the tables, add sample data and start the server:

```powershell
alembic upgrade head
$env:SEED_PASSWORD = "choose-a-dev-password"
python -m scripts.seed
uvicorn app.main:app --reload
```

- http://localhost:8000/health returns `{"status":"ok"}`.
- http://localhost:8000/docs is the interactive API reference, generated from the code.
- http://localhost:8000/admin/review is the admin page for reports and campus events. Log in as `admin@khi.iba.edu.pk`.

The seed adds the campus zones and societies. Because `SEED_PASSWORD` is set, it also adds an admin and 8 sample students with posts (for example `sara.a@khi.iba.edu.pk`). Every sample account logs in with `SEED_PASSWORD`. Running the seed again adds nothing new.

To use the app from a real phone on the same Wi-Fi, start the server with `uvicorn app.main:app --reload --host 0.0.0.0`. Then use your PC's local IP address in `API_BASE_URL` (next section).

## 2. Run the app

In a second terminal:

```powershell
cd mobile
flutter pub get
flutter run
```

`flutter run` asks which device to use when more than one is connected (add `-d <device>` to skip the question).

Where the app finds the backend:

| Running on | Command |
|---|---|
| Android emulator, local backend | `flutter run`. The default address, `http://10.0.2.2:8000`, is your PC as seen from the emulator. |
| Chrome or Windows desktop, local backend | `flutter run --dart-define=API_BASE_URL=http://localhost:8000` |
| Real phone, local backend | `flutter run --dart-define=API_BASE_URL=http://<your PC's IP>:8000` |
| Any device, hosted backend | `flutter run --dart-define=API_BASE_URL=https://iniba-api.onrender.com` |
| No backend at all | `flutter run --dart-define=FAKE_DATA=true` uses built-in sample data |

When you sign up against a local backend, the OTP is printed in the backend's terminal. You can also log in straight away with a seeded account.

## 3. Build a release

Android APK, pointing at the hosted backend:

```powershell
cd mobile
flutter build apk --release --dart-define=API_BASE_URL=https://iniba-api.onrender.com
```

The file is written to `mobile/build/app/outputs/flutter-apk/app-release.apk`. To include push notifications, add `--dart-define-from-file=firebase.json` (see [`docs/environment.md`](docs/environment.md), "IBA Moment push notifications").

On a Mac, `flutter build ios --release --dart-define=API_BASE_URL=https://iniba-api.onrender.com` builds the iOS app. To install it on a phone, open `mobile/ios/Runner.xcworkspace` in Xcode and sign it with your team.

The backend has no build step: it runs from source. For hosting, `backend/Dockerfile` builds an image that runs the migrations, seeds the zones and societies, and starts the API. `render.yaml` deploys that image on Render. The deployment steps and environment variables are in [`docs/environment.md`](docs/environment.md).

## 4. Run the tests

Backend (uses an in-memory SQLite database, so no database setup is needed):

```powershell
cd backend
.venv\Scripts\activate
pytest -q
```

App (unit and widget tests with fake data, then the static checks CI runs):

```powershell
cd mobile
flutter test
flutter analyze --no-fatal-infos
```

The end-to-end tests run the real app against a real test backend on an emulator or phone. Steps: [`docs/e2e-tests.md`](docs/e2e-tests.md).

CI (`.github/workflows/ci.yml`) runs the backend tests, the Alembic migrations, `flutter analyze` and `flutter test` on every pull request.

## Documentation

- [`docs/api-doc.pdf`](docs/api-doc.pdf) ([source](docs/api-doc.md)): REST API reference, matching the backend on `main`.
- [`docs/use-case-view.pdf`](docs/use-case-view.pdf): actors, use-case diagram and descriptions, class diagram.
- [`docs/erd.md`](docs/erd.md): entity relationship diagram, matching the Alembic migrations.
- [`docs/test-strategy.pdf`](docs/test-strategy.pdf): test approach, environments and risks.
- [`docs/environment.md`](docs/environment.md): full setup, hosting, push notifications.
- [`docs/e2e-tests.md`](docs/e2e-tests.md): end-to-end tests.
- [`docs/class-model.md`](docs/class-model.md), [`docs/tech-stack.md`](docs/tech-stack.md), [`docs/project-proposal.docx`](docs/project-proposal.docx).
- [`docs/wireframes/`](docs/wireframes/): wireframes.
- [`CONTRIBUTING.md`](CONTRIBUTING.md): branches, pull requests and review rules.

## Tech stack

| Layer | Choice |
|---|---|
| App | Flutter (one codebase for Android and iOS), Riverpod, go_router |
| Backend | Python 3.12, FastAPI |
| Database | PostgreSQL (Supabase) when hosted; SQLite for local work and tests |
| ORM and migrations | SQLAlchemy 2.0, Alembic |
| Auth | bcrypt password hashing, JWT (PyJWT), IBA email domain check and OTP |
| Photos | Supabase Storage when hosted; `backend/media/` locally |
| Email and push | Brevo for OTP email, Firebase Cloud Messaging for the IBA Moment push |
| Hosting and CI | Render (Docker), GitHub Actions |

## Project management

Work is tracked in Jira (project SCRUM), one story per branch and pull request. The course milestones were Sprint Zero (due 8 Nov), Sprint 1 and the interim review (19 Nov), Sprints 2 to 5, the final presentation and demo, and the final submission (20 Dec).

## Team

Markzingerburger: Oliya Sirhindi, Nawail Khan, Zunaira Faheem, Fatima Kaleem
