# End-to-end tests (SCRUM-56)

Automated tests that run the **real app** on an Android emulator/phone or an iOS simulator/iPhone, talking to a
**real backend and database**, through the four critical flows:

| # | Flow | Checks | Test Strategy cases |
|---|------|--------|---------------------|
| 1 | Sign up with OTP | sign up → 6-digit OTP → profile setup → home; session survives a restart | AUTH-01, AUTH-09, PROF-12, AUTH-20 |
| 2 | Post an IBA Moment | Moment open → both photos → caption + zone → posted → on the feed after a restart | CONT-03, CONT-07, CONT-14, CONT-01 |
| 3 | Filter the feed | zone filter shows only that zone; zone + batch with no match shows the empty message; Clear filters | FILT-01, FILT-02, FILT-03 |
| 4 | Edit profile | change bio → saved → still there after a restart | PROF-01, PROF-13, NF-05 |
| 5 | Smoke suite (6.2) | text post, search a student and open the profile, log out, cold start stays logged out | CONT-13, SRCH-01, AUTH-22, AUTH-21 |

Tests 1–5 together are the Test Strategy's smoke suite (6.2), so running them on Android 8.0 and iOS is NF-01.
The tool is the one the Test Strategy chose (2.4): Flutter's `integration_test`.

Code: `mobile/integration_test/` (tests), `backend/scripts/e2e_server.py` (test backend).
The `flutter test` unit/widget tests in `mobile/test/` still use fakes; these don't.

## What is real and what is replaced

Real: every screen, the router, secure storage, HTTP, the FastAPI backend, the database, image upload.
Replaced, because a test cannot tap the phone's own (non-Flutter) screens:

- the **system camera app** returns a generated JPEG,
- the **camera permission prompt** answers "Allow",
- **push notifications** are off.

The backend runs with `DEV_FIXED_OTP`, so every OTP is `123456` and the test can type it. Real email delivery is
covered by the backend tests (`test_otp.py`). `DEV_FIXED_OTP` is ignored when `ENVIRONMENT=production`, and the
production server refuses to start while it is set.

## Run it on your laptop (Windows / macOS / Linux)

You need two terminals.

**Terminal 1: test backend** (from `backend/`, with your venv active)

```
python -m scripts.e2e_server
```

Wait for `E2E backend ready`. It uses its own database file `backend/e2e.db` (deleted and re-created on every
start; your normal `iniba_dev.db` and the shared database are not touched), seeds the sample students, and opens
today's IBA Moment for them. **Restart it before every test run**: each sample student can post only one Moment a day.

**Terminal 2: the tests** (from `mobile/`)

1. Start an Android emulator (Android Studio → Device Manager → ▶). For Android 8.0 pick a device with
   **API 26** ("Oreo"). Check it shows up: `flutter devices`.
2. Run:

```
flutter test integration_test --dart-define=API_BASE_URL=http://10.0.2.2:8000
```

`10.0.2.2` is how the Android emulator reaches your laptop. Other targets:

| Target | API_BASE_URL |
|--------|--------------|
| Android emulator | `http://10.0.2.2:8000` |
| iOS simulator (Mac only) | `http://127.0.0.1:8000` |
| Real phone on the same Wi-Fi | `http://<your laptop's IP>:8000` (Windows: `ipconfig` → IPv4 Address) |

With several devices connected, add `-d <device id>` from `flutter devices`.
It takes a few minutes: the app is built and installed first. You should see `All tests passed!`.

## In GitHub Actions

`.github/workflows/e2e.yml` runs the same tests on an **Android 8.0 (API 26) emulator** after every merge to `main`,
on PRs that change the end-to-end tests, and on demand (GitHub → Actions → "E2E (Android)" → Run workflow).

**iOS is not in CI.** On GitHub's macOS runners the app built, installed and launched on the iPhone simulator, but
`flutter test` never connected to it ("Waiting for VM Service port") and timed out, so no test ran. Until that is
solved, run the tests on an iOS simulator by hand on a Mac (`API_BASE_URL=http://127.0.0.1:8000`, see above);
device testing on iOS is manual in the Test Strategy anyway (2.3, NF-01).

## Known limits

- **iOS 13/14 can't be tested, or supported, right now.** Deliverable 3 (6.2.4) says iOS 13+, but the app's
  minimum is iOS 15.0 because `firebase_messaging` (push, SCRUM-82) uses Firebase's iOS SDK, which requires
  iOS 15. The team needs to choose: update the docs to iOS 15+, or drop Firebase push on iOS.
- **Camera order.** Deliverable 3 (use case 4.4.2) and CONT-07 say back camera, then front. The app takes the front
  photo first. The test takes both photos and doesn't depend on the order, so it keeps passing either way;
  the order itself still needs fixing in the capture screen (SCRUM-44).
- Real camera capture, push arrival and receiving the OTP email stay manual checks on physical devices, as the
  Test Strategy says (2.4, CONT-04, CONT-07).
- The tests start from a fixed set of sample data. Run them against `e2e_server`, never the shared/hosted backend.
