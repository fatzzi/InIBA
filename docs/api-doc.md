# InIBA API Document

*Team Markzingerburger · version 1.2 (December 2026, matches the backend on `main`)*

InIBA is an IBA-exclusive, BeReal-inspired mobile app that gives verified students one place for low-pressure social content and campus updates. This document describes the REST API used by the Flutter mobile client and implemented by the FastAPI backend.

| Item | Detail |
|---|---|
| Course | Software Engineering, IBA Karachi |
| Team | Markzingerburger |
| Format | JSON (`application/json`); `multipart/form-data` for image uploads |
| Authentication | JWT sent as `Authorization: Bearer <token>` |
| Backend | FastAPI + PostgreSQL; media in cloud storage |
| Client | Flutter (Android 8.0+, iOS 15+) |
| Interactive reference | `GET /docs` on the running backend (generated from the code) |

## What changed since version 1.1

Version 1.1 (October 2026) was written before the app was built. Version 1.2 records what actually shipped (SCRUM-58).

| Change | Where |
|---|---|
| Profiles also return `autoTags`: up to 3 tags the server derives from the student's last 14 days of posts. They are separate from the student-written `tags` and cannot be edited. | 3.2, 3.3, 10 |
| Profiles also return `frequentlyFound`: the student's top 3 campus zones from their location-tagged posts in the last 30 days (SCRUM-88). Read-only. | 3.2, 10 |
| `POST /auth/resend-otp` also returns `expiresInMinutes`, and a new code can be requested only once every 60 seconds (429 with the wait time). | 2.3 |
| `POST /auth/verify` returns 409 if the account is already verified. | 2.2 |
| `POST /auth/logout` signs the student out on every device (all their JWTs stop working) and deletes their push tokens. | 2.5 |
| New: `DELETE /notifications/device-token` stops pushes to one phone. | 7.2 |
| Every protected endpoint returns 403 for a suspended account, not only login. | 1.3 |
| Request validation errors are 400 (not FastAPI's default 422), always in the standard error body. | 1.3 |
| New status codes: 502 when an image upload to storage fails, 503 when the verification email cannot be sent or an image cannot be checked. | 1.3 |
| Profile photos are limited to 5 MB (post images stay at 10 MB). Report reasons are limited to 200 characters. | 3.3, 3.9, 5.5 |
| `GET /students/search` matches part of a name **or** a batch. | 3.1 |
| Unknown society names in `PATCH /profile/{id}` are rejected with 400. | 3.3 |
| The automated image filter is built (SCRUM-49), but works differently from version 1.1: a post photo or profile photo flagged as explicit or violent is refused with **400** (not 422) before anything is stored, and **503** is returned if the check cannot run. | 1.3, 3.3, 4.3 |
| New: Help & FAQ (`GET /support/faq`) and feedback (`POST /feedback`) from Settings (SCRUM-81). | 8 |
| New: campus calendar. `GET /events` lists upcoming events; admins add and delete them with `POST /events` and `DELETE /events/{eventId}`, on the review page (SCRUM-85). | 9, 6.3 |
| New: campus heat map. `GET /locations/activity` returns today's post count for every campus zone (SCRUM-86). | 4.9 |
| Comments can be turned off per post: `POST /posts` takes `commentsEnabled`, every post returns it, and `POST /posts/{postId}/comments` returns 403 when comments are off (SCRUM-87). | 4.3, 5.3, 10 |
| Development-team review page at `GET /admin/review` (a web page, not part of the JSON API). | 6.3 |
| `GET /health` for the hosting provider's health check. | 1.4 |

## 1. General Information

### 1.1 Security and Authentication

All endpoints except `/auth/register`, `/auth/verify`, `/auth/resend-otp`, `/auth/login` and `/health` require a valid JWT in the Authorization header. Tokens are issued after OTP verification or login, expire after 24 hours, and are kept in secure device storage (`flutter_secure_storage`). Each token carries the student's token version, so logging out invalidates every token issued before it. The JWT identifies the caller, so students can only modify their own profile, posts, highlights and reactions. Passwords are hashed with bcrypt, and all traffic to the hosted backend uses HTTPS.

| Key | Type | Description |
|---|---|---|
| Authorization | http / bearer (JWT) | Send as `Authorization: Bearer <token>` on every protected request |

### 1.2 Conventions

| Topic | Rule |
|---|---|
| IDs | Integer identifiers (`studentId`, `postId`, etc.), matching the class diagram. |
| Timestamps | ISO-8601 UTC strings, e.g. `2026-10-05T14:30:00Z`. "Today" (feed lock, IBA Moment, streak, timeline days) is the campus day in Asia/Karachi. |
| Pagination | List endpoints return results in pages. Send `offset` (items to skip, default 0) and `limit` (items per page, default 20, max 50). The response is `{ isMore, items[] }`; when `isMore` is true, request the next page with `offset = offset + limit`. |
| Roles | `student` (default) and `admin` (development team). Admin endpoints return 403 for students. |
| Email rule | Only addresses ending in `@khi.iba.edu.pk` are accepted. Email is never returned to other students. |
| Author object | Posts and comments embed `author { studentId, name, profilePhoto }`, so the app can render a feed without extra profile calls. |
| Null fields | Text-only posts have null `imageBack` and `imageFront`; posts without a zone have null `locationTag`; `yourReaction` is null if the caller has not reacted. |
| Reactions | Allowed values: `heart`, `fire`, `laugh`, `wow`, `sad`, `clap`. One reaction per student per post. |

### 1.3 Standard Error Model

Every non-2xx response uses the same body:

```json
{
  "code": 400,
  "message": "Human-readable description of the problem"
}
```

| Status | Meaning |
|---|---|
| 200 / 201 / 204 | Success / resource created / success with no body |
| 400 | Input error (validation failed, wrong or expired OTP, unknown zone or society, file too large or wrong type) |
| 401 | Missing, expired, invalid or logged-out JWT, or bad credentials |
| 403 | Authenticated but not allowed (not the owner, not an admin, feed locked, account suspended, email not verified) |
| 404 | Resource not found |
| 409 | Conflict (email already registered, account already verified, duplicate report, IBA Moment already posted, report already decided) |
| 410 | Daily IBA Moment window is not open (not opened yet, or closed) |
| 429 | Too many OTP attempts, or a new code requested within 60 seconds |
| 502 | The image could not be uploaded to storage; try again |
| 503 | The verification email could not be sent, or an uploaded image could not be checked by the image filter; try again |

### 1.4 Endpoint Summary

| Method | Endpoint | Summary | Auth |
|---|---|---|---|
| POST | /auth/register | Register a new student | Public |
| POST | /auth/verify | Verify email with OTP | Public |
| POST | /auth/resend-otp | Request a new OTP | Public |
| POST | /auth/login | Log in | Public |
| POST | /auth/logout | Log out everywhere | JWT |
| GET | /students/search | Search verified students | JWT |
| GET | /profile/{id} | View a student's profile | JWT |
| PATCH | /profile/{id} | Edit own profile | JWT (owner only) |
| GET | /profile/{id}/timeline | View a student's daily timeline | JWT |
| GET | /profile/{id}/highlights | List a student's highlights | JWT |
| POST | /highlights | Create a highlight | JWT |
| PATCH | /highlights/{highlightId} | Edit a highlight | JWT (owner only) |
| DELETE | /highlights/{highlightId} | Delete a highlight | JWT (owner only) |
| POST | /students/{id}/report | Report a student | JWT |
| GET | /feed | View / filter the main feed | JWT |
| GET | /moments/current | Daily IBA Moment window status | JWT |
| POST | /posts | Create a post | JWT |
| GET | /posts/{postId} | View a post | JWT |
| DELETE | /posts/{postId} | Delete own post | JWT (owner only) |
| GET | /locations | List campus zones | JWT |
| GET | /locations/activity | Today's post count per zone (heat map) | JWT |
| GET | /spotted-at | View the "Spotted at" ticker | JWT |
| PUT | /spotted-at | Set or clear own "Spotted at" status | JWT |
| POST | /posts/{postId}/reactions | React to a post | JWT |
| DELETE | /posts/{postId}/reactions | Remove own reaction | JWT |
| POST | /posts/{postId}/comments | Comment on a post | JWT |
| GET | /posts/{postId}/comments | List comments | JWT |
| POST | /posts/{postId}/report | Report a post | JWT |
| GET | /admin/reports | Review queue | JWT (admin) |
| POST | /admin/reports/{reportId}/decision | Ignore or remove | JWT (admin) |
| POST | /notifications/device-token | Register push token | JWT |
| DELETE | /notifications/device-token | Unregister push token | JWT |
| GET | /support/faq | Help / FAQ | Public |
| POST | /feedback | Send feedback or rate the app | JWT |
| GET | /events | Upcoming campus events | JWT |
| POST | /events | Add a campus event | JWT (admin) |
| DELETE | /events/{eventId} | Delete a campus event | JWT (admin) |
| GET | /health | Server and database health check | Public |

### 1.5 Not in the shipped app

These were in version 1.1 but are not on `main` at the time of writing. If they ship before the final submission, this section is updated.

| Item | Status |
|---|---|
| Reaction alert notifications | Not built. The only push is the daily IBA Moment prompt (section 7). |

## 2. Authentication

Registration, OTP email verification, login and logout.

### 2.1 POST /auth/register

Register a new student. Creates a pending, unverified account (password hashed) and asks the Email / OTP service to send a 6-digit code to the university inbox. If the address belongs to a pending account that was never verified, that account is replaced and a fresh OTP is sent, so a student who abandoned verification is not locked out.

**Auth:** Public

**Request body**

| Field | Type | Req. | Description |
|---|---|---|---|
| email | string | Yes | Must end in `@khi.iba.edu.pk` |
| password | string | Yes | Minimum 8 characters |
| confirmPassword | string | Yes | Must equal password |
| name | string | Yes | Full name shown on the profile |

```json
{
  "email": "student@khi.iba.edu.pk",
  "password": "S3cure!pass",
  "confirmPassword": "S3cure!pass",
  "name": "Student Name"
}
```

**Responses**

- **201** Pending account created, OTP sent

```json
{ "message": "OTP sent to student@khi.iba.edu.pk", "expiresInMinutes": 10 }
```

- **400** Email not on the IBA domain, passwords do not match, or weak password
- **409** Email already registered to a verified account
- **503** The verification email could not be sent

### 2.2 POST /auth/verify

Verify email with OTP. Validates the 6-digit code. On success the account becomes active, the code is deleted and a JWT is issued. A code expires after 10 minutes and allows 5 wrong attempts; after that only a new code (2.3) helps. After this call the app shows Profile Setup, where the student sets batch, department and societies with `PATCH /profile/{id}`.

**Auth:** Public

| Field | Type | Req. | Description |
|---|---|---|---|
| email | string | Yes | Email used at registration |
| code | string | Yes | 6-digit one-time code |

```json
{ "email": "student@khi.iba.edu.pk", "code": "482913" }
```

**Responses**

- **200** Verified, JWT issued

```json
{
  "token": "eyJhbGciOi...",
  "expiresIn": 86400,
  "student": {
    "studentId": 12,
    "name": "Student Name",
    "batch": "2027",
    "department": "Computer Science",
    "profilePhoto": "https://cdn.iniba.pk/p/12.jpg"
  }
}
```

- **400** Code incorrect, expired, or no active code (client may call `/auth/resend-otp`)
- **404** No account for this email
- **409** Account already verified
- **429** Too many wrong attempts; request a new code

### 2.3 POST /auth/resend-otp

Request a new OTP. Invalidates the previous code and sends a fresh one. A new code can be requested at most once every 60 seconds.

**Auth:** Public

| Field | Type | Req. | Description |
|---|---|---|---|
| email | string | Yes | Email of the pending account |

```json
{ "email": "student@khi.iba.edu.pk" }
```

**Responses**

- **200** New OTP sent

```json
{ "message": "OTP resent", "expiresInMinutes": 10 }
```

- **404** No pending account for this email
- **429** Asked again within 60 seconds (the message says how many seconds to wait)
- **503** The verification email could not be sent

### 2.4 POST /auth/login

Log in. Authenticates a verified student and returns a JWT valid for 24 hours.

**Auth:** Public

| Field | Type | Req. | Description |
|---|---|---|---|
| email | string | Yes | University email |
| password | string | Yes | Account password |

**Responses**

- **200** Authenticated (same body as 2.2)
- **401** Invalid credentials
- **403** Account not verified yet, or suspended by moderation

### 2.5 POST /auth/logout

Log out. The app always discards its local JWT. The server also invalidates every token the student holds (on every device, including copies) and deletes the student's push tokens, so a logged-out phone gets no IBA Moment pushes.

**Auth:** JWT required

**Responses**

- **200** Session ended

```json
{ "message": "Logged out" }
```

- **401** Missing, expired or invalid token

## 3. Students and Profiles

Searching students, viewing and editing profiles, the daily timeline, highlights and reporting a student.

### 3.1 GET /students/search

Search verified students. Direct lookup against the verified-student table. `q` matches part of a name or a batch (case-insensitive). Suspended accounts are left out.

**Auth:** JWT required

| Name | In | Type | Req. | Description |
|---|---|---|---|---|
| q | query | string | Yes | Part of a name, or a batch |
| offset | query | integer | No | Default 0 |
| limit | query | integer | No | Default 20, max 50 |

**Responses**

- **200** Matching students (items may be empty)

```json
{
  "isMore": true,
  "items": [
    {
      "studentId": 12,
      "name": "Student Name",
      "batch": "2027",
      "department": "Computer Science",
      "profilePhoto": "https://cdn.iniba.pk/p/12.jpg"
    }
  ]
}
```

- **400** `q` is empty
- **401** Missing, expired or invalid token

### 3.2 GET /profile/{id}

View a student's profile. Returns profile info plus a page of the student's post grid. Use the id of the logged-in student for the own profile. The email address is never included. `streak` is the number of consecutive days with at least one post and is computed by the server. `tags` are written by the student; `autoTags` are generated by the server (see section 10). `frequentlyFound` lists the student's top 3 campus zones from their location-tagged posts in the last 30 days, most posted first (ties go to the zone posted from most recently); it is empty when they have no tagged posts, and the app then hides the line. Text-only posts show the excerpt.

**Auth:** JWT required

| Name | In | Type | Req. | Description |
|---|---|---|---|---|
| id | path | integer | Yes | studentId |
| offset | query | integer | No | Post grid offset, default 0 |
| limit | query | integer | No | Post grid page size, default 20, max 50 |

**Responses**

- **200** Profile and post grid

```json
{
  "studentId": 12,
  "name": "Student Name",
  "batch": "2027",
  "department": "Computer Science",
  "profilePhoto": "https://cdn.iniba.pk/p/12.jpg",
  "bio": "need coffee",
  "moodSticker": "sleepy",
  "societies": ["IBA Tech Society"],
  "streak": 6,
  "tags": ["need coffee"],
  "autoTags": ["night owl", "bookworm"],
  "frequentlyFound": ["Library", "CED", "AMAN Tower"],
  "posts": {
    "isMore": false,
    "items": [
      { "postId": 301, "thumbnail": "https://cdn.iniba.pk/posts/301t.jpg", "excerpt": "Library grind" }
    ]
  }
}
```

- **401** Missing, expired or invalid token
- **404** Student not found

### 3.3 PATCH /profile/{id}

Edit own profile. Updates the photo, mood sticker, bio, department, batch, societies or tags. The JWT identity must equal `{id}`. All fields are optional; send only what changes. `streak`, `autoTags` and `frequentlyFound` cannot be set. The photo is cropped 1:1 on the device.

**Auth:** JWT required (owner only)

| Field | Type | Req. | Description |
|---|---|---|---|
| profilePhoto | file | No | JPEG/PNG, 1:1, at least 400x400 px, max 5 MB |
| moodSticker | string | No | Current mood sticker, changeable daily |
| bio | string | No | Short bio, max 150 chars |
| department | string | No | Academic program |
| batch | string | No | Graduating year |
| societies | string[] | No | Society names from the preset list |
| tags | string[] | No | Mood tags written by the student, e.g. "need coffee" (max 5, 20 chars each, duplicates dropped) |

Without a photo, plain JSON is accepted. With a photo, send `multipart/form-data`; list fields may be a JSON array or repeated values.

```json
{ "moodSticker": "sleepy", "bio": "need coffee", "tags": ["need coffee"] }
```

**Responses**

- **200** Updated profile (same fields as 3.2 without `posts`; the client shows it immediately)
- **400** Invalid image (size, ratio, type, over 5 MB), a photo blocked by the image filter ("Profile photo was blocked because it may contain inappropriate content"), bio too long, too many or too long tags, or unknown society
- **401** Missing, expired or invalid token
- **403** Caller is not the profile owner
- **404** Student not found
- **502** The photo could not be uploaded to storage
- **503** The image filter could not check the photo; try again

### 3.4 GET /profile/{id}/timeline

View a student's daily timeline. Every post a student has published, grouped by campus day, newest day first. Removed posts are left out. `offset` and `limit` count days, not posts.

**Auth:** JWT required

| Name | In | Type | Req. | Description |
|---|---|---|---|---|
| id | path | integer | Yes | studentId |
| offset | query | integer | No | Default 0 |
| limit | query | integer | No | Days per page, default 14, max 31 |

**Responses**

- **200** Timeline page

```json
{
  "isMore": false,
  "items": [
    {
      "date": "2026-10-05",
      "posts": [
        {
          "postId": 301,
          "thumbnail": "https://cdn.iniba.pk/posts/301t.jpg",
          "excerpt": "Library grind",
          "timestamp": "2026-10-05T14:30:00Z"
        }
      ]
    }
  ]
}
```

- **401** Missing, expired or invalid token
- **404** Student not found

### 3.5 GET /profile/{id}/highlights

List a student's highlights. Highlights are named collections of the student's own posts. A post removed by moderation disappears from its highlights; the cover is always the first visible post. The API is complete; the mobile app does not show highlights yet.

**Auth:** JWT required

**Responses**

- **200** Highlights

```json
{
  "items": [
    {
      "highlightId": 4,
      "title": "Library nights",
      "coverThumbnail": "https://cdn.iniba.pk/posts/301t.jpg",
      "posts": [ { "postId": 301, "thumbnail": "https://cdn.iniba.pk/posts/301t.jpg" } ]
    }
  ]
}
```

- **401** Missing, expired or invalid token
- **404** Student not found

### 3.6 POST /highlights

Create a highlight owned by the caller. Every post in `postIds` must be one of the caller's own posts.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| title | string | Yes | Max 30 chars |
| postIds | integer[] | Yes | 1 to 30 of the caller's own posts; the first becomes the cover |

**Responses**

- **201** Highlight created (same shape as one item of 3.5)
- **400** Empty or too long title, or empty / too long postIds
- **401** Missing, expired or invalid token
- **403** One or more posts belong to another student
- **404** A post was not found

### 3.7 PATCH /highlights/{highlightId}

Edit a highlight's title or posts. Send only what changes; `postIds` replaces the whole list.

**Auth:** JWT required (owner only)

| Field | Type | Req. | Description |
|---|---|---|---|
| title | string | No | Max 30 chars |
| postIds | integer[] | No | 1 to 30 of the caller's own posts |

**Responses**

- **200** Updated highlight
- **400** Invalid title or postIds
- **401** Missing, expired or invalid token
- **403** Not the owner, or a post belongs to another student
- **404** Highlight or post not found

### 3.8 DELETE /highlights/{highlightId}

Delete a highlight. The posts inside it are not deleted.

**Auth:** JWT required (owner only)

**Responses**

- **200** `{ "message": "Highlight deleted" }`
- **401** Missing, expired or invalid token
- **403** Not the owner
- **404** Highlight not found

### 3.9 POST /students/{id}/report

Report a student. Flags a student account as inappropriate and adds it to the same review queue as reported posts. The account stays active until reviewed.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| reason | string | Yes | Why the account is inappropriate, max 200 chars |

**Responses**

- **200** `{ "reportId": 10, "message": "Report submitted" }`
- **400** Reason missing or too long, or the caller is reporting themselves
- **401** Missing, expired or invalid token
- **404** Student not found
- **409** The caller already has a pending report on this student

## 4. Feed, Posts and Campus Ticker

Viewing and filtering the feed, the daily IBA Moment, creating posts, location tags and the "Spotted at" ticker.

### 4.1 GET /feed

View / filter the main feed. Returns recent, non-removed posts from verified, non-suspended students, newest first. Filters are optional and stack together (AND). `zone` matches the post's location tag; `department`, `society` and `batch` match the author's profile (department and society ignore case). An empty `items` array means the app shows its on-brand empty state. The feed is locked until the caller has published at least one post today, photo or text (a post later removed by moderation still counts). `GET /moments/current` tells the app whether it is locked.

**Auth:** JWT required

| Name | In | Type | Req. | Description |
|---|---|---|---|---|
| zone | query | integer | No | LocationTag tagId (campus zone) |
| department | query | string | No | Department name |
| society | query | string | No | Society name |
| batch | query | integer | No | Graduating year |
| offset | query | integer | No | Default 0 |
| limit | query | integer | No | Default 20, max 50 |

Example: `GET /feed?zone=1&batch=2027&offset=0&limit=20`

**Responses**

- **200** Feed page (may be empty)

```json
{
  "isMore": true,
  "items": [
    {
      "postId": 301,
      "studentId": 12,
      "author": { "studentId": 12, "name": "Student Name", "profilePhoto": "https://cdn.iniba.pk/p/12.jpg" },
      "content": "Library grind",
      "imageBack": "https://cdn.iniba.pk/posts/301b.jpg",
      "imageFront": "https://cdn.iniba.pk/posts/301f.jpg",
      "timestamp": "2026-10-05T14:30:00Z",
      "isRemoved": false,
      "isMoment": true,
      "locationTag": { "tagId": 1, "zoneName": "Library" },
      "reactionCount": 14,
      "commentCount": 2,
      "commentsEnabled": true,
      "yourReaction": "fire"
    }
  ]
}
```

- **400** Invalid filter value (unknown zone, non-numeric batch)
- **401** Missing, expired or invalid token
- **403** Feed is locked until the student has posted today

```json
{ "code": 403, "message": "Post something today to unlock the feed" }
```


### 4.2 GET /moments/current

Daily IBA Moment window status. Each student gets their own randomly timed 2-minute window every campus day. Tells the app whether the window is open for the caller, how many seconds remain (0 when no window is open), whether the caller has already posted today's Moment, and whether the feed is locked.

**Auth:** JWT required

**Responses**

- **200** Window status

```json
{ "active": true, "secondsRemaining": 87, "alreadyPosted": false, "feedLocked": true }
```

- **401** Missing, expired or invalid token

### 4.3 POST /posts

Create a post. Publishes a photo post (front camera and back camera photos from the IBA Moment, or a single back photo) or a text-only post. Photo posts made from the prompt (`isMoment=true`) must arrive inside the caller's 2-minute window and only one is allowed per day. Text posts are always possible and never count as the Moment. Any successful post unlocks the feed. Images are JPEG or PNG, max 10 MB each. Always `multipart/form-data`.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| content | string | No | Caption, or the text of a text post (required if no image). Max 300 chars |
| imageBack | file | No | Back camera photo |
| imageFront | file | No | Front camera photo (only together with imageBack) |
| locationTagId | integer | No | Optional campus zone from `GET /locations` |
| isMoment | boolean | No | true when posted from the IBA Moment prompt |
| commentsEnabled | boolean | No | Default true. false turns the comment thread off for this post; reactions always stay on. It is set when posting and cannot be changed later |

**Responses**

- **201** Post published (same shape as a feed item; a new post starts with zero reactions and comments)
- **400** No content or image, `imageFront` without `imageBack`, caption over 300 chars, unknown `locationTagId`, file too large / wrong type, a photo blocked by the image filter (for example "imageBack was blocked because it may contain inappropriate content"), or the body is JSON instead of multipart
- **401** Missing, expired or invalid token
- **409** An IBA Moment was already posted today
- **410** The IBA Moment window is not open (not opened yet, or closed for today)
- **502** An image could not be uploaded to storage
- **503** The image filter could not check a photo; try again

### 4.4 GET /posts/{postId}

View a post. Full view of one post with its author, reaction count, the caller's own reaction and comment count.

**Auth:** JWT required

**Responses**

- **200** Post (same shape as a feed item)
- **401** Missing, expired or invalid token
- **404** Post not found or removed

### 4.5 DELETE /posts/{postId}

Delete own post. Only the author may delete their post. Its reactions and comments are deleted with it, and it disappears from timelines and highlights.

**Auth:** JWT required (owner only)

**Responses**

- **200** `{ "message": "Post deleted" }`
- **401** Missing, expired or invalid token
- **403** Not the author
- **404** Post not found

### 4.6 GET /locations

List campus zones. Preset campus-zone tags (library, CED, AMAN Tower, hostel, sports complex, etc.) used for Tag Location, feed filtering and the Spotted at ticker.

**Auth:** JWT required

**Responses**

- **200** `{ "items": [ { "tagId": 1, "zoneName": "Library" }, { "tagId": 2, "zoneName": "CED" } ] }`
- **401** Missing, expired or invalid token

### 4.7 GET /spotted-at

View the "Spotted at" ticker. Lists students who have chosen to show where on campus they are right now, newest first. An entry expires 2 hours after it was set. Only students who opted in appear.

**Auth:** JWT required

| Name | In | Type | Req. | Description |
|---|---|---|---|---|
| zone | query | integer | No | Only entries for this LocationTag tagId |
| offset | query | integer | No | Default 0 |
| limit | query | integer | No | Default 20, max 50 |

**Responses**

- **200** Active entries (may be empty)

```json
{
  "isMore": false,
  "items": [
    {
      "student": { "studentId": 12, "name": "Student Name", "profilePhoto": "https://cdn.iniba.pk/p/12.jpg" },
      "tagId": 1,
      "zoneName": "Library",
      "since": "2026-10-05T14:30:00Z",
      "expiresAt": "2026-10-05T16:30:00Z"
    }
  ]
}
```

- **400** Invalid zone
- **401** Missing, expired or invalid token

### 4.8 PUT /spotted-at

Set or clear own "Spotted at" status. Sets the caller's current zone, or clears it with `tagId: null`. The zone is always picked by the student from the preset list; no coordinates are sent to the server.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| tagId | integer \| null | Yes | Zone from `GET /locations`, or null to clear |

**Responses**

- **200** Status saved (all fields null when cleared)

```json
{ "tagId": 1, "zoneName": "Library", "since": "2026-10-05T14:30:00Z", "expiresAt": "2026-10-05T16:30:00Z" }
```

- **400** Unknown tagId
- **401** Missing, expired or invalid token

### 4.9 GET /locations/activity

Campus heat map. Every preset zone, in `tagId` order, with how many posts were tagged there today. "Today" is the campus day in Karachi time (midnight to midnight, UTC+5). Only posts the feed shows are counted: removed posts and posts by suspended or unverified students are left out, so a zone's count matches the feed filtered to that zone. Zones with no posts today are included with `postCount: 0` (shown as "Quiet" in the app). Untagged posts are not counted. In the app, tapping a zone opens the feed filtered to it.

**Auth:** JWT required

**Responses**

- **200** Today's counts

```json
{
  "date": "2026-12-15",
  "total": 3,
  "items": [
    { "tagId": 1, "zoneName": "Library", "postCount": 2 },
    { "tagId": 2, "zoneName": "CED", "postCount": 1 },
    { "tagId": 4, "zoneName": "Hostel", "postCount": 0 }
  ]
}
```

- **401** Missing, expired or invalid token

## 5. Reactions, Comments and Reports

### 5.1 POST /posts/{postId}/reactions

React to a post. Records the caller's emoji reaction and returns the updated count. A student has one reaction per post: reacting again with a different emoji replaces the previous one.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| emoji | string | Yes | heart, fire, laugh, wow, sad or clap |

**Responses**

- **200** `{ "postId": 301, "reactionCount": 15, "yourReaction": "fire" }`
- **400** Emoji not allowed
- **401** Missing, expired or invalid token
- **404** Post not found

### 5.2 DELETE /posts/{postId}/reactions

Remove own reaction (tapping the same emoji again in the app).

**Auth:** JWT required

**Responses**

- **200** `{ "postId": 301, "reactionCount": 14, "yourReaction": null }`
- **401** Missing, expired or invalid token
- **404** Post not found, or the caller has not reacted to it

### 5.3 POST /posts/{postId}/comments

Comment on a post. Not allowed when the author turned comments off for the post (`commentsEnabled: false`); the existing thread can still be read with 5.4.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| text | string | Yes | Comment text, max 300 chars |

**Responses**

- **201** Comment added

```json
{
  "commentId": 88,
  "postId": 301,
  "studentId": 15,
  "author": { "studentId": 15, "name": "Another Student", "profilePhoto": "https://cdn.iniba.pk/p/15.jpg" },
  "text": "Same table tomorrow?",
  "timestamp": "2026-10-05T14:41:00Z"
}
```

- **400** Empty or too long
- **401** Missing, expired or invalid token
- **403** Comments are turned off for this post
- **404** Post not found

### 5.4 GET /posts/{postId}/comments

List comments, oldest first. Each comment carries its author so the app can show the name and profile photo.

**Auth:** JWT required. Paginated (`offset`, `limit`).

**Responses**

- **200** `{ "isMore": true, "items": [ <comment as in 5.3> ] }`
- **401** Missing, expired or invalid token
- **404** Post not found

### 5.5 POST /posts/{postId}/report

Report a post. Flags a post as inappropriate and adds it to the review queue for the development team. The post stays visible until reviewed.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| reason | string | Yes | Why the content is inappropriate, max 200 chars |

**Responses**

- **200** `{ "reportId": 9, "message": "Report submitted" }`
- **400** Reason missing or too long
- **401** Missing, expired or invalid token
- **404** Post not found
- **409** The caller already has a pending report on this post

## 6. Admin (Development Team)

Manual moderation of reported posts and students. Requires `role = admin`; students receive 403.

### 6.1 GET /admin/reports

Review queue. Lists reports that have not been decided yet, oldest first. `targetType` is `post` or `student`; a post report carries `post`, a student report carries `student`, and the other is null.

**Auth:** JWT required (admin)

| Name | In | Type | Req. | Description |
|---|---|---|---|---|
| targetType | query | string | No | Filter: post or student |
| offset | query | integer | No | Default 0 |
| limit | query | integer | No | Default 20, max 50 |

**Responses**

- **200** Pending reports

```json
{
  "isMore": false,
  "items": [
    {
      "reportId": 9,
      "targetType": "post",
      "reason": "Inappropriate image",
      "reportedBy": 15,
      "createdAt": "2026-10-05T14:50:00Z",
      "post": { "postId": 301, "...": "same shape as a feed item" },
      "student": null
    }
  ]
}
```

- **401** Missing, expired or invalid token
- **403** Not an admin

### 6.2 POST /admin/reports/{reportId}/decision

Ignore or remove. Records the developer's decision. For a post report, `remove` sets `isRemoved = true` so the post is hidden from the feed, timelines and highlights. For a student report, `remove` suspends the account: every request with their token returns 403, login returns 403, and they disappear from search and the feed. `ignore` leaves everything unchanged.

**Auth:** JWT required (admin)

| Field | Type | Req. | Description |
|---|---|---|---|
| decision | enum | Yes | ignore or remove |

**Responses**

- **200** Decision saved; `effect` is `post_removed`, `student_suspended` or `none`

```json
{ "reportId": 9, "targetType": "post", "decision": "remove", "effect": "post_removed" }
```

- **400** Invalid decision
- **401** Missing, expired or invalid token
- **403** Not an admin
- **404** Report not found
- **409** Report was already decided

### 6.3 GET /admin/review (web page)

The development team's review page, served by the backend. The admin logs in on the page with their InIBA account, and the page calls 6.1 and 6.2. Its Events view adds and deletes campus calendar events (9.2, 9.3). It is an HTML page, not part of the JSON API, so it is not in `/docs`.

## 7. Notifications

The daily IBA Moment push notification, sent through Firebase Cloud Messaging when a student's window opens.

### 7.1 POST /notifications/device-token

Register push token. Stores the phone's push token so the Push Notification Service can deliver the daily IBA Moment prompt. Sending a token that already exists has no effect; if another student logs in on the same phone, the token moves to them.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| token | string | Yes | FCM device token |
| platform | enum | Yes | android or ios |

**Responses**

- **200** `{ "message": "Device registered" }`
- **400** Invalid token or platform
- **401** Missing, expired or invalid token

### 7.2 DELETE /notifications/device-token

Unregister push token. Stops pushes to this phone (for example when the student turns notifications off). Same body as 7.1. Logging out (2.5) already removes all of the student's tokens.

**Auth:** JWT required

**Responses**

- **204** Token removed (no body)
- **400** Invalid body
- **401** Missing, expired or invalid token

## 8. Support and Feedback

Help & FAQ and feedback, opened from Settings (SCRUM-81).

### 8.1 GET /support/faq

Help / FAQ. The questions and answers shown on Help & FAQ, and the team's contact email (null until the team sets one on the server). Public, so help is available before logging in.

**Auth:** None

**Responses**

- **200** FAQ items

```json
{
  "contactEmail": null,
  "items": [
    { "question": "What is IBA Moment?", "answer": "A daily random time when everyone has 2 minutes to post." }
  ]
}
```

### 8.2 POST /feedback

Send feedback or rate the app. Send a rating, a message, or both. The team reads them in the database.

**Auth:** JWT required

| Field | Type | Req. | Description |
|---|---|---|---|
| rating | integer | No* | 1 to 5 stars |
| message | string | No* | Max 1000 characters |

\* At least one of `rating` and `message` is required.

**Responses**

- **201** Feedback saved

```json
{ "feedbackId": 12, "message": "Thanks for your feedback!" }
```

- **400** Neither field sent, rating outside 1-5, or message too long
- **401** Missing, expired or invalid token

## 9. Campus Calendar

Upcoming campus events (SCRUM-85). Students read them; the development team adds and deletes them on the review page (6.3). The feed lock does not apply.

### 9.1 GET /events

Upcoming campus events, soonest first. An event stays listed until it is over: until its `endsAt`, or its `startsAt` when it has no end time.

**Auth:** JWT required

| Name | In | Type | Req. | Description |
|---|---|---|---|---|
| society | query | string | No | Only this society's events (name, case ignored) |
| offset | query | integer | No | Default 0 |
| limit | query | integer | No | Default 20, max 50 |

**Responses**

- **200** A page of events

```json
{
  "isMore": false,
  "items": [
    {
      "eventId": 1,
      "title": "IEEE Robotics Talk",
      "description": "Build your first line-follower robot. Bring a laptop.",
      "startsAt": "2026-12-17T11:00:00Z",
      "endsAt": "2026-12-17T13:00:00Z",
      "zone": { "tagId": 2, "zoneName": "CED" },
      "society": "IEEE"
    }
  ]
}
```

- **400** Unknown society
- **401** Missing, expired or invalid token

### 9.2 POST /events

Add a campus event. A time sent without a UTC offset is read as campus time (Asia/Karachi).

**Auth:** JWT required (admin)

| Field | Type | Req. | Description |
|---|---|---|---|
| title | string | Yes | Max 100 characters |
| description | string | No | Max 1000 characters |
| startsAt | datetime | Yes | Start time |
| endsAt | datetime | No | End time; must be after `startsAt` |
| zoneId | integer | No | A campus zone from `GET /locations` |
| society | string | No | A preset society name |

**Responses**

- **201** The new event, in the same shape as a 9.1 item
- **400** Missing or too-long title, the event is already over, the end is not after the start, or an unknown zone or society
- **401** Missing, expired or invalid token
- **403** Not an admin

### 9.3 DELETE /events/{eventId}

Delete a campus event, for example one added by mistake.

**Auth:** JWT required (admin)

**Responses**

- **204** Event deleted (no body)
- **401** Missing, expired or invalid token
- **403** Not an admin
- **404** Event not found

## 10. Data Models

Models follow the System Class Diagram. Fields marked internal are stored by the backend but never returned by the API.

**Student**

| Field | Type | Description |
|---|---|---|
| studentId | integer | Unique account ID |
| name | string | Full name |
| email | string | University email. Private, never returned to other students |
| passwordHash | string | bcrypt hash. Internal |
| batch | string | Graduating year |
| department | string | Academic program |
| bio | string | Short bio, max 150 chars |
| profilePhoto | string (URL) | Profile picture |
| moodSticker | string | Current mood |
| societies | string[] | Optional societies |
| streak | integer | Consecutive posting days. Computed by the server, read-only |
| tags | string[] | Mood tags written by the student (max 5, 20 chars each) |
| autoTags | string[] | Up to 3 tags generated by the server from the last 14 campus days of posts, read-only. Rules in priority order: on fire (7-day streak), night owl, need coffee, early bird, bookworm, explorer, weekend warrior, storyteller, moment chaser, regular |
| frequentlyFound | string[] | Up to 3 zone names, the student's most-posted campus zones in the last 30 days. Computed by the server, read-only |
| role | enum | student \| admin |
| isSuspended | boolean | True after a student report is decided as remove. Internal |
| tokenVersion | integer | Bumped on logout to invalidate old JWTs. Internal |

**Author (embedded summary):** `studentId`, `name`, `profilePhoto`.

**Post**

| Field | Type | Description |
|---|---|---|
| postId | integer | Unique post ID |
| studentId | integer | Author ID |
| author | Author | Embedded author summary |
| content | string \| null | Caption or text, max 300 chars |
| imageFront | string (URL) \| null | Front camera image |
| imageBack | string (URL) \| null | Back camera image |
| timestamp | datetime | Publish time |
| isRemoved | boolean | True if taken down by moderation |
| isMoment | boolean | True if posted from the IBA Moment prompt |
| locationTag | LocationTag \| null | Optional zone |
| reactionCount | integer | Total reactions |
| commentCount | integer | Total comments |
| commentsEnabled | boolean | False when the author turned comments off; reactions still work |
| yourReaction | string \| null | The caller's own reaction, if any |

**Reaction:** `reactionId`, `postId`, `studentId`, `emoji` (heart | fire | laugh | wow | sad | clap).

**ZoneActivity (heat map):** `tagId`, `zoneName`, `postCount` (today's posts tagged with this zone).

**Comment:** `commentId`, `postId`, `studentId`, `author`, `text` (max 300 chars), `timestamp`.

**Highlight:** `highlightId`, `title` (max 30 chars), `coverThumbnail` (first visible post), `posts` (items of `{ postId, thumbnail }`).

**Report:** `reportId`, `targetType` (post | student), `postId` or `studentId`, `reportedBy`, `reason` (max 200 chars), `createdAt`, status (open | ignored | removed, internal), decided by and at (internal).

**LocationTag:** `tagId`, `zoneName`.

**Event:** `eventId`, `title` (max 100 chars), `description` (max 1000 chars) \| null, `startsAt`, `endsAt` \| null, `zone` (LocationTag) \| null, `society` (name) \| null, who added it (internal).

**FaqItem:** `question`, `answer`. **Feedback (internal):** `studentId`, `rating` (1-5) \| null, `message` \| null.

**SpottedEntry:** `student` (Author), `tagId`, `zoneName`, `since`, `expiresAt` (since + 2 hours).

**MomentWindow (internal):** one per student per campus day: `opensAt`, `closesAt` (opensAt + 2 minutes), when the push was sent (`notifiedAt`).

**DeviceToken:** `token`, `platform` (android | ios).

**Page (list wrapper):** `isMore` (boolean), `items` (array).

**Error:** `code` (integer, HTTP status), `message` (string).
