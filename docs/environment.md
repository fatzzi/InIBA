# Environment setup

## Prerequisites

- Git, Python 3.12+, Docker Desktop (for local Postgres), Flutter stable (Dart SDK ^3.13).

## Backend

```bash
cd backend
python -m venv .venv
.venv\Scripts\activate          # macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env            # then edit JWT_SECRET
```

Start the database and apply migrations:

```bash
docker compose up -d db         # from the repo root
cd backend
alembic upgrade head
$env:SEED_PASSWORD = "choose-a-dev-password" #12345
python -m scripts.seed
uvicorn app.main:app --reload
```

Open http://localhost:8000/health (returns `{"status":"ok"}`) and http://localhost:8000/docs.

The seed (SCRUM-18) adds the campus zones and societies, and with `SEED_PASSWORD` set, an admin plus 8 sample
students across batches, departments and societies, each with a few zone-tagged text posts. Every sample account
(e.g. `sara.a@khi.iba.edu.pk`, `admin@khi.iba.edu.pk`) logs in with `SEED_PASSWORD`. Re-running it adds nothing.

Without Docker, leave `DATABASE_URL` unset and the app falls back to a local SQLite file (`iniba_dev.db`), which is fine for day-to-day work. Postgres is the target for hosting.

Run the tests: `pytest -q` (uses in-memory SQLite, needs no database).

## Shared database and public API (SCRUM-76)

Running the steps above gives each developer a **private** sandbox: their own database and `backend/media/`
folder. The real app works differently: every user's phone talks to **one hosted backend**, which reads and
writes one shared database and one image bucket. A post uploaded by anyone is in everyone's `GET /feed` on
their next refresh.

```
 every user's app ──HTTPS──> iniba-api (Render) ──> Supabase Postgres  (users, posts, profiles, reactions)
                                                └──> Supabase Storage  "media" bucket (photos, public URLs)
```

Users never get any keys: the database URL and storage key exist only in the Render dashboard.

### One-time setup (one person)

1. **Database + images:** create a free project at supabase.com (region near Karachi, e.g. Mumbai). Save the
   database password. Storage > New bucket > `media`, tick **Public bucket**.
2. **Email:** pick an SMTP sender for OTP emails (a Gmail account with an App Password, or Brevo's free relay).
3. **API:** on render.com, New > Blueprint > this repo. `render.yaml` creates `iniba-api`; fill in the values it
   asks for (`DATABASE_URL` = Supabase > Connect > **Session pooler** URI with `postgresql://` changed to
   `postgresql+psycopg://`, the Supabase URL and `service_role` key, the SMTP details). `JWT_SECRET` is generated.
4. Deploy. The container runs `alembic upgrade head` on every start, so the schema is created and kept current.
   Check `https://<your-service>.onrender.com/health`.
5. Seed data: the container runs `python -m scripts.seed` on every start (after the migrations), so the shared
   database always has the campus zones and societies. For the demo accounts and posts too, add a long random
   `SEED_PASSWORD` in Render > Environment and redeploy; the sample accounts all log in with it, so keep it private.
   A failed seed is logged and the API starts anyway.

With `ENVIRONMENT=production` the API **refuses to start** if the JWT secret is weak, the database is SQLite,
images would go to the container's disk (wiped on every redeploy), or SMTP is missing; the log names the problem.

### Pointing the app at it

```bash
flutter run --dart-define=API_BASE_URL=https://<your-service>.onrender.com
flutter build apk --release --dart-define=API_BASE_URL=https://<your-service>.onrender.com
```

Share the APK (or later publish it); anyone with an `@khi.iba.edu.pk` email can sign up and sees the same feed.

### Rules

- Develop against your local Docker database. Point a laptop at the real `DATABASE_URL` only to debug live data,
  and never run `alembic downgrade` against it.
- New migrations reach production by merging to `main`: Render redeploys and migrates automatically.
- Render's free plan sleeps after ~15 min idle, so the first request afterwards takes ~30-50 s. Upgrade the plan
  before a public launch or the demo.
- Supabase's free plan pauses a project after a week with no activity; open the dashboard to resume it.

## IBA Moment push notifications (SCRUM-82)

When a student's own IBA Moment window opens, the API pushes "Your IBA Moment is open!" to their phone through
Firebase Cloud Messaging; tapping it opens the 2-minute capture. Without Firebase everything still works: the API
prints `[DEV PUSH] ...` instead of sending, and the app just doesn't register for pushes.

### One-time setup (one person)

1. **Firebase project:** console.firebase.google.com > Add project (Analytics not needed). Then **Add app > Android**
   with package name `pk.edu.iba.iniba`. Skip the "download google-services.json" and SDK steps.
2. **App settings:** Project settings > General > Your apps > the Android app. Create `mobile/firebase.json`
   (ignored by git) with:
   ```json
   {
     "FIREBASE_API_KEY": "<Web API key / current_key>",
     "FIREBASE_APP_ID": "<App ID, 1:...:android:...>",
     "FIREBASE_SENDER_ID": "<Project number / Sender ID>",
     "FIREBASE_PROJECT_ID": "<Project ID>"
   }
   ```
   Build with it: `flutter build apk --release --dart-define=API_BASE_URL=https://iniba-api.onrender.com --dart-define-from-file=firebase.json`
   (same for `flutter run`).
3. **Server key:** Project settings > Service accounts > **Generate new private key**. This JSON file is a secret:
   never commit it. In Render > iniba-api > Environment add `FIREBASE_CREDENTIALS` and paste the whole file's
   contents as the value. For a laptop, put it in `backend/.env` on one line.
4. **Keep the API awake:** the push checker runs inside the API every 30 s, but Render's free plan sleeps after
   15 min with no requests. Add a free uptime monitor (e.g. UptimeRobot, HTTP, every 5 minutes) on
   `https://iniba-api.onrender.com/health`.

### Testing it

Log in on the phone (it asks to allow notifications), then open your own window now:
`python -m scripts.open_moment you@khi.iba.edu.pk` (from `backend/`, with `.env` pointing at the database the API
uses). The push arrives within 30 s; tap it to open the capture. Logging out removes the phone, so it gets no more
pushes. Only use `--all` on a local database: on the shared one it pushes every student's phone.

## Mobile

```bash
cd mobile
flutter pub get
flutter run
```

## Hosting (free tier)

| Part | Service | Notes |
|---|---|---|
| API | Render (`render.yaml`) | Deploys `backend/Dockerfile`. It runs `alembic upgrade head` on start. |
| Database | Supabase Postgres | Set `DATABASE_URL` to the Session pooler URI with `postgresql+psycopg://` |
| Images | Supabase Storage | `IMAGE_STORE=supabase`, public bucket `media` |

All secrets are service environment variables (see "Shared database and public API" above). Never commit them.
