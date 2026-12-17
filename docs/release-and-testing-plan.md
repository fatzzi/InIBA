# InIBA release and testing plan (SCRUM-59)

This plan covers the three parts of SCRUM-59: a bug bash where everyone tests someone else's features, a release build that points at the live server, and a rehearsed 7 minute walkthrough of the app that we can reuse whenever we show InIBA.

## Bug bash

Everyone runs the test cases from docs/test-cases.md (SCRUM-54) on features they did not build, so fresh eyes find what the builder would miss. The split follows who is assigned each story on Jira.

| Tester | Tests the work of | Test cases | Count |
| --- | --- | --- | --- |
| Nawail | Fatima (profile, timeline, posts, feed, Moment window, reactions, comments, feed lock) plus Zunaira's session and logout screens | TC-PROF-01 to 10, TC-MOM-02, 05, 06, 09 to 13, TC-AUTH-15 to 17 | 21 |
| Fatima | Oliya (OTP email and verify, JWT checks, search API, image moderation, admin queue and decisions) | TC-AUTH-05 to 10, TC-SRCH-01 to 04, TC-MOD-01, 02, 06 to 08, TC-SEC-01 to 04 | 19 |
| Oliya | Zunaira (sign up and login screens, profile setup, highlights, Spotted at, composer, report, admin page, empty states, FAQ and feedback) | TC-AUTH-01 to 03, 11 to 14, TC-PROF-11 to 13, TC-MOM-07, 08, TC-MOD-03 to 05, 09, TC-SRCH-07, TC-SET-01 to 03 | 20 |
| Zunaira | Nawail (register API, search screen, cameras, real push, hosting, photo storage) plus Fatima's filters | TC-AUTH-04, TC-SRCH-05, 06, 08 to 11, TC-MOM-01, 03, 04, 14, TC-SEC-05, 06 | 13 |

Zunaira's list is shorter because she also re-runs the automated end-to-end suite (SCRUM-56) on the release build. Together the four lists cover all 73 cases once.

### How to log a bug

1. Check the board first so the same bug isn't logged twice.
2. Create a Jira Bug in the InIBA project and link it to SCRUM-59.
3. Title it with the case ID and what broke, for example "TC-MOM-11: clap count doesn't go down after removing reaction".
4. Add the phone model, Android or iOS version, the account used, the steps, what happened and a screenshot or screen recording.
5. Pick a severity: Blocker (breaks a step in the walkthrough script or crashes the app), Major (a feature is wrong but the walkthrough can go around it), Minor (looks or wording).

### How bugs are triaged

- A 15 minute call each evening of the bug bash goes through every new bug.
- Blockers go to the person who built that feature and get fixed first. Nobody merges anything else until the Blockers are cleared.
- Majors get fixed if there is time before the code freeze. Otherwise they go on a "known issues" list so the walkthrough avoids them.
- Minors wait until after the release unless the fix is a one-liner.
- A bug is closed only after the tester re-runs the same test case on a new build and it passes.

### Order of work

1. Day 1: merge the last open stories (see the release checklist), deploy the server and install the test build on everyone's phone.
2. Days 1 and 2: run your assigned cases and log bugs as you go.
3. Day 3: fix Blockers and Majors, retest, then freeze main. After the freeze, only Blocker fixes go in.

## Release build checklist

The biggest catches right now are that the live server is a few merges behind main, and an APK built without the right settings points at the emulator address instead of the live server. Both are quick to fix. Everything below comes from this repo and the iniba-api service on Render as of 15 Dec 2026.

### 1. Finish or park open stories

- [x] SCRUM-48 feed lock (Fatima): approved and merged in PR #49.
- [x] SCRUM-52 admin ignore and remove (Oliya): already on main (POST /admin/reports/{id}/decision, tested in test_admin.py).
- [x] SCRUM-81 Help & FAQ and Send feedback (Zunaira): merged in PR #54.
- [x] SCRUM-20 Brevo OTP email: the fix in PR #52 is merged and deployed, and sign up sends the OTP email on the live server.
- [ ] SCRUM-49 image moderation (Oliya, In Progress): decide as a team whether it makes the release or gets cut and noted in SCRUM-58's docs.
- [ ] SCRUM-57 security checks (Oliya, In Progress): run TC-SEC-01 to 06 even if no code changes.
- [ ] Freeze main once these are merged or parked.

### 2. Server (iniba-api on Render)

- [ ] Deploy the latest main. The live deploy is PR #52 (Brevo fix) from 12 Dec. Merged since then: #49 (feed lock), #53 (docs), #54 (Help & FAQ and feedback, database change 0008) and #55 (campus calendar, database change 0009). #57 (comment toggle) will add database change 0010 when it merges. Auto-deploy doesn't always run, so someone with access to the Render workspace should start a manual deploy of main, which applies the database changes in order on startup.
- [ ] Check the environment variables in the Render dashboard: BREVO_API_KEY and SMTP_FROM_EMAIL (a sender verified in Brevo) for OTP emails, FIREBASE_CREDENTIALS for pushes, SUPABASE_URL and SUPABASE_SERVICE_KEY for photos, and SEED_PASSWORD for the sample accounts. DEV_FIXED_OTP must not be set, or the server refuses to start in production.
- [ ] BREVO_API_KEY must be an API key (starts with xkeysib-), not an SMTP key (xsmtpsib-), from the same Brevo account where SMTP_FROM_EMAIL is a verified sender.
- [ ] In Brevo, under Security, Authorized IPs, either turn off IP blocking for API keys or add Render's outbound IPs. Otherwise sign up fails with 503 and the Render logs show "unrecognised IP address".
- [ ] Add BREVO_API_KEY to render.yaml. The file still lists only the SMTP settings, but the code now prefers the Brevo HTTP API.
- [ ] After the deploy, open https://iniba-api.onrender.com/health and confirm it returns 200, then skim the deploy logs for errors.
- [ ] The service is on Render's free plan, which goes to sleep when nobody uses it. Open /health about 5 minutes before showing the app so the first request isn't slow.

### 3. Android release APK

- [ ] Use Flutter 3.47.5, the version CI is pinned to.
- [ ] Get mobile/firebase.json from whoever set up Firebase. It is gitignored, and without it the app runs fine but gets no push notifications.
- [ ] Bump the version in mobile/pubspec.yaml (it is 1.0.0+1 now) each time a new build goes out, so testers can tell builds apart.
- [ ] From the mobile folder, build with: flutter build apk --release --dart-define=API_BASE_URL=https://iniba-api.onrender.com --dart-define-from-file=firebase.json
- [ ] Don't skip the API_BASE_URL part. Without it the app talks to 10.0.2.2:8000, which only works on an emulator.
- [ ] The release build is signed with the debug key for now. That is fine for installing the APK on our own phones, but it can't go on the Play Store.
- [ ] Install the APK on every test phone and run the smoke check: log in, open the feed, post a text post, search a student, open your profile, log out.

### 4. iOS build

- [ ] Needs a Mac with Xcode. Add the PERMISSION_CAMERA line to ios/Podfile as mobile/README.md explains, or the camera permission won't work.
- [ ] The Xcode project targets iOS 15.0, so the test iPhone must be on iOS 15 or newer.
- [ ] Push needs APNs set up for iOS, which hasn't been done. Show the push notification on Android.

## Walkthrough rehearsal plan

The walkthrough follows one student through a full day on InIBA in about 7 minutes, and each of us presents the part we built. Use it for any time we show the app, such as final grading.

### Setup

- **Phones:** one Android phone as the main phone, mirrored to the projector, and a second Android phone logged in as another student to show reactions and comments arriving.
- **Accounts:** a fresh IBA email for the live sign up, plus two seeded student accounts and the admin account already verified, in case the OTP email is slow.
- **Content:** the feed already has posts from the seeded students across Library, CED and AMAN Tower, and one post already reported twice for the moderation part.
- **IBA Moment timing:** each student's window is picked at random between MOMENT_EARLIEST and MOMENT_LATEST (9 am to 9 pm Karachi time by default) the first time they use the app that day. To make the push land during the walkthrough, the team could narrow those two settings on Render to that time slot for that day only, and keep the walkthrough account off the app until the slot. This changes the live server for everyone, so agree on it first and try it in rehearsal 2.
- **Backups:** a screen recording of the full walkthrough running on the live build, a phone hotspot in case campus Wi-Fi is slow, and the APK on a USB drive.

### Walkthrough script

| Time | What we show | Who | Test cases it relies on |
| --- | --- | --- | --- |
| 0:00 | The idea: an IBA-only BeReal, one random 2-minute IBA Moment a day, so everyone shares real campus life | Nawail | None |
| 0:30 | Sign up with an @khi.iba.edu.pk email, show the non-IBA email error, enter the OTP from the inbox, fill profile setup | Zunaira | TC-AUTH-01, 02, 05, 06, 11 |
| 1:45 | The IBA Moment push arrives, tap it, take the front and back photos inside the countdown, add a caption and the Library zone, post | Nawail | TC-MOM-01, 04, 07 |
| 3:00 | The feed unlocks after posting, react with fire, add a comment, and show it arriving on the second phone | Fatima | TC-MOM-10 to 13 |
| 4:00 | Filter the feed to Library plus our batch, remove a chip, then search a classmate by name and open their profile | Oliya | TC-SRCH-01, 05, 08 to 10 |
| 4:45 | Your own profile: streak, your own tags and the ✨ auto tags, the daily timeline, and a quick bio and mood edit | Fatima | TC-PROF-01, 03, 09, 10 |
| 5:45 | Safety: report a post, then on the admin review page remove the reported post and show it gone from the feed | Oliya | TC-MOD-03, 08, 09 |
| 6:30 | How it's built and tested: Flutter, FastAPI on Render, Supabase, backend tests in CI and end-to-end tests on Android | Zunaira | None |
| 7:00 | Questions | Everyone | None |

### Rehearsals

1. **Rehearsal 1 (three days before):** a full run on the release build with a timer. Write down every stumble and anything over its time slot.
2. **Rehearsal 2 (two days before):** run again with the IBA Moment timing set up as above, and record it. This recording is the backup video.
3. **Rehearsal 3 (the day before):** a final run in the room if possible, on the projector, with the hotspot. Practise switching to the backup video in under 10 seconds.

### If something goes wrong live

- **OTP email is slow:** log in with the already verified account and keep going.
- **Push doesn't arrive:** play the capture part from the backup video, then go back to the live phone for the feed.
- **Server is slow or down:** switch to the backup video at the same point in the script.
- **A known Major bug:** the script already avoids it. Never improvise around a bug that isn't on the known issues list.
