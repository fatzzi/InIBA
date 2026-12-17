# InIBA test cases (SCRUM-54)

There are 73 manual test cases below, one for every feature on the InIBA Jira board, grouped the same way as the epics. Each case has an ID, the feature it checks, the objective, preconditions, steps and the expected result, so anyone on the team can run the whole app the same way every time.

## How to use these test cases

- **App under test:** the InIBA Flutter app (Android 8.0+ and iOS) talking to the live FastAPI server on Render (iniba-api) over HTTPS.
- **Test data:** the seeded database from SCRUM-18 (campus zones like Library, CED, AMAN Tower, Hostel and Sports Complex, sample students across batches, departments and societies, and one admin account).
- **Accounts needed:** two verified student accounts (called Student A and Student B below), one admin account, and one real @khi.iba.edu.pk inbox for the sign up and OTP cases.
- **Devices:** at least one Android phone (Android 8.0 or newer) and one iPhone. The Xcode project currently targets iOS 15.0, so use an iPhone on iOS 15 or newer even though the tickets say iOS 13+. Push notification cases run on Android first, since iOS needs APNs.
- **API checks:** error codes are checked through the app where they show up, and through the server's /docs page where they don't. Every error should come back in the standard {code, message} format.
- **ID format:** TC, then the area (AUTH, SRCH, PROF, MOM, MOD, SET, SEC), then a number. When a case fails, log the bug with the case ID so the fix can be retested with the same steps.

Cases for stories that are still In Progress on Jira (image moderation, SCRUM-49, and the security checks, SCRUM-57) are written against the ticket's acceptance criteria, so they can be run as soon as that work is merged. Everything else is already on main.

A few features work in the API but have no screen in the app yet: highlights and deleting a post. Those cases are marked **API only** and are run from the server's /docs page with the right student's token.

The Test Strategy (docs/test-strategy.pdf) already has planned cases with IDs like AUTH-01 and SRCH-01, written from the use-case view and API doc. These TC- cases are written from the Jira tickets and what was actually built, so they use a different prefix and can sit beside those without clashing.

## Sign up, OTP, login and logout

These 17 cases cover epic E1: signing up with an IBA email, OTP verification, profile setup, login, staying logged in and logging out.

| ID | Feature (ticket) | Objective | Preconditions | Steps | Expected result |
| --- | --- | --- | --- | --- | --- |
| TC-AUTH-01 | Sign up (SCRUM-24, SCRUM-19) | Check a student can sign up with a valid IBA email | App installed, email not registered yet | 1) Open the app and tap Sign Up. 2) Enter a new @khi.iba.edu.pk email. 3) Enter the same password twice. 4) Tap Sign Up. | Account is created as unverified and the app moves to the OTP screen. |
| TC-AUTH-02 | Non-IBA email (SCRUM-68, SCRUM-19) | Check only IBA emails are accepted | On the Sign Up screen | 1) Enter a gmail.com address. 2) Fill both password fields. 3) Tap Sign Up. 4) Send the same email to POST /auth/register from /docs. | The app blocks the form with an inline error. The API returns 400. |
| TC-AUTH-03 | Password mismatch (SCRUM-68) | Check mismatched passwords are caught | On the Sign Up screen | 1) Enter a valid IBA email. 2) Type two different passwords. 3) Tap Sign Up. | Inline error says the passwords don't match and nothing is sent to the server. |
| TC-AUTH-04 | Duplicate email (SCRUM-19) | Check the same email can't register twice | Student A's email is already registered | 1) Sign up again with Student A's email. | Server returns 409 and the app shows the error inline. |
| TC-AUTH-05 | OTP email (SCRUM-20) | Check the OTP reaches the student's inbox | TC-AUTH-01 just done | 1) Open the IBA inbox used for sign up. | An email with a 6-digit code arrives within a minute. |
| TC-AUTH-06 | Verify OTP (SCRUM-21, SCRUM-25) | Check the right code verifies the account | OTP email received | 1) Type the 6-digit code on the OTP screen. 2) Tap Verify. | Account is verified, a login token is saved and the app opens Profile Setup. |
| TC-AUTH-07 | Wrong OTP (SCRUM-21) | Check a wrong code is rejected | On the OTP screen | 1) Type a 6-digit code that is not the one emailed. 2) Tap Verify. | Server returns 400 with a message, the app shows it and the account stays unverified. |
| TC-AUTH-08 | Expired OTP (SCRUM-20, SCRUM-21) | Check an old code stops working | An OTP that is past its expiry time | 1) Enter the expired code. 2) Tap Verify. | Server returns 400 saying the code expired, and the app offers Resend. |
| TC-AUTH-09 | Resend OTP (SCRUM-25, SCRUM-20) | Check resend works and has a cooldown | On the OTP screen | 1) Tap Resend. 2) Try to tap Resend again straight away. 3) Use the newest code. | A new email arrives, Resend is disabled during the cooldown, and the newest code verifies. |
| TC-AUTH-10 | OTP rate limit (SCRUM-20) | Check OTP guessing is limited | On the OTP screen | 1) Enter wrong codes over and over until the limit. 2) Also tap Resend past its limit. | Server returns 429 and the app shows a "too many tries" message. |
| TC-AUTH-11 | Profile setup (SCRUM-72, SCRUM-77) | Check first-login profile details are saved | Just verified a new account | 1) Fill name, batch, department and societies. 2) Tap Continue. 3) Close and reopen the app. 4) Open Profile. | App goes to the Main Feed and the profile shows the saved details. Setup is not asked again. |
| TC-AUTH-12 | Log in (SCRUM-22) | Check a verified student can log in | Student A is verified and logged out | 1) Tap Log In. 2) Enter Student A's email and password. 3) Tap Log In. | App opens the Main Feed. |
| TC-AUTH-13 | Wrong password (SCRUM-22) | Check bad credentials are refused | Student A is logged out | 1) Enter Student A's email with a wrong password. 2) Tap Log In. | Server returns 401 and the app shows an error without saying which field was wrong. |
| TC-AUTH-14 | Unverified login (SCRUM-22) | Check unverified accounts can't log in | An account that signed up but never entered the OTP | 1) Log in with that account. | Login is refused and the app points the student back to OTP verification. |
| TC-AUTH-15 | Stay logged in (SCRUM-26, SCRUM-69) | Check the session survives an app restart | Student A logged in | 1) Fully close the app. 2) Open it again. | App goes straight to the Main Feed without the login screen. |
| TC-AUTH-16 | Expired session (SCRUM-26) | Check an expired token sends the student to login | A saved token older than 24 hours | 1) Open the app. | App opens the Welcome screen and asks the student to log in again. |
| TC-AUTH-17 | Log out (SCRUM-70) | Check logout ends the session on the device | Student A logged in | 1) Open Settings and tap Log Out. 2) Reopen the app. | App returns to Welcome and stays there after reopening, since the token was deleted. |

## Search and feed filters

These 11 cases cover epic E2: finding students and narrowing the feed with stacked filters.

| ID | Feature (ticket) | Objective | Preconditions | Steps | Expected result |
| --- | --- | --- | --- | --- | --- |
| TC-SRCH-01 | Search by name (SCRUM-27, SCRUM-79) | Check part of a name finds the right students | Logged in, seeded students exist | 1) Open Search. 2) Type part of a seeded student's first name in any case, for example "hamza" or "HAM". | Every verified student with that name part is listed with avatar, name and batch. |
| TC-SRCH-02 | Search by batch (SCRUM-27) | Check a batch query returns that batch | Logged in | 1) Open Search. 2) Type a batch year such as "2026". | Only students from that batch are listed. |
| TC-SRCH-03 | Department is not searched (SCRUM-79) | Check search only matches a name or a batch | Logged in | 1) Open Search. 2) Type a seeded department name, for example "Computer Science". | Students are not listed just because of their department, only when their name or batch contains the text. With no such match, the friendly no-results message shows. |
| TC-SRCH-04 | Search privacy (SCRUM-27) | Check search never leaks emails or unverified users | An unverified test account exists | 1) Search for the unverified account's name. 2) Call GET /students/search from /docs and read the response. | The unverified account is not listed, and no result contains an email field. |
| TC-SRCH-05 | Open from results (SCRUM-28) | Check tapping a result opens that profile | Search results on screen | 1) Tap any student in the list. | That student's profile opens. |
| TC-SRCH-06 | Empty query (SCRUM-79) | Check an empty search is handled | On the Search screen | 1) Clear the bar and submit. | The app shows nothing or a hint and does not crash. The API returns 400 or an empty list, as written in the API doc. |
| TC-SRCH-07 | No results (SCRUM-31) | Check the friendly empty message | On the Search screen | 1) Search for "zzzzqx". | A friendly message with a suggestion shows instead of a blank screen. |
| TC-SRCH-08 | Filter by zone (SCRUM-29, SCRUM-30) | Check one filter narrows the feed | Posts exist in several zones | 1) Open the filter sheet on the feed. 2) Pick Library. 3) Apply. | Only posts tagged Library are shown and a Library chip appears above the feed. |
| TC-SRCH-09 | Stacked filters (SCRUM-29) | Check filters combine with AND | Posts exist in Library from more than one batch | 1) Pick zone Library and your own batch. 2) Add a department and a society. 3) Apply. | Only posts that match every chosen filter are shown. |
| TC-SRCH-10 | Remove chips (SCRUM-30) | Check chips can be removed one by one or all at once | Two or more filters applied | 1) Tap the x on one chip. 2) Then tap Clear all. | The feed refreshes after each tap and ends up unfiltered. |
| TC-SRCH-11 | Filter with no matches (SCRUM-31) | Check the empty state on the feed | Logged in | 1) Pick a zone and society that have no posts together. 2) Apply. | A friendly empty message shows with a way to clear the filters. |

## Profile, timeline, highlights and Spotted at

These 13 cases cover epic E3. Profiles have two kinds of tags: up to 5 `tags` the student writes, and up to 3 read-only `autoTags` the server adds from the last 14 days of posts (SCRUM-35). TC-PROF-09 checks both. The app has no highlights screen yet, so TC-PROF-11 and 12 are API only.

| ID | Feature (ticket) | Objective | Preconditions | Steps | Expected result |
| --- | --- | --- | --- | --- | --- |
| TC-PROF-01 | Own profile (SCRUM-33) | Check your own profile shows everything | Student A logged in with a few posts | 1) Tap Profile in the bottom bar. | Circular photo, name, batch, department and society pills, bio, mood sticker, streak, tags and a post grid all show, plus an Edit button. |
| TC-PROF-02 | Other profile (SCRUM-32, SCRUM-33) | Check another student's profile is read-only and private | Student A logged in | 1) Search for Student B and open the profile. 2) Call GET /profile/{B's id} from /docs. | No Edit button shows. Neither the screen nor the API response shows B's email. |
| TC-PROF-03 | Edit bio and mood (SCRUM-34) | Check edits save and show straight away | On Edit Profile | 1) Change the bio. 2) Pick a new mood sticker. 3) Tap Save. | The profile updates the moment Save is tapped and the change is still there after a refresh. |
| TC-PROF-04 | Bio limit (SCRUM-32) | Check the 150 character limit | On Edit Profile | 1) Paste a 151 character bio. 2) Tap Save. | The app stops at 150 characters, or the server returns 400 and the app shows the error. |
| TC-PROF-05 | Photo crop (SCRUM-34) | Check a new photo is cropped 1:1 and uploaded | A photo of at least 1080x1080 on the phone | 1) Tap the profile photo on Edit Profile. 2) Pick the photo. 3) Drag and pinch to frame it. 4) Save. | The crop box stays square, the new photo shows on the profile and loads on another phone too. |
| TC-PROF-06 | Small photo (SCRUM-34) | Check photos under 400x400 are refused | A 300x300 image on the phone | 1) Pick that image as the profile photo. | The app refuses it with a message about the minimum size and keeps the old photo. |
| TC-PROF-07 | Owner-only edit (SCRUM-32, SCRUM-23) | Check nobody can edit someone else's profile | Student A's token | 1) From /docs, send PATCH /profile/{B's id} with Student A's token. | Server returns 403 and B's profile is unchanged. |
| TC-PROF-08 | Save fails (SCRUM-34) | Check the optimistic update rolls back | On Edit Profile | 1) Turn on airplane mode. 2) Change the bio and tap Save. | The new bio shows for a moment, then goes back to the old one with an error message. |
| TC-PROF-09 | Streak, tags and auto tags (SCRUM-35, SCRUM-32) | Check the streak, the student's own tags and the auto tags all show | Student A posted on each of the last 3 days and has written at least one tag | 1) Open Student A's profile. 2) On Edit Profile, try to add a 6th tag. 3) From /docs, send PATCH /profile/{A's id} with an autoTags field. | Streak shows 3. A's own tags show as #tag pills and the auto tags (for example "on fire") show as ✨ pills. A 6th tag is refused. Sending autoTags is refused with 400, since only the server sets them. Posting today raises the streak by 1. |
| TC-PROF-10 | Daily timeline (SCRUM-36, SCRUM-80) | Check posts are grouped by day and open in full | Student A has posts on different days | 1) Open the Timeline tab on the profile. 2) Scroll down. 3) Tap any post. | Days are grouped newest first, more days load on scroll, and the tapped post opens in full view. Works on Student B's profile too. |
| TC-PROF-11 | Create highlight, API only (SCRUM-37) | Check a highlight can be made from your own posts | Student A has at least 2 posts and their post ids | 1) From /docs with A's token, send POST /highlights with a title and 2 of A's postIds. 2) With B's token, call GET /profile/{A's id}/highlights. 3) With A's token, send POST /highlights using one of B's postIds. | Step 1 returns 201 with the highlight, its cover and both posts. Student B sees it in step 2. Step 3 is refused with 403, since a highlight can only hold your own posts. |
| TC-PROF-12 | Edit and delete highlight, API only (SCRUM-37) | Check only the owner can change highlights | TC-PROF-11 done | 1) From /docs, try PATCH /highlights/{id} with B's token. 2) With A's token, PATCH it with a new title and one postId. 3) With A's token, send DELETE /highlights/{id}. | B gets 403. A's rename and edit work, and after the delete GET /profile/{A's id}/highlights no longer lists it. |
| TC-PROF-13 | Spotted at (SCRUM-38) | Check the optional Spotted at status | Students A and B logged in | 1) On A's phone, open Spotted at from the profile, pick Library from the preset zones and tap Set my spot. 2) On B's phone, open Spotted at and look at the campus ticker. 3) On A's phone, tap Clear. | B's ticker lists Student A at Library. After A clears it, A is gone from the ticker. The app never asks for location permission, since it only sends the chosen zone. |

## IBA Moment, posts, feed, reactions and comments

These 14 cases cover epic E4, the core of the app. The feed lock rule (SCRUM-48) is settled: any post today unlocks the feed, and a text post counts too. The app has no delete button yet, so TC-MOM-09 is API only.

| ID | Feature (ticket) | Objective | Preconditions | Steps | Expected result |
| --- | --- | --- | --- | --- | --- |
| TC-MOM-01 | Moment push (SCRUM-43, SCRUM-82) | Check the push arrives when your window opens | Student A logged in on an Android phone, notifications allowed | 1) Wait for Student A's IBA Moment window (or have a developer move it to the next few minutes). 2) Tap the notification. | The push arrives within a minute of the window opening and opens the 2-minute capture screen. |
| TC-MOM-02 | Random window per student (SCRUM-42) | Check each student gets their own time | Students A and B logged in | 1) From /docs, call GET /moments/current for both students. | Each gets their own open or closed status and seconds left, and their open times differ. |
| TC-MOM-03 | Camera permission (SCRUM-73) | Check what happens when camera access is denied | Camera permission never granted | 1) Open the capture screen. 2) Tap Don't Allow. | A helpful message explains why the camera is needed, with a way to open Settings. The app does not crash. |
| TC-MOM-04 | Dual capture (SCRUM-44, SCRUM-74) | Check front and back photos inside the countdown | Window open, camera allowed | 1) Take the front photo. 2) Take the back photo. 3) Tap Retake on one. 4) Accept both. | The countdown keeps running, both photos show in preview, and retake replaces only that photo. Phones with one camera can still post. |
| TC-MOM-05 | Late Moment (SCRUM-42) | Check a Moment photo can't be posted after the window | Student A's window has closed | 1) Try to post an IBA Moment photo. | Server returns 410 and the app says the window has closed. |
| TC-MOM-06 | One Moment a day (SCRUM-42) | Check a second Moment on the same day is refused | Student A already posted today's Moment | 1) Try to post another Moment the same day from /docs. | Server returns 409. |
| TC-MOM-07 | Caption and zone (SCRUM-45, SCRUM-39) | Check a post goes live with caption and zone | Photos taken in TC-MOM-04 | 1) Type a caption. 2) Pick AMAN Tower. 3) Tap Post. | The post shows at the top of the feed straight away with the author, both photos, the caption and an AMAN Tower tag. |
| TC-MOM-08 | Text post (SCRUM-45, SCRUM-42) | Check text-only posts work at any time | Outside Student A's window | 1) Tap + and choose a text post. 2) Type some text. 3) Post. | The post publishes with no images, even though the Moment window is closed. |
| TC-MOM-09 | Delete post, API only (SCRUM-39) | Check only the author can delete a post | Student A has a post, B has a post, and you know both post ids | 1) From /docs, send DELETE /posts/{A's post id} with A's token. 2) Refresh the feed and A's profile in the app. 3) Send DELETE /posts/{B's post id} with A's token. | Step 1 returns 200 "Post deleted", and the post is gone from the feed, profile and timeline. Deleting B's post is refused with 403. |
| TC-MOM-10 | Main feed (SCRUM-40, SCRUM-41) | Check the feed order, paging and full view | More than 20 posts in the feed | 1) Open the feed. 2) Scroll to the bottom. 3) Tap a post. | Newest posts come first, more load when you reach the end, removed posts never show, and the tapped post opens in full. |
| TC-MOM-11 | Reactions (SCRUM-46) | Check reacting, changing and removing a reaction | A post from Student B on the feed | 1) React with fire. 2) Change to clap. 3) Tap clap again to remove it. | Only one of heart, fire, laugh, wow, sad or clap is held at a time, and the count goes up and back down correctly. |
| TC-MOM-12 | Comments (SCRUM-47) | Check comments can be read and added | A post on the feed | 1) Open the post's comments. 2) Add a comment. 3) Open the same post on Student B's phone. | The comment shows with Student A's name and photo, and B sees it too. Long threads load in pages. |
| TC-MOM-13 | Feed lock (SCRUM-48) | Check the feed stays locked until you post today | Student A has not posted today | 1) Open the feed. 2) Post a text post (or today's Moment). 3) Open the feed again. | Before posting the feed is locked and asks you to post something today (the API returns 403). After any post today, photo or text, it unlocks. |
| TC-MOM-14 | Token removed on logout (SCRUM-82) | Check a logged out phone stops getting pushes | Student A logged in on Android | 1) Log out. 2) Wait for the next Moment window. | No push arrives on that phone after logout. |

## Moderation, reports and admin

These 9 cases cover epic E5. Image moderation (SCRUM-49) is still In Progress, so run TC-MOD-01 and 02 once it is merged. The admin decisions (SCRUM-52, POST /admin/reports/{id}/decision) are already on main, so TC-MOD-07 and 08 can run now.

| ID | Feature (ticket) | Objective | Preconditions | Steps | Expected result |
| --- | --- | --- | --- | --- | --- |
| TC-MOD-01 | Block bad images (SCRUM-49) | Check inappropriate images never reach the feed | A test image the moderation service flags (use the provider's own sample test image) | 1) Post a Moment or a profile photo with that image. | Server returns 422, the app says the image was not allowed, and nothing new shows on the feed. |
| TC-MOD-02 | Normal images pass (SCRUM-49) | Check normal campus photos are not blocked by mistake | A normal photo of the Library | 1) Post it as a Moment. | The post publishes normally with no noticeable extra delay. |
| TC-MOD-03 | Report a post (SCRUM-50) | Check a post can be reported with a reason | A post by Student B on the feed | 1) Tap the report button on the post. 2) Pick a reason. 3) Submit. | A confirmation shows and the report appears in the admin queue. |
| TC-MOD-04 | Duplicate report (SCRUM-50) | Check the same student can't report twice | TC-MOD-03 done | 1) Report the same post again from Student A. | Server returns 409 and the app says it was already reported. |
| TC-MOD-05 | Report a student (SCRUM-50) | Check a student profile can be reported | On Student B's profile | 1) Tap Report on the profile. 2) Pick a reason. 3) Submit. | A confirmation shows and POST /students/{id}/report saves the report. |
| TC-MOD-06 | Admin queue (SCRUM-51) | Check the queue lists each report, for admins only | Post reported by two students | 1) Call GET /admin/reports as the admin. 2) Call it again with Student A's token. | The admin sees two separate items for that post, one per report, each with its own reason. There is no report count. Student A gets 403. |
| TC-MOD-07 | Ignore report (SCRUM-52) | Check an admin can dismiss a report | A pending report | 1) As admin, ignore it. 2) Try to decide the same report again. | The post stays on the feed and leaves the queue. The second decision returns 409. |
| TC-MOD-08 | Remove post (SCRUM-52) | Check an admin can take a post down | A pending report on a post | 1) As admin, choose Remove. 2) Refresh the feed and the author's profile. | The post is marked removed and no longer shows anywhere. Deciding it again returns 409. |
| TC-MOD-09 | Admin review page (SCRUM-53) | Check the admin can decide without calling the API by hand | Admin credentials, reports in the queue | 1) Open the admin review page. 2) Ignore one report and remove another. | The page lists the queue and both decisions take effect, matching TC-MOD-07 and TC-MOD-08. |

## Settings, security and API errors

These 9 cases cover the FAQ and feedback story (SCRUM-81), the security story (SCRUM-57) and the shared setup from epic E0 that every other feature leans on.

| ID | Feature (ticket) | Objective | Preconditions | Steps | Expected result |
| --- | --- | --- | --- | --- | --- |
| TC-SET-01 | Help & FAQ (SCRUM-81) | Check the FAQ loads, even without login | Logged out, then logged in | 1) Call GET /support/faq with no token. 2) In the app, open Settings and tap Help & FAQ. | The API returns the FAQ without a token, and the app shows the questions and answers. |
| TC-SET-02 | Send feedback (SCRUM-81) | Check feedback is sent and confirmed | Student A logged in | 1) Open Settings and tap Send feedback. 2) Type a message. 3) Send. | A confirmation shows and the message is saved with Student A's id. |
| TC-SET-03 | Feedback error (SCRUM-81) | Check errors use the standard format | Student A logged in | 1) Try to send empty feedback. 2) Repeat with airplane mode on. | The app shows a clear error each time and the API error comes back as {code, message}. |
| TC-SEC-01 | Tampered token (SCRUM-23, SCRUM-57) | Check edited tokens are rejected | Student A's token copied from /docs | 1) Change one character in the token. 2) Call GET /feed with it. | Server returns 401. |
| TC-SEC-02 | Expired token (SCRUM-23, SCRUM-57) | Check old tokens stop working | A token older than 24 hours | 1) Call GET /feed with it. | Server returns 401 and the app sends the student to log in. |
| TC-SEC-03 | Admin-only routes (SCRUM-23) | Check students can't reach admin routes | Student A's token | 1) Call the admin review queue and decision endpoints with Student A's token. | Both return 403. |
| TC-SEC-04 | No email leaks (SCRUM-57, SCRUM-32) | Check no student endpoint exposes someone else's email | Student A's token | 1) Call search, feed, a post, comments and Student B's profile. 2) Search each response for "@khi.iba.edu.pk". | No response contains another student's email. |
| TC-SEC-05 | Live server (SCRUM-16, SCRUM-14) | Check the hosted API is up over HTTPS | None | 1) Open the server's /health URL in a browser. 2) Try the same URL with http instead of https. | /health returns 200 over HTTPS, and plain http redirects to HTTPS or is refused. |
| TC-SEC-06 | Secrets out of the repo (SCRUM-71, SCRUM-57) | Check no secrets are committed | Access to the GitHub repo | 1) Check the repo for a .env file. 2) Check .env.example. 3) Search the repo for words like "SECRET", "PASSWORD" and "API_KEY". | Only .env.example is committed, it holds names and no real values, and no real keys turn up in the search. |
