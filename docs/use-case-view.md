# InIBA — Use-Case View

*Team Markzingerburger · updated December 2026 to match the shipped app (SCRUM-58)*

## 1. Overview

This document describes the use-case view of the InIBA system: an IBA-exclusive, BeReal-inspired mobile app that gives verified students one place for low-pressure social content and structured campus updates. It covers the four core features of the proposal (Login/Authentication, Search & Filter, User Profile, and Content Creation) as a set of actors and use cases.

## 2. Actors

InIBA has one primary human actor, one secondary human actor and two supporting system actors:

- **Student** (primary): A verified IBA student, authenticated with an `@khi.iba.edu.pk` email address. Logs in, browses and filters the feed, searches for other students, manages their profile, and creates posts.
- **Email / OTP Service** (external): Sends the one-time passcode used to confirm that a signing-up student has active access to their university inbox.
- **Push Notification Service** (external): Delivers the randomly-timed "IBA Moment" push notification that opens the daily content-creation window.
- **Development Team** (admin): Reviews reported posts and students on the admin review page and decides to ignore a report or remove the content.

The **Content Moderation Service** (an automated NSFW image filter) was planned as a fourth system actor. It is not part of the shipped app (SCRUM-49 is still in progress); moderation is manual, through Report Post, Report Student and Review Reports. See section 5.

## 3. Use-Case Diagram

The use-case diagram groups use cases under the InIBA System boundary, connected to the Student actor, the Development Team and the two external system actors (Push Notification Service, Email / OTP Service), including `<<include>>` relationships (e.g. Sign Up includes Verify Email (OTP); Create Post includes Capture Photo) and `<<extend>>` relationships (e.g. Tag Location extends Create Post).

*(Original diagram image not included in this repo — see project design files.)*

## 4. Use-Case Descriptions

### 4.1 Authentication

#### 4.1.1 Sign Up

- **Includes:** Verify Email (OTP)
- **Actors:** Student
- **Brief Description:** Allows a new student to register for InIBA using their university email address.
- **Precondition:** The user does not already have an InIBA account and is at the Welcome Screen.
- **Main Flow:**
  1. Student selects "Sign Up" from the Welcome Screen.
  2. Student enters their university email, a password, and a password confirmation.
  3. System validates that the email ends in `@khi.iba.edu.pk`.
  4. Student submits the form; the app calls the `/auth/register` endpoint.
  5. System creates a pending account and triggers Verify Email (OTP).
- **Postcondition:** A pending, unverified account exists and an OTP has been sent to the student's email.
- **Exception:** If the email does not match the university domain, the system rejects the submission and shows an error.

#### 4.1.2 Verify Email (OTP)

- **Included by:** Sign Up
- **Actors:** Student, Email / OTP Service
- **Brief Description:** Confirms that the student has active access to the university inbox they registered with.
- **Precondition:** Sign Up has been submitted and an OTP has been generated.
- **Main Flow:**
  1. System, via the Email / OTP Service, sends a 6-digit one-time code to the student's university email.
  2. Student opens their email client and retrieves the code.
  3. Student enters the 6-digit code on the OTP Verification screen.
  4. App sends the code and email to `/auth/verify`.
  5. System validates the code and, if correct, issues a JWT.
  6. App securely stores the JWT and redirects the student to the Main Feed / Profile Setup.
- **Postcondition:** The account is verified and active; the student is authenticated.
- **Exception:** If the code is incorrect or expired, the system shows an error and lets the student request a new code (at most once every 60 seconds). After 5 wrong attempts the code stops working and only a new code helps.

#### 4.1.3 Log In

- **Actors:** Student
- **Brief Description:** Allows an already-verified student to authenticate into an existing account.
- **Precondition:** The student has a verified InIBA account and is not currently logged in.
- **Main Flow:**
  1. On app launch, the system checks secure storage for an existing JWT.
  2. If no valid token is found, the student is routed to the Welcome Screen and selects "Log In".
  3. Student enters their university email and password.
  4. System validates the credentials and issues a JWT.
  5. App stores the JWT and redirects the student to the Main Feed.
- **Postcondition:** The student is authenticated and lands on the Main Feed.
- **Exception:** Invalid credentials show an error and the student remains on the Log In screen.

#### 4.1.4 Log Out

- **Actors:** Student
- **Brief Description:** Ends the student's authenticated session.
- **Precondition:** The student is logged in.
- **Main Flow:**
  1. Student opens Settings from their profile and selects "Log Out", then confirms.
  2. App calls `/auth/logout`; the system invalidates every token the student holds and forgets their phones' push tokens.
  3. App discards the locally stored JWT.
  4. Student is routed back to the Welcome Screen.
- **Postcondition:** The session is terminated on every device; the next app launch requires Log In or Sign Up, and the phone gets no IBA Moment pushes.

### 4.2 Search & Filter

#### 4.2.1 Search Students

- **Actors:** Student
- **Brief Description:** Lets a student look up any other verified IBA student by name or batch.
- **Precondition:** The student is logged in.
- **Main Flow:**
  1. Student opens the search bar.
  2. Student types part of a name or a batch.
  3. System performs a direct lookup against the verified-user table and returns matches.
  4. Student selects a result to view that student's profile.
- **Postcondition:** Matching student profiles are displayed.

#### 4.2.2 Filter Feed

- **Actors:** Student
- **Brief Description:** Narrows the main feed by campus, batch, department, or society, with filters that can be combined.
- **Precondition:** The student is logged in and viewing the feed.
- **Main Flow:**
  1. Student opens the filter panel.
  2. Student selects one or more filters (zone, department, society, batch).
  3. System re-queries the feed for posts matching all selected filters.
  4. Feed updates to show matching posts, or an on-brand empty-state message if there are none.
- **Postcondition:** The feed reflects the selected filter combination.

### 4.3 User Profile

#### 4.3.1 View Profile

- **Actors:** Student
- **Brief Description:** Displays a student's profile: photo, post grid, batch/department/society badges, streak, the student's own tags, up to 3 tags the system generates from their recent posts (e.g. "night owl", "bookworm"), mood sticker and "Spotted at" status.
- **Precondition:** The student is logged in.
- **Main Flow:**
  1. Student navigates to their own profile or taps another student's name.
  2. System loads the profile info and post grid.
  3. Student taps a post thumbnail to see its full view.
- **Postcondition:** The profile is displayed.

#### 4.3.2 Edit Profile

- **Actors:** Student
- **Brief Description:** Allows a student to update their own profile photo, mood sticker, bio, tags, batch, department and societies.
- **Precondition:** The student is logged in and viewing their own profile.
- **Main Flow:**
  1. Student selects "Edit Profile".
  2. Student changes their photo (cropped to 1:1, minimum 400×400px), updates their mood sticker, sets a bio, writes up to 5 mood tags, or changes batch, department and societies.
  3. System saves the changes with a UI update.
- **Postcondition:** Profile changes are saved and immediately reflected in the UI.
- **Exception:** A student's JWT identity is checked so only the profile owner can edit it.

#### 4.3.3 View Timeline

- **Actors:** Student
- **Brief Description:** Shows every post a student has published, grouped by day, newest day first.
- **Precondition:** The student is viewing a profile (their own or another student's).
- **Main Flow:**
  1. Student opens the profile's Timeline tab.
  2. System returns the student's posts grouped by campus day, a page of days at a time.
  3. Student taps a post to open its full view.
- **Postcondition:** The timeline is displayed. Posts removed by moderation are left out.

#### 4.3.4 Report Student

- **Actors:** Student, Development Team
- **Brief Description:** Lets a student flag another student's account as inappropriate.
- **Precondition:** The student is viewing another student's profile.
- **Main Flow:**
  1. Student taps the Report button on the profile.
  2. Student picks a reason from the list and submits.
  3. System adds the account to the same review queue as reported posts (see Review Reports).
- **Postcondition:** The account stays active until the Development Team decides.
- **Exception:** A student cannot report themselves, and cannot report the same account again while their earlier report is pending.

### 4.4 Content Creation

#### 4.4.1 View Feed

- **Actors:** Student
- **Brief Description:** Displays the main scrollable feed of posts from other verified students.
- **Precondition:** The student is logged in and has published at least one post today (photo or text). Until then the feed shows a locked state that invites the student to post.
- **Main Flow:**
  1. Student opens the Main Feed screen.
  2. System retrieves recent posts, optionally filtered (see Filter Feed).
  3. Student scrolls through posts and can react to or open a post's full view.
- **Postcondition:** The feed is displayed.

#### 4.4.2 Create Post

- **Includes:** Capture Photo (front camera), Capture Photo (back camera)
- **Extended by:** Tag Location
- **Actors:** Student, Push Notification Service
- **Brief Description:** Lets a student capture and publish the daily "IBA Moment" photo (front camera then back camera, sequentially) or a short text post. Each student gets their own randomly timed 2-minute window every day and can post one Moment per day; text posts are possible at any time.
- **Precondition:** The student is logged in.
- **Main Flow:**
  1. Push Notification Service sends the randomly-timed "IBA Moment" notification (or the student opens the composer directly for a text post).
  2. Student opens the app within the 2-minute countdown window for the photo prompt.
  3. System executes Capture Photo using the front camera.
  4. System executes Capture Photo using the back camera.
  5. Student may optionally execute Tag Location.
  6. Student optionally adds a caption.
  7. Student submits the post.
  8. The post is published immediately to the feed and added to the student's daily timeline.
- **Postcondition:** The post is published to the feed and the feed unlocks for the student. (A published post can later be flagged through Report Post.)
- **Exception:** If the student misses the 2-minute window, the prompt-based photo post is no longer available that day; a text post remains possible. A second Moment on the same day is refused.
- **Note:** Uploaded images are not screened automatically in the shipped app (see section 5); an inappropriate post is handled through Report Post.

#### 4.4.3 Capture Photo

- **Included by:** Create Post
- **Actors:** Student
- **Brief Description:** Captures a single photo using one camera (front or back), as directed by the calling flow.
- **Precondition:** Create Post has been initiated.
- **Main Flow:**
  1. System opens the capture screen with the requested camera active (asking for camera permission the first time).
  2. Student takes the photo.
  3. The captured image is attached to the in-progress post.
- **Postcondition:** The image is ready to be included with the post.

#### 4.4.4 Tag Location

- **Extends:** Create Post
- **Actors:** Student
- **Brief Description:** Optionally attaches a preset campus-zone tag (library, CED, AMAN Tower, hostel, sports complex, etc.) to a post.
- **Precondition:** The student is composing a post.
- **Main Flow:**
  1. Student opens the location-tag picker.
  2. Student selects one zone from the preset list.
  3. The tag is attached to the post, so the post can be found with the zone filter (Filter Feed).
- **Postcondition:** The post carries a location tag.

#### 4.4.5 React to Post

- **Actors:** Student
- **Brief Description:** Lets a student respond to another student's post with a lightweight emoji reaction, or open the optional comment thread.
- **Precondition:** The student is logged in and viewing the feed or a post's full view.
- **Main Flow:**
  1. Student taps an emoji reaction on a post.
  2. System records the reaction and updates the post's reaction count.
  3. Student may optionally toggle the comment thread and post a comment.
- **Postcondition:** The reaction (and/or comment) is saved and visible to other students.

#### 4.4.6 Report Post

- **Included by:** Create Post, View Feed
- **Actors:** Student, Development Team (system actor)
- **Brief Description:** A report button is present on all posts. If a post is reported as inappropriate content, it is surfaced to the development team, who manually decide to ignore or remove it.
- **Precondition:** A student is viewing a post in the feed.
- **Main Flow:**
  1. Student taps the report button on a post they believe is inappropriate.
  2. System records the report and adds the post to a review queue visible to the development team.
  3. A developer reviews the reported post and either ignores the report or removes the post from the feed.
- **Postcondition:** Reported posts remain visible until reviewed; the post is either kept (report ignored) or removed based on the developer's manual decision.

#### 4.4.7 Spotted At

- **Actors:** Student
- **Brief Description:** Lets a student show where on campus they are right now, and see who else is around.
- **Precondition:** The student is logged in.
- **Main Flow:**
  1. Student opens "Spotted at" from their profile.
  2. Student picks a campus zone from the preset list, or clears their status.
  3. System saves the status; it expires after 2 hours.
  4. Student browses the ticker of students who opted in, optionally for one zone.
- **Postcondition:** The student's zone is visible to other students until it expires or is cleared. Only students who opt in appear; no GPS coordinates are sent.

### 4.5 Moderation

#### 4.5.1 Review Reports

- **Actors:** Development Team
- **Brief Description:** The Development Team works through reported posts and students on the admin review page.
- **Precondition:** A developer is logged in with an admin account on the review page.
- **Main Flow:**
  1. System lists pending reports, oldest first (posts and students in one queue, optionally filtered).
  2. Developer opens a report and sees the reported post or account and the reason.
  3. Developer chooses Ignore or Remove.
  4. For a post, Remove hides it from the feed, timelines and highlights. For a student, Remove suspends the account: they can no longer use the app or log in, and they disappear from search and the feed.
- **Postcondition:** The report is decided and leaves the queue.
- **Exception:** A report that was already decided cannot be decided again. Students cannot open the review page or its endpoints.

### 4.6 Campus Updates

#### 4.6.1 View Campus Calendar

- **Actors:** Student
- **Brief Description:** The student sees upcoming campus events and can narrow them to one society.
- **Precondition:** The student is logged in. (The feed lock does not apply to the calendar.)
- **Main Flow:**
  1. Student taps the calendar button on the feed.
  2. System lists upcoming events soonest first, grouped by day (Today, Tomorrow, then the date), each with its time, campus zone and society.
  3. Student optionally picks a society chip; the list shows only that society's events.
  4. Student taps an event; System shows its title, day, time, zone, society and description.
- **Postcondition:** None (read only).
- **Exception:** With no upcoming events, System shows an empty state. Events that are over are not shown. If the list cannot load, System shows the error and a Try again button.

#### 4.6.2 Add Campus Event

- **Actors:** Development Team
- **Brief Description:** A developer adds or deletes calendar events on the admin review page.
- **Precondition:** A developer is logged in with an admin account on the review page.
- **Main Flow:**
  1. Developer opens Events and enters a title, start time and optionally a description, end time, campus zone and society.
  2. System saves the event; it appears in every student's calendar.
  3. Developer can delete an event from the Upcoming list.
- **Postcondition:** The calendar shows the new event (or no longer shows the deleted one).
- **Exception:** System rejects an event that is already over, ends before it starts, or names an unknown zone or society. Students cannot add or delete events.

## 5. Differences from the original requirements

Recorded at the end of the project so the documents match what was built.

| Item | Status in the shipped app |
|---|---|
| Content Moderation Service (automated image filter) | Not built (SCRUM-49 in progress). Moderation is manual: Report Post, Report Student and Review Reports. |
| Help / FAQ and Send feedback (Settings) | Built (SCRUM-81): Settings opens Help & FAQ and a feedback form (1-5 stars and/or a message). |
| Campus calendar | Added (SCRUM-85): students see upcoming events by day and filter by society; the Development Team adds events on the admin review page. Society members cannot add events yet. |
| Highlights | Available in the API (create, edit, list, delete) but not shown in the app. |
| Delete own post | Available in the API but there is no delete button in the app. |
| Campus "heat map" | Not built; location tags are used by the zone filter and Spotted at. |
| Reaction alert notifications | Not built; the only push is the daily IBA Moment prompt. |
| Auto-generated profile tags | Added: up to 3 tags derived from the student's last 14 days of posts, shown next to the tags the student writes. |
| Feed lock | Built as in the API document: the feed opens after the student's first post of the day, photo or text. |
| iOS | Built from the same Flutter code; automated end-to-end tests run on Android only, iOS is checked by hand. |

## 6. System Class Diagram

*(Generated with mermaidonline.live/ai-class-diagram-generator — see `docs/class-model.md` for the entity breakdown.)*

Classes: `Student`, `Post`, `Reaction`, `Comment`, `Report`, `LocationTag`.

Added while building the app (tables in `docs/erd.md`): `Highlight` (a student's named collection of their own posts), `SpottedAt` (a student's current campus zone), `MomentWindow` (each student's daily 2-minute IBA Moment window), `DeviceToken` (push tokens), `OtpCode` (pending email codes) and `Society` (preset society list), `Feedback` (ratings and messages from Settings) and `Event` (campus calendar events).

Relationships:

- `Student` **creates** `Post` (1 → 0..\*)
- `Student` **writes** `Comment` (1 → 0..\*)
- `Student` **gives** `Reaction` (1 → 0..\*)
- `Student` **files** `Report` (1 → 0..\*)
- `Post` **has** `Comment` (1 → 0..\*)
- `Post` **receives** `Reaction` (1 → 0..\*)
- `Post` **flagged in** `Report` (1 → 0..\*)
- `Post` **tagged with** `LocationTag` (1 → 0..1)

See [`docs/class-model.md`](class-model.md) for full attribute/method detail per class.
