API.md

Mushukistan API — Canonical MVP Specification

Version: 1.0 (MVP)
Base URL: /api/v1

Introduction
------------
This document is the canonical, human-readable API specification for the Mushukistan MVP. It describes each endpoint in sufficient detail for a backend engineer to implement FastAPI controllers, Pydantic models, and SQLAlchemy repositories without making additional design decisions.

Global response envelope
------------------------
Success example:
{
  "success": true,
  "data": ...
}

Error example:
{
  "success": false,
  "error": {
    "code": "CAT_NOT_FOUND",
    "message": "Cat not found.",
    "details": { ... optional validation or debug info ... }
  }
}

Use this envelope consistently across all endpoints. Successful responses return HTTP 200/201/204 as appropriate. Error responses use appropriate HTTP status codes alongside the envelope.

Authentication
--------------
- Mechanism: JWT access token in Authorization header: "Authorization: Bearer <token>".
- Clients receive an opaque refresh/session token at login. Store it securely, use it only with `/auth/refresh` and `/auth/logout`, and never send it as a bearer token.
- Protected routes will return 401 with error.code = "UNAUTHORIZED" for missing/invalid token and 403 with "FORBIDDEN" for insufficient permissions.

Rate limiting (MVP guidance)
----------------------------
- Global conservative default: 60 requests / minute per authenticated user; 30 requests / minute per IP for anonymous endpoints.
- Stricter limits on heavy endpoints: image upload and auth endpoints should be limited to 10 req/min per user or IP.
- Return 429 with error.code = "RATE_LIMIT_EXCEEDED" and Retry-After header when limit exceeded.
- Forum: `POST /forum/topics` uses the upload bucket, `PATCH /forum/topics/{id}` its own per-user
  bucket (`RATE_LIMIT_FORUM_EDIT_PER_MINUTE`), public Forum reads the public-read bucket; topic
  creation also has an hourly per-account cap (see Feature: Forum).
- Link previews (`GET /link-preview/...`, crawlers only) use the public-read bucket.

Pagination format
-----------------
- Cursor-based format (preferred):
  Request: ?limit=20&cursor=<opaque_cursor>
  Response data wrapper for lists:
  {
    "success": true,
    "data": {
      "items": [ ... ],
      "next_cursor": "<opaque_cursor_or_null>",
      "limit": 20
    }
  }
- For simple endpoints where offset is acceptable use ?limit & ?offset as fallback.
- Cursor encodes ordering key(s) (e.g., created_at + id).

Sorting and filtering
---------------------
- Sorting options are provided per endpoint. Use explicit query param `sort` with documented choices.
- Filtering uses query params (e.g., status=needs_help, filter=recently_seen).

Pydantic models (naming convention)
----------------------------------
Models in FastAPI should follow these names (examples below). Each endpoint references request/response models.
- AuthRegister, AuthLogin, AuthLoginResponse
- UserPublic, UserProfile, UserUpdate
- CatCreate, CatUpdate, CatResponse, CatListItem
- PostCreateMultipart (multipart upload; the only way to create a post with photos), PostResponse, PostListItem
- FeedResponse
- CommentCreate, CommentResponse
- LikeResponse
- LeaderboardResponse
- ReportCreate, ReportResponse, ReportHandleRequest
- GenericListResponse[T]

Feature: Authentication
-----------------------
1) POST /api/v1/auth/register
- Purpose: Create a new user account.
- Auth: none
- Request model: AuthRegister
  Example request JSON:
  {
    "email": "user@example.com",
    "password": "P@ssw0rd1",
    "name": "Sardor",
    "preferred_language": "en",
    "accept_terms": true,
    "accept_privacy": true
  }
- Validation rules (AuthRegister):
  - email: required, RFC-5322 compatible, max 254 chars
  - password: required, min 8 chars, max 128 chars
  - name: required, non-blank, max 100 chars
  - preferred_language: optional, one of en|uz|ru, defaults to en
  - accept_terms: required true
  - accept_privacy: required true
- Response model: AuthRegisterResponse (201 Created)
  Example response:
  {
    "success": true,
    "data": {
      "email": "user@example.com",
      "verification_required": true,
      "dev_verification_token": "<development-only-token>"
    }
  }
- Error examples:
  - 400: {"success":false, "error":{"code":"INVALID_PAYLOAD","message":"Invalid register payload","details":{...}}}
  - A normalized-email duplicate returns the same 201 verification-shaped response as a new address and does not create another user. Do not expose whether an arbitrary email already has an account.
- Rate limit: auth endpoints stricter: 10 req/min per IP
- Notes:
  - Password stored hashed with Argon2 or bcrypt.
  - Password accounts must verify email before first login.
  - If a duplicate address is submitted, the generic response advises the user to check the inbox for next steps or sign in if they already have an account; no user row is created or changed.
  - `dev_verification_token` is exposed only in development builds for local testing.

2) POST /api/v1/auth/login
- Purpose: Login with email/password and receive JWT
- Auth: none
- Request model: AuthLogin
  Example:
  {"email":"user@example.com","password":"P@ssw0rd1"}
- Validation: email and password required
- Response model: AuthLoginResponse (200)
  Example response:
  {
    "success": true,
    "data": {
        "access_token": "eyJ...",
        "refresh_token": "<opaque-refresh-token>",
        "token_type": "Bearer",
      "expires_in": 3600,
      "user": {"id":"uuid","email":"user@example.com","name":"Sardor","preferred_language":"en","is_moderator":false}
    }
  }
- Errors:
  - 401: {"success":false, "error":{"code":"INVALID_CREDENTIALS","message":"Invalid email or password."}}
  - 401: {"success":false, "error":{"code":"EMAIL_NOT_VERIFIED","message":"Please verify your email."}}
- Rate limit: 10 req/min per IP

3) POST /api/v1/auth/resend-verification
- Purpose: Re-issue an email verification token for an unverified password account.
- Auth: none
- Request:
  {"email":"user@example.com"}
- Response model: ResendVerificationResponse (200)
  Example response:
  {
    "success": true,
    "data": {
      "email": "user@example.com",
      "verification_required": true,
      "dev_verification_token": "<development-only-token>"
    }
  }
- Errors:
  - 400 INVALID_PAYLOAD
  - 404 USER_NOT_FOUND is not required for MVP; unknown/ineligible accounts may return the same success shape with a null development token or a no-op implementation
- Notes: Production sends a real email through the configured Resend Email API settings.
  - Clients shall disable the resend action for 60 seconds after each resend request to prevent duplicate email bursts.

4) POST /api/v1/auth/verify-email
- Purpose: Confirm an account's email address; for a password account also sign in.
- Auth: none
- Request:
  {"token":"<verification-token>","password":"<account password>"}
  `password` (1-128 chars) is required for an account with a password and ignored otherwise.
- Response model: VerifyEmailResponse (200)
  Password account (signed in; the fields after `email` are the same as login):
  {
    "success": true,
    "data": {
      "verified": true,
      "email": "user@example.com",
      "access_token": "<jwt>",
      "refresh_token": "<opaque-refresh-token>",
      "token_type": "Bearer",
      "expires_in": 3600,
      "user": {"id":"uuid","email":"user@example.com","name":"Sardor","preferred_language":"ru","is_moderator":false}
    }
  }
  Account without a password (created with Google): only `verified` and `email`; no session.
- Errors:
  - 401 INVALID_VERIFICATION_TOKEN
  - 401 INVALID_CREDENTIALS (wrong password; the account stays unverified)
  - 404 USER_NOT_FOUND
  - 422 PASSWORD_REQUIRED (password account without `password`; the app then asks for it)
- Notes: The default expiry is 24 hours. A valid token can be replayed until expiry; with the
  password a replay signs in again. Tokens are not strictly single-use. Rate limit: 10 req/min per IP.

4a) POST /api/v1/auth/password-reset-requests
- Purpose: Email a password reset link (RET-03, `AUTH.md` section 2.6).
- Auth: none
- Request: {"email":"user@example.com"} (no other fields)
- Response (200), the same for every address, known or not, throttled or not:
  {"success": true, "data": {"accepted": true}}
  Development and test only: `data.dev_reset_token` carries the token and no email is sent.
- Errors: 422 VALIDATION_ERROR (malformed body), 429 RATE_LIMIT_EXCEEDED with Retry-After.
- Limits: 3 req/min per IP (`RATE_LIMIT_PASSWORD_RESET_PER_MINUTE`); per account 3 links an
  hour, 1 minute apart; 30 reset emails a day for the whole service. Over a per-account or
  daily limit the answer is still the success body above, and no email is sent.
- Notes: The email is sent after the response. An account without a password gets a "sign in
  with Google" email without a link. The link is `<PUBLIC_APP_BASE_URL>/reset-password?token=...`,
  valid once for 60 minutes (`PASSWORD_RESET_TOKEN_EXP_MINUTES`).

4b) POST /api/v1/auth/password-reset-confirmations
- Purpose: Set a new password with a reset token.
- Auth: none
- Request: {"token":"<reset-token>","new_password":"...","confirm_password":"..."}
- Response (200): {"success": true, "data": {"email": "user@example.com"}}
  No session is returned: every refresh session of the account is revoked, and the user signs
  in with the new password. The email is returned so the app can fill in Login.
- Errors:
  - 401 INVALID_RESET_TOKEN (unknown, used or expired token; inactive account; account
    without a password)
  - 422 VALIDATION_ERROR (password policy, `confirm_password` mismatch)
- Notes: Success also marks the email verified and uses up every other open link of the
  account. Rate limit: 10 req/min per IP.

5) POST /api/v1/auth/google
- Purpose: Login via Google id_token
- Identity key: verified Google `sub`, stored uniquely. Password and Google credentials belong to the same `users` row when linked.

- Auth: none
- Request: {"id_token":"<google-id-token>","accept_terms":true,"accept_privacy":true}
- Validation: id_token required
- Response: same as login
- Errors: 401 INVALID_GOOGLE_TOKEN
- Notes:
  - Validate token signature, issuer, expiry, `iat`, configured `aud`, applicable `azp`, `sub`, and `email_verified=true`.
  - Known sub resolves its original account even after the Google email changes.
  - New sub/no email match creates one Google-only user after legal acceptance.
  - A locked verified Gmail/Googlemail email match may bind automatically.
  - Other verified password-account collisions return 409 GOOGLE_PASSWORD_REQUIRED.
    Retry this endpoint with the same id_token and optional `password` (1-128 chars).
    The backend revalidates the token and password; a wrong password returns 401
    INVALID_CREDENTIALS. No account ID or email supplied by Flutter selects a target.
  - An unverified password account that never signed in and owns no content is taken over
    by the owner of an authoritative Google email (Gmail/Googlemail or hosted Workspace):
    the password is cleared, the sub bound, the email verified, and the response is a
    session (`AUTH.md` section 2.4, ADR-0029). Legal acceptance is required.
  - Other unverified accounts return 409 GOOGLE_ACCOUNT_UNVERIFIED without mutation; the
    owner of the address can reset the password (4a), which also verifies it.
  - Unbound passwordless external legacy rows, different bound subjects, and
    ambiguous matches fail closed with GOOGLE_IDENTITY_CONFLICT.
  - New external non-hosted emails remain locally unverified; Google login by sub
    still works. Current legal versions/timestamp are required and retained.

Account Security (authenticated)
--------------------------------
- GET /api/v1/auth/methods returns has_password, google_connected, email_verified.
  Current UI displays only email state and Change password when applicable.
- POST /api/v1/auth/change-password requires current_password, new_password,
  confirm_password, and accepts the caller's own `refresh_token`. Success: 204. Every other
  refresh session of the user is revoked (AZ-06); the session of the given refresh token is
  kept when it belongs to the user. Open password reset links are deleted.
- /auth/set-password and /auth/connect-google are removed (404). Old clients
  must update. There is no add-password, unlink, or password-removal operation.

6) POST /api/v1/auth/refresh
- Purpose: Exchange a valid refresh/session token for a new access token and renewed refresh session.
- Auth: none
- Request: {"refresh_token":"<opaque-refresh-token>"}
- Response: same as login
- Errors:
  - 401 INVALID_REFRESH_TOKEN
  - 403 ACCOUNT_DISABLED (`details: {"reason": "suspended"}` when a moderator suspended the
    account, QA P9)
- Notes: Sliding renewal keeps the same refresh token under the documented MVP policy; it is not one-time token rotation.

7) POST /api/v1/auth/logout
- Purpose: Logout; optional server-side token blacklist (not used in MVP)
- Auth: Bearer
- Request: optional {"refresh_token":"<opaque-refresh-token>"}
- Response: 204 No Content
- Errors: 401
- Notes: Backend revokes the supplied refresh session only when it belongs to the authenticated user; without a token it revokes all of that user's active sessions. Clients must drop local access and refresh tokens.

Feature: Users
--------------
1) GET /api/v1/users/me
- Purpose: Retrieve authenticated user's profile and aggregates
- Auth: Bearer required
- Response model: UserProfile
  Example response:
  {
    "success": true,
    "data": {
      "id": "uuid",
      "email": "user@example.com",
      "name": "Sardor",
      "avatar_url": "https://.../avatar.jpg",
      "bio": "Cat lover",
      "registered_at": "2026-07-01T10:00:00Z",
      "observation_count": 12,
      "total_likes_received": 45,
      "comment_count": 17,
      "preferred_language": "en",
      "allow_public_activity_view": true,
      "is_moderator": false,
      "friend_count": 4
    }
  }
- Errors: 401 UNAUTHORIZED
- Pydantic model: UserProfile
- Rate limit: standard (60 req/min)

2) GET /api/v1/users/{user_id}
- Purpose: Get public profile
- Auth: optional
- Path param: user_id (UUID)
- Response model: UserPublic
  Example:
{"success":true, "data": {"id":"uuid","name":"Sardor","avatar_url":"...","bio":"Cat lover","registered_at":"...","observation_count":12,"total_likes_received":45,"comment_count":17,"allow_public_activity_view":true,"friend_count":4,"friendship_status":"none"}}
- Public bio and aggregate likes received are included; private email, phone, Telegram, language, and account fields are excluded.
- `friend_count` (public, for everyone including anonymous viewers): the user's friends whose accounts are active (not deleted or suspended). The list of friends itself is never public.
- `friendship_status`: the signed-in viewer's relation to this user, `none|request_sent|request_received|friends`. Omitted for anonymous viewers and on the viewer's own profile. See docs/FRIENDS.md.
- Errors: 404 USER_NOT_FOUND
- Sorting/Filtering: none
- Rate limit: standard

3) PATCH /api/v1/users/me
- Purpose: Update profile fields
- Auth: Bearer required
- Request model: UserUpdate
  Example:
  {"name":"New Name","bio":"Updated bio","preferred_language":"uz","allow_public_activity_view":true}
- Validation: name max 100, bio max 1000, preferred_language in en|uz|ru, phone_number must be empty or an Uzbekistan phone number stored as `+998 XX XXX XXXX`, telegram_username must be empty or 5-32 letters/numbers/underscores.
- Response: updated UserProfile
- Errors: 400, 401, 422 INVALID_PHONE_NUMBER when phone_number is not an Uzbekistan number
- Pydantic model: UserUpdate
- avatar_url: no longer applied (2026-11-24). The profile photo changes only through `POST` / `DELETE /api/v1/users/me/avatar`, so it is always an image uploaded to our storage. For older clients the field is still accepted with any value and ignored when other fields are sent; a request whose only field is `avatar_url` returns 422 VALIDATION_ERROR. No released app version sends it.
- Response `avatar_url` (here and everywhere a user appears: self and public profile, post/comment authors, leaderboards, blocked users, reports): returned only when it points at our media storage (same scheme and host as the storage public URL and a media key path); any other stored value is returned as null. Stored rows are not modified.

3a) POST /api/v1/users/me/avatar
- Purpose: Replace the profile photo (multipart field `avatar`; same image rules as post photos). The previous avatar file is deleted after the change is saved.
- Auth: Bearer required
- Response: updated UserProfile
- Errors: 401, 413, 422 INVALID_IMAGE, 502 IMAGE_UPLOAD_FAILED

3b) DELETE /api/v1/users/me/avatar
- Purpose: Remove the profile photo; clients show initials instead.
- Auth: Bearer required
- Response: updated UserProfile without `avatar_url`. Removing when there is no photo is a no-op that still returns 200.
- Notes: `users.avatar_url` is set to NULL first; the file in object storage is deleted best-effort after commit (a failed delete only logs `removed_avatar_cleanup_failed`).
- Errors: 401

4) DELETE /api/v1/users/me
- Purpose: Delete the authenticated user's own account.
- Auth: Bearer required
- Response: 204 No Content
- Behavior:
  - anonymize account email and remove password hash, profile phone, avatar URL, name, bio, legal acceptance timestamps, and last login;
  - set `users.is_active = false`;
  - future requests with the same token are rejected as disabled;
  - delete the user's likes;
  - delete the user's post view records (view totals stay);
  - hide and anonymize owned posts, comments, and lost-pet posts;
  - remove pending Lost Pet owner follow-ups that can no longer be answered, retain completed follow-ups, and clear deleted-user links in Lost Pet contact history;
  - apply the same pending follow-up cleanup and history anonymization to Rehoming posts;
  - redact owned-post history descriptions, locations, and media URLs, and remove the deleted user from history actor links;
  - remove copied lost-pet phone numbers;
  - remove the user from cat creator, report reporter, and report handler links where possible;
  - attempt best-effort media cleanup for profile, post, and lost-pet media URLs.
- Errors: 401 UNAUTHORIZED, 403 ACCOUNT_DISABLED

5) POST /api/v1/users/account-deletion-requests
- Purpose: Start outside-the-app account deletion for users who cannot access the app.
- Auth: none
- Request:
  {"email":"user@example.com"}
- Response: 200 with a generic success response whether or not the email belongs to an account:
  {
    "success": true,
    "data": {
      "accepted": true,
      "message": "If an active Mushukistan account exists for this email address, a confirmation link will be sent."
    }
  }
- Behavior:
  - never reveals whether the email exists;
  - if an active account exists, issue a signed, time-limited account deletion token tied to that account and email address;
  - send a confirmation link to the account email address through the configured Resend email integration;
  - do not delete the account at request time.
- Rate limit: auth-style anonymous rate limit.

6) POST /api/v1/users/account-deletion-confirmations
- Purpose: Confirm outside-the-app account deletion after the user opens the emailed confirmation link.
- Auth: none
- Request:
  {"token":"<account-deletion-token>"}
- Response:
  {
    "success": true,
    "data": {
      "deleted": true,
      "message": "Account deletion has been confirmed."
    }
  }
- Behavior:
  - validate token signature, issuer, audience, expiration, not-before time, token type, subject user ID, and email claim;
  - reject invalid, expired, wrong-type, mismatched, missing, or already inactive accounts;
  - execute the same account deletion service used by DELETE /api/v1/users/me.
- Errors: 401 INVALID_ACCOUNT_DELETION_TOKEN, 410 ACCOUNT_ALREADY_DELETED
- Rate limit: auth-style anonymous rate limit.

7) POST /api/v1/users/{user_id}/block
- Purpose: Block another active user. Idempotent: repeating the call returns 204 again.
- Auth: Bearer required
- Response: 204 No Content
- Errors: 401 UNAUTHORIZED, 404 USER_NOT_FOUND, 422 VALIDATION_ERROR when blocking yourself
- Effect: the two users stop seeing and interacting with each other's content; see docs/BLOCKING.md.

8) DELETE /api/v1/users/{user_id}/block
- Purpose: Remove a block created by the current user. Idempotent; never removes a block created by the other user.
- Auth: Bearer required
- Response: 204 No Content

Owner contact details (lost-pet and adoption posts): owner_phone_number and owner_telegram_username are never returned to anonymous users or in list, feed, map and mine responses (they carry contact_available). Signed-in users obtain them with POST /api/v1/lost-pets/{id}/contact-reveal or POST /api/v1/adoption-posts/{id}/contact-reveal (200 {phone_number, telegram_username}; 401, 403 owner, 404 not active/blocked, 429 CONTACT_REVEAL_LIMIT with Retry-After; limits CONTACT_REVEAL_MAX_PER_DAY/WEEK). Clients send X-Contact-Mode: reveal; legacy clients without the header still receive contacts on detail responses within the same quota while CONTACT_LEGACY_DETAIL_ENABLED=true. Create no longer requires a consent field: the profile phone is the consent (lost pets: optional owner_phone_publication_consent, adoption: optional owner_contact_consent; an explicit false is refused). See docs/CONTACT_PRIVACY.md.

8a) POST /api/v1/auth/legal/accept (auth required): body {accept_terms, accept_privacy, terms_version, privacy_version}. Both flags must be true and the versions must equal the current ones (422 LEGAL_ACCEPTANCE_REQUIRED, 409 LEGAL_VERSION_MISMATCH with current_terms_version/current_privacy_version in details). Records the accepted versions and time and returns the user. User objects returned by login, google, refresh and users/me include legal_acceptance_required, current_terms_version and current_privacy_version; sign-in never fails because acceptance is outdated. See docs/CONTACT_PRIVACY.md.

8b) GET /api/v1/users/me/blocks
- Purpose: List users the current user has blocked, newest first.
- Auth: Bearer required
- Response: { items: [{ id, name, avatar_url, blocked_at }], limit }
- Notes: GET /api/v1/users/{user_id} also returns is_blocked_by_viewer (false for anonymous viewers).
- Blocking semantics for feed, comments, likes, contact and notifications are defined in docs/BLOCKING.md.

Friends (docs/FRIENDS.md)
- All endpoints need a Bearer token. Sending and accepting need an active, unsuspended target that neither user has blocked; otherwise 404 USER_NOT_FOUND. Withdrawing, declining and removing only change existing rows. Sending, accepting or declining for yourself is 422 VALIDATION_ERROR.
- Mutations return `FriendshipState` `{status, friend_count}`: the viewer's new relation to the other user and that user's public friend count.

9) POST /api/v1/users/{user_id}/friend-request
- Purpose: Send a friend request. Idempotent: a pending request or an existing friendship returns the current state again. If the other user already asked you, this accepts their request instead.
- Response: 200 FriendshipState (`request_sent`, or `friends` when it accepted theirs)
- Errors: 401, 404 USER_NOT_FOUND, 422 VALIDATION_ERROR (yourself), 429 FRIEND_REQUEST_RATE_LIMITED with `Retry-After` (seconds)
- Limits (per sender, counted over sent requests of any later status): FRIEND_REQUEST_LIMIT_PER_HOUR (default 20), FRIEND_REQUEST_LIMIT_PER_DAY (default 50) and FRIEND_REQUEST_LIMIT_PER_RECIPIENT_WEEK (default 3 requests to the same person in 7 days). An accepting call is never limited.
- Effect: the recipient gets a `friend_request` notification (in the app and as push).

10) DELETE /api/v1/users/{user_id}/friend-request
- Purpose: Withdraw your pending request. Idempotent. The recipient's `friend_request` notification is removed with it.
- Response: 204

11) POST /api/v1/users/{user_id}/friend-request/accept
- Purpose: Accept the request this user sent you. The sender gets a `friend_accepted` notification.
- Response: 200 FriendshipState (`friends`)
- Errors: 401, 404 USER_NOT_FOUND, 404 FRIEND_REQUEST_NOT_FOUND, 422 VALIDATION_ERROR

12) POST /api/v1/users/{user_id}/friend-request/decline
- Purpose: Decline the request this user sent you. Silent: the sender is not notified; their profile view of you shows `none` again, and a new request from them counts against the per-recipient weekly limit.
- Response: 200 FriendshipState (`none`)
- Errors: 401, 404 FRIEND_REQUEST_NOT_FOUND, 422 VALIDATION_ERROR

13) DELETE /api/v1/users/{user_id}/friend
- Purpose: End a friendship. Idempotent; the other user is not notified.
- Response: 204

14) GET /api/v1/users/me/friends?limit=50&cursor=...
- Purpose: The current user's friends, newest friendship first. Only the user can see this list; no endpoint returns another user's friends.
- Response: { items: [{ id, name, avatar_url, friends_since }], next_cursor, limit } (limit 1-100, default 50; opaque keyset cursor, 422 VALIDATION_ERROR when invalid). Suspended, deleted and blocked users are left out.

15) GET /api/v1/users/me/friend-requests?direction=incoming|outgoing&limit=50&cursor=...
- Purpose: Pending requests sent to the current user (`incoming`, default) or by them (`outgoing`), newest first.
- Response: { items: [{ id, name, avatar_url, requested_at }], next_cursor, limit }; `id` is the other person. Suspended, deleted and blocked users are left out.

Feature: Cats
-------------
1) POST /api/v1/cats
- Purpose: Create a Cat entity (user chooses new cat)
- Auth: Bearer required
- Request model: CatCreate
  Example:
  {
    "name": "Mittens",
    "status": "unknown",
    "approximate_age_smallyears": 3,
    "canonical_location": {"latitude":41.3, "longitude":69.25}
  }
- Validation (CatCreate):
  - name optional max 100
  - status one of healthy|injured|needs_help|adopted|unknown|feed
  - approximate_age_smallyears nullable, 0-60
  - canonical_location lat/lon required pair if present
- Response model: CatResponse (201)
  Example:
  {
    "success": true,
    "data": {
      "id":"uuid",
      "name":"Mittens",
      "status":"unknown",
      "cover_photo_url":"...",
      "canonical_location": {"latitude":41.3, "longitude":69.25},
      "created_at":"..."
    }
  }
- Errors: 400, 401
- Rate limit: standard
- Pydantic model: CatCreate, CatResponse
- Notes: Creating a Cat does not create an observation automatically.

2) GET /api/v1/cats/{cat_id}
- Purpose: Legacy/internal cat-record detail with aggregated stats and paginated observation history. A dedicated cat profile page is not required by the current MVP client.
- Auth: optional
- Path param: cat_id (UUID)
- Query params: limit, cursor, sort=latest|oldest (default latest)
- Response model: {
    id, name, status, cover_photo_url, first_seen_at, last_seen_at, total_observations, total_contributors, total_likes,
    observation_history: GenericListResponse[PostListItem]
  }
  Example response:
  {
    "success": true,
    "data": {
      "id":"...",
      "name":"Mittens",
      "status":"unknown",
      "cover_photo_url":"...",
      "first_seen_at":"2026-06-01T...",
      "last_seen_at":"2026-07-22T...",
      "total_observations": 12,
      "total_contributors": 5,
      "total_likes": 24,
      "observation_history": {
        "items": [ {postListItem}, ... ],
        "next_cursor": "...",
        "limit": 20
      }
    }
  }
- Errors: 404 CAT_NOT_FOUND
- Validation: cat_id must be UUID
- Pydantic models: CatResponse, PostListItem, GenericListResponse[PostListItem]

3) PATCH /api/v1/cats/{cat_id}
- Purpose: Update cat metadata
- Auth: Bearer required
- Authorization: only the creator of the cat record or a moderator may update it (others get 403); status and merged_into are moderator-only. `cover_photo_url` is not accepted (422, AZ-01); a cover arrives only as an uploaded file. See docs/CAT_EDITING.md.
- Request model: CatUpdate
  Example:
  {"name":"New Name","status":"healthy"}
- Validation: status must be enum
- Response: updated CatResponse
- Errors: 401, 403, 404
- Pydantic model: CatUpdate
- Notes: Merging two cats requires moderator action; set merged_into on source cat.

4) GET /api/v1/cats (search/list for map)
- Purpose: fetch cats by bounding box or nearby radius, with filters
- Auth: optional
- Query params (filters):
  - lat, lon, radius_meters (nearby)
  - bbox=minLon,minLat,maxLon,maxLat
  - filter: nearby|recently_seen|needs_help|recently_added
  - kind: observation|needs_help (optional recent map marker kind filter)
  - limit, cursor
- Sorting: by distance (if lat/lon provided), or last_seen_at desc
- Response: GenericListResponse[CatListItem]
  Example:
  {
    "success": true,
    "data": { "items": [ {catListItem}, ... ], "next_cursor": "...","limit":20 }
  }
- Validation: either radius OR bbox provided for geo queries; lat/lon ranges enforced
- Pydantic models: CatListItem
- Map pin picture: `preview_thumb_url` is the 480 px thumbnail of the first photo of the cat's
  latest post that this viewer may see (public, not deleted, author neither blocked nor
  suspended), the same post that sets `latest_post_kind`. It is `null` when that photo has no
  thumbnail; the full-size photo is never sent here.
- Notes: Use PostGIS queries. Default limit: 20, max 100.

Feature: Posts (Observations)
-----------------------------
1) POST /api/v1/posts
- Purpose: Create an observation. Photos arrive only as multipart uploads.
- Auth: Bearer required
- Request options:
  a) multipart/form-data with file:
  - photo/photos (one to five files) required
     - cat_id (uuid) OR new_cat object {name,status,canonical_location}; both are optional. Mobile clients omit cat_id and may send new_cat.name to name the automatically created cat. A newly created cat (named or unnamed) takes `new_cat.canonical_location` when supplied, otherwise the publication `location`; this is the point `GET /cats` uses for map (`bbox`) and nearby discovery.
     - description string (max 2000)
     - kind (`observation` or `needs_help`, defaults to `observation`)
     - status (cat_status, independent metadata when supplied)
     - location / latitude and longitude (optional; when supplied, both coordinates must be valid)
     - is_public boolean
  `photo_url` is not accepted, as JSON or as a multipart field: 422 VALIDATION_ERROR (AZ-01, 2026-12-05). It let a post reference another user's stored photo, which deleting that post's account then removed from storage. A JSON body cannot carry files, so a JSON create always fails with 400 or 422.
- Validation rules:
  - At least one photo file must be provided (400 INVALID_PAYLOAD otherwise)
  - observation uploads support up to 5 photos
  - If cat_id provided, must exist
  - If new_cat provided, validate per CatCreate
  - If neither cat_id nor new_cat is provided, create an unnamed cat with status `unknown` automatically
  - If new_cat is provided, create a new cat record for this observation; mobile clients do not search for or select an existing cat
  - latitude in [-90,90], longitude in [-180,180]
  - location may be omitted for a normal observation; it is required when `kind` is `needs_help`
  - nonblank description is required when `kind` is `needs_help` on create and update; it remains optional for normal observations (maximum 2000 characters)
  - photo file: content-type image/jpeg|image/png, size<=10MB
- Pydantic models: PostCreateMultipart (for docs), PostCreateJSON
- Example request (JSON variant):
  {
    "photo_url":"https://r2.example/buckets/abc.jpg",
    "kind":"observation",
    "description":"Saw this kitty near the market",
    "location": {"latitude":41.3, "longitude":69.2},
    "is_public": true
  }
- Example response (201):
  {
    "success": true,
    "data": {
      "id":"post-uuid",
      "cat_id":"...",
      "photo_url":"https://r2...",
      "thumb_url":"https://r2/...",
      "photo_urls":["https://r2..."],
      "description":"Saw this kitty...",
      "kind":"observation",
      "location": {"latitude":41.3, "longitude":69.2},
      "created_at":"2026-07-23T...",
      "like_count":0,
      "comment_count":0,
      "is_liked_by_me": false
    }
  }
- Errors:
  - 400 INVALID_PAYLOAD
  - 401 UNAUTHORIZED
  - 422 INVALID_IMAGE
  - 409 DUPLICATE_OBSERVATION
- Transactional notes: create the new cat (named when `new_cat.name` is supplied, otherwise unnamed) and post within one DB transaction, then update cat counters.
- Rate limit: image-upload stricter (10 req/min)

2) GET /api/v1/posts/{post_id}
- Purpose: retrieve a single post with author and cat summary
- Auth: optional
- Response: PostResponse
  Example:
  {
    "success": true,
    "data": {
      "id":"post-uuid",
      "cat": {"id":"cat-uuid","name":"Mittens","cover_photo_url":"..."},
      "author": {"id":"user-uuid","name":"Sardor","avatar_url":"..."},
      "photo_url":"...",
      "thumb_url":"...",
      "description":"...",
      "kind":"observation",
      "location": {"latitude":41.3,"longitude":69.2},
      "created_at":"...",
      "like_count": 5,
      "comment_count": 2,
      "is_liked_by_me": true
    }
  }
- Errors: 404 POST_NOT_FOUND
- Pydantic model: PostResponse

3) PATCH /api/v1/posts/{post_id}
- Purpose: update an observation owned by the authenticated user.
- Auth: Bearer required.
- Authorization: owner only; moderators do not receive an edit override.
- Mutable fields: description (max 2000), kind, status, location, is_public, and a complete replacement set of 1-5 photos. Switching to `needs_help` requires location. Cat association, author, counters, creation timestamp, and deletion metadata are immutable.
- Request: JSON for text/location/visibility changes, or multipart with 1-5 validated image uploads when replacing photos. Update requests do not accept arbitrary `photo_url` values.
- Response: PostResponse, including `updated_at`, `is_public`, and history-derived `is_edited`.
- Side effects: a changed update writes an atomic `post_history` version record. No-op updates do not create history. When an edit sets a new non-null location and the linked cat still has no `canonical_location`, the cat takes that location in the same transaction, but only if this post created the cat (same creation transaction, same author) and the cat is not deleted or merged. A cat that already has a location is never moved, and cats created separately or by another user are never changed (DEV-GAP-01).
- Errors: 401 UNAUTHORIZED, 403 FORBIDDEN, 404 POST_NOT_FOUND, 422 VALIDATION_ERROR.

4) DELETE /api/v1/posts/{post_id}
- Purpose: Soft-delete a post (owner or moderator)
- Auth: Bearer required
- Authorization: owner or moderator (403 otherwise)
- Request: none
- Response: 204 No Content (empty body) OR 200 with success envelope
- Errors: 401, 403, 404
- Side effects: decrement cat.total_observations, update counters transactionally, and append a `deleted` post-history audit event with the actor.

5) GET /api/v1/users/{user_id}/posts
- Purpose: list posts by a user
- Auth: optional
- Query: cursor, limit, sort=latest|oldest, kind=observation|needs_help (optional; omitted lists both kinds, any other value returns 422)
- Response: GenericListResponse[PostListItem]
- Pydantic: PostListItem
- Privacy: returns 403 ACTIVITY_PRIVATE when the target user has disabled public activity viewing, except for the owner and moderators.

6) GET /api/v1/users/{user_id}/comments
- Purpose: list comments by a user
- Auth: optional
- Query: cursor, limit, order=asc|desc
- Response: GenericListResponse[CommentResponse]
- Pydantic: CommentResponse
- Privacy: returns 403 ACTIVITY_PRIVATE when the target user has disabled public activity viewing, except for the owner and moderators.
- Forum replies carry `forum_topic_title` (the topic's title) so they can be found in "My comments"; it is null on other comments and in every other comment list.
- The profile's `comment_count` (`/users/me`, `/users/{id}`) is the number of items this list returns to the same viewer (E2E-09; `docs/COMMENT_COUNTS.md`).

6) GET /api/v1/cats/{cat_id}/posts
- Purpose: list posts for a cat (history)
- Auth: optional
- Query: cursor, limit, sort=latest|oldest
- Response: GenericListResponse[PostListItem]

Feature: Feed
-------------
1) GET /api/v1/feed
- Purpose: global feed with optional nearby filtering. The feed returns normal observation items, lost pet items, and adoption items.
- Auth: optional
- Query params:
  - cursor, limit
  - filter: recent|popular|nearby|adoption|friends (default recent). `friends` needs a Bearer token (401 UNAUTHORIZED without one) and returns public posts, lost-pet and adoption listings by the viewer's friends, newest first, with the same blocking and suspension rules as `recent`.
  - popular_period: all|day|month (used only with filter=popular; default all)
  - lat, lon, radius_meters (required if filter=nearby)
- Sorting options:
  - recent: all three item types, ordered by created_at desc, then item-type rank desc, then UUID desc
  - popular: observation items only, ordered by like_count desc, then created_at desc
  - nearby: geolocated observation and lost-pet items, ordered by distance asc, then created_at desc, item-type rank desc, and UUID desc; adoption items have no location and are excluded
- Response: GenericListResponse[FeedListItem]
- Observation items include `is_liked_by_me`, which is `true` only when the request includes a valid authenticated user token and that user has liked the post. Lost-pet and adoption items carry `like_count` and `is_liked_by_me` the same way (see Feature: Likes).
- Observation items expose `kind` directly. `needs_help` remains in the observation feed stream and has no ranking boost.
- Example response:
  {
    "success": true,
    "data": {
      "items": [
        {"item_type":"observation", ...postListItem},
        {
          "item_type":"lost_pet",
          "id":"uuid",
          "author":{"id":"user-uuid","name":"Sardor","avatar_url":null},
          "photo_url":"https://...",
          "thumb_url":"https://...",
          "photo_urls":["https://..."],
          "pet_name":"Mittens",
          "last_seen_location":{"latitude":41.3,"longitude":69.2},
          "additional_info":"Orange tabby, missing since evening.",
          "owner_phone_number":"+998 XX XXX XX XX",
          "owner_telegram_username":"sardor_dev",
          "comment_count":0,
          "like_count":0,
          "is_liked_by_me":false,
          "created_at":"..."
        },
        {
          "item_type":"adoption",
          "id":"uuid",
          "author":{"id":"user-uuid","name":"Sardor","avatar_url":null},
          "photo_url":"https://...",
          "thumb_url":"https://...",
          "photo_urls":["https://..."],
          "pet_name":"Mittens",
          "additional_info":"Friendly indoor cat looking for a new home.",
          "owner_phone_number":"+998 XX XXX XX XX",
          "owner_telegram_username":"sardor_dev",
          "comment_count":0,
          "like_count":0,
          "is_liked_by_me":false,
          "created_at":"..."
        }
      ],
      "next_cursor": "...",
      "limit": 20
    }
  }
- Validation: if filter=nearby require lat/lon and radius_meters<=5000 (MVP limit)
- Cursor contract for mixed `recent` and `nearby` feeds:
  - `cursor` is an opaque, versioned Base64URL token produced by the API; clients must not construct or alter it.
  - It records the active filter and the complete last global sort key. Nearby cursors also bind the latitude, longitude, and radius used for the first page.
  - The API applies a strict tuple boundary after the last item, so equal timestamps remain stable without duplicates or omissions.
  - Reusing a cursor with another filter or nearby search scope returns `422 VALIDATION_ERROR`.

Feature: Lost Pets
------------------
1) POST /api/v1/lost-pets
- Purpose: Create a lost pet post from the Add flow.
- Auth: Bearer required
- Request: multipart/form-data
  - photos: one or more image files
  - pet_name: required text, max 100 chars
  - last_seen_location: JSON string {"latitude":41.3,"longitude":69.2}
  - additional_info: optional text, max 2000 chars
  - owner_phone_publication_consent: optional boolean, sent only by older clients
- Validation:
  - authenticated user must have a non-empty phone_number on their profile
  - phone_number must use Uzbekistan format `+998 XX XXX XXXX`
  - pet_name is required
  - at least one photo is required
  - last_seen_location is required
  - the profile phone number is copied to the post for Contact Owner
  - consent: the profile phone is the consent. The current client sends no consent field (recorded as contact_consent_version 2). Older clients with the checkbox send `true` (version 1); an explicit `false` is refused (422). The phone and Telegram are copied into the post at creation; later profile changes do not change existing posts. See docs/CONTACT_PRIVACY.md.
  - photo files use the same image constraints as observation uploads
  - maximum 5 photos
- Response model: LostPetResponse (201)
- Errors:
  - 401 UNAUTHORIZED
  - 403 PHONE_NUMBER_REQUIRED
  - 422 INVALID_PHONE_NUMBER
  - 422 PHONE_PUBLICATION_CONSENT_REQUIRED (only for an explicit false)
  - 400 INVALID_PAYLOAD
  - 422 INVALID_IMAGE

2) GET /api/v1/lost-pets
- Purpose: List public lost pet posts.
- Auth: optional
- Query params: limit, cursor, lat, lon, radius_meters, bbox, valid_for_map
- Notes: `valid_for_map=true` returns unresolved public records created in the last 30 days for map markers. Older records remain available in feed/detail unless deleted or resolved. Viewport clients should use `GET /api/v1/lost-pets/map` for compact marker payloads.
- Response: GenericListResponse[LostPetListItem]

3) GET /api/v1/lost-pets/{lost_pet_id}
- Purpose: Retrieve one lost pet post with all photo URLs and contact phone number.
- Auth: optional
- Response: LostPetResponse
- Errors: 404 LOST_PET_NOT_FOUND

4) GET /api/v1/lost-pets/map
- Purpose: return compact public lost-pet markers for one visible map viewport.
- Auth: optional
- Query params: `bbox=minLon,minLat,maxLon,maxLat`, `limit` (max 100)
- Behavior: returns only unresolved, public, non-deleted records created in the last 30 days inside the bbox. The response excludes full-size photos, phone numbers, descriptions, and author data; open the detail endpoint for those fields.
- Map pin picture: `thumb_url` is the thumbnail of the record's first photo. The field is left out when that photo has no thumbnail.

5) POST /api/v1/lost-pets/{lost_pet_id}/contact
- Auth: Bearer required; only another user may contact an active Lost Pet owner.
- Behavior: record a contact event with pet, owner, contacting user and timestamp. Create one follow-up due one hour later only if that pet has no pending follow-up. Repeated contacts still record events.
- Response: 204. Resolved, unavailable and ownerless posts cannot be contacted.

6) GET /api/v1/lost-pets/follow-ups/due
- Auth: Bearer required.
- Response: due, unanswered follow-ups owned by the authenticated user (`id`, `lost_pet_id`, `pet_name`, `due_at`). No background delivery is used.

7) POST /api/v1/lost-pets/follow-ups/{follow_up_id}/answer
- Auth: Bearer required; only the Lost Pet owner may answer.
- Body: `{"answer":"yes"}` or `{"answer":"no"}`.
- Response: LostPetResponse. Yes sets `is_resolved=true`; No leaves it false. The follow-up is completed atomically and cannot be answered twice.

7a) PATCH /api/v1/lost-pets/{lost_pet_id}/resolution
- Auth: Bearer required; owner only.
- Request: `{"is_resolved":true}` to mark found, or `{"is_resolved":false}` to reopen.
- Behavior: locks the Lost Pet row. Resolving removes any pending follow-up; completed follow-ups and contact events remain. Reopening permits a later contact to start a new cycle. Repeated requests for the current state are safe.
- Response: LostPetResponse. Deleted posts cannot be reopened.

The public `GET /api/v1/lost-pets/{lost_pet_id}` remains available after resolution,
but omits `owner_phone_number`, `owner_telegram_username`, and
`last_seen_location` for anonymous and non-owner viewers. An authenticated owner
receives those fields for editing and reopening; `/mine` remains owner-only.
Active public Lost Pet detail and list responses retain their existing fields.

8) GET /api/v1/lost-pets/mine
- Auth: Bearer required.
- Query: limit, cursor.
- Response: the owner's public, non-deleted active and resolved Lost Pets, for the profile's Lost Pets section.

9) PATCH /api/v1/lost-pets/{lost_pet_id}
- Purpose: Update the owner's Lost Pet description, photos, last-seen location, or published phone/Telegram contact.
- Auth: Bearer required; owner only (403 otherwise). Guests receive 401.
- Request: JSON or multipart/form-data. Mutable fields are `pet_name`, `additional_info`, `last_seen_location`, `owner_phone_number`, and `owner_telegram_username`; multipart requests may replace `photos` with 1-5 image files.
- Resolution state, owner identity, visibility, counters, history, and timestamps are not writable. Updating a resolved Lost Pet leaves it resolved and preserves contact/follow-up history and any pending follow-up due time.
- Response: Updated LostPetResponse.

10) DELETE /api/v1/lost-pets/{lost_pet_id}
- Purpose: Soft-delete a Lost Pet (owner) or remove another user's Lost Pet (moderator).
- Auth: Bearer required; owner or moderator (403 `FORBIDDEN` otherwise, 404 `LOST_PET_NOT_FOUND` for unknown ids). Guests receive 401. Repeating the request on an already deleted post returns 204 for the owner or a moderator.
- Behavior: Set `deleted_at` and `deleted_by_id` (the acting user), remove any pending unanswerable follow-up, and retain contact events and completed follow-ups. The deleted record is omitted from public Feed, Map, and My Lost Pets queries.
- Response: 204.

The public Lost Pet list and mixed Feed contain only unresolved posts. Resolved posts remain accessible by detail ID and in the owner's profile history; Map already excludes them.

Feature: Adoption Posts
-----------------------
1) POST /api/v1/adoption-posts
- Purpose: Create an adoption post from the Add flow for a pet that needs a good home.
- Auth: Bearer required
- Request: multipart/form-data
  - photos: one or more image files
  - pet_name: required text, max 100 chars
  - additional_info: optional text, max 2000 chars
  - owner_contact_consent: optional boolean, sent only by older clients
- Validation:
  - consent: the profile phone is the consent. The current client sends no consent field (recorded as contact_consent_version 2). Older clients with the checkbox send `true` (version 1); an explicit `false` is refused (422). The phone and Telegram are copied into the post at creation; later profile changes do not change existing posts. See docs/CONTACT_PRIVACY.md.
  - authenticated user must have a non-empty phone_number on their profile
  - phone_number must use Uzbekistan format `+998 XX XXX XXXX`
  - pet_name is required
  - at least one photo is required
  - no location is accepted or required
  - the profile phone number is copied to the public post; the current rehoming form explains this without a mandatory publication checkbox
  - photo files use the same image constraints as observation uploads
  - maximum 5 photos
- Response model: AdoptionPostResponse (201)
- Errors:
  - 401 UNAUTHORIZED
  - 403 PHONE_NUMBER_REQUIRED
  - 422 INVALID_PHONE_NUMBER
  - 400 INVALID_PAYLOAD
  - 422 INVALID_IMAGE

2) GET /api/v1/adoption-posts
- Purpose: List active public adoption posts. Rehomed and deleted posts are excluded.
- Auth: optional
- Query params: limit, cursor
- Response: GenericListResponse[AdoptionPostListItem]

3) GET /api/v1/adoption-posts/{adoption_post_id}
- Purpose: Retrieve one public, non-deleted adoption post, including a rehomed archive record.
- Auth: optional
- Response: AdoptionPostResponse
- Errors: 404 ADOPTION_POST_NOT_FOUND

4) GET /api/v1/adoption-posts/mine
- Auth: Bearer required; returns only the owner's non-deleted posts, active and rehomed.

5) POST /api/v1/adoption-posts/{adoption_post_id}/contact
- Auth: Bearer required; only another user may contact an active post owner.
- Response: 204. Each accepted action stores a contact event. The first contact
  in a cycle creates one owner follow-up due one hour later.

6) GET /api/v1/adoption-posts/follow-ups/due
- Auth: Bearer required; lists only the owner's due, pending follow-ups.

7) POST /api/v1/adoption-posts/follow-ups/{follow_up_id}/answer
- Auth: Bearer required; only the owner may answer.
- Request: `{"answer":"yes"}` or `{"answer":"no"}`.
- Yes sets `is_resolved=true`; No leaves it false. Both complete the cycle.
- A repeated answer returns 409 `FOLLOW_UP_COMPLETED`.

7a) PATCH /api/v1/adoption-posts/{adoption_post_id}/resolution
- Auth: Bearer required; owner only.
- Request: `{"is_resolved":true}` to mark rehomed, or `{"is_resolved":false}` to reopen.
- Behavior: locks the post row. Resolving removes any pending follow-up; completed follow-ups and contact events remain. Reopening permits a later contact to start a new cycle. Repeated requests for the current state are safe.
- Response: AdoptionPostResponse. Deleted posts cannot be reopened.

The public `GET /api/v1/adoption-posts/{adoption_post_id}` remains available
after resolution, but omits `owner_phone_number` and
`owner_telegram_username` for anonymous and non-owner viewers. An authenticated
owner receives those fields for editing and reopening; `/mine` remains
owner-only. Active public responses retain their existing fields.

8) PATCH /api/v1/adoption-posts/{adoption_post_id}
- Auth: Bearer required; owner only.
- JSON or multipart mutable fields: pet_name, additional_info,
  owner_phone_number, owner_telegram_username; optional replacement photos.
- Resolution, ownership, timestamps, contact events, and follow-ups are immutable here.

9) DELETE /api/v1/adoption-posts/{adoption_post_id}
- Auth: Bearer required; owner or moderator (403 `ADOPTION_POST_FORBIDDEN`
  otherwise). Soft-deletes the post, records `deleted_by_id` and removes an
  unanswerable pending follow-up; completed history remains. Repeating the request
  on an already deleted post returns 204 for the owner or a moderator.

Feature: Places
---------------
1) GET /api/v1/places
- Purpose: fetch cat-support places for the map, sourced from free OpenStreetMap data and moderator/manual entries.
- Auth: optional
- Query params:
  - category: repeatable, one or more of pet_shop|veterinary|veterinary_pharmacy|shelter
  - lat, lon, radius_meters for nearby filtering
  - bbox=minLon,minLat,maxLon,maxLat for viewport filtering
  - map_only=true for compact marker fields; full details remain available from the detail endpoint
  - limit, default 100, max 200
- Response: GenericListResponse[PlaceListItem]
  Example response:
  {
    "success": true,
    "data": {
      "items": [
        {
          "id": "uuid",
          "name": "Vet Clinic",
          "category": "veterinary",
          "categories": ["veterinary", "pet_shop"],
          "location": {"latitude": 41.3, "longitude": 69.25},
          "address": "Tashkent",
          "phone": "+998 XX XXX XX XX",
          "phone_2": null,
          "instagram": "https://www.instagram.com/example/",
          "telegram": "https://t.me/example",
          "website": "https://example.com",
          "opening_hours": "Mo-Sa 09:00-18:00",
          "days_off": "sun",
          "description": "Public place details when available.",
          "source": "osm",
          "source_id": "node/123",
          "verified_at": null,
          "distance_meters": 320.5
        }
      ],
      "next_cursor": null,
      "limit": 100
    }
  }
- Validation:
  - category must be a supported place category.
  - `category` is the primary/backward-compatible category. `categories` is the full category list.
  - If radius_meters is provided, lat and lon are required.
  - If bbox is provided, it must be minLon,minLat,maxLon,maxLat.

2) GET /api/v1/places/{place_id}
- Purpose: retrieve full public details for one active place after a marker is opened.
- Auth: optional
- Response: PlaceListItem with contact, hours, description, source, and location fields when available.
- Errors: 404 PLACE_NOT_FOUND
- Notes:
  - Free source tags: amenity=veterinary, shop=pet, amenity=animal_shelter, animal_shelter=cat, animal_boarding=cat.
  - Read phone from `phone`, `contact:phone`, `mobile` or `contact:mobile`.
  - Do not call public Overpass from every mobile client. Import/cache places through backend storage and expose them through this endpoint.
  - Manual Excel/CSV imports use the same `places` table, `place_category_links`, and `manual` source. Optional contact fields are omitted from the response when null.
  - Supported manual import type aliases: `pet store`/`pet shop` -> `pet_shop`, `veterinary clinic`/`veterinary`/`vet` -> `veterinary`, `veterinary pharmacy`/`veterinary_pharmacy`/`vet pharmacy` -> `veterinary_pharmacy`, `animal shelter`/`shelter` -> `shelter`.
  - Combined manual types use comma-separated aliases, for example `pet store,vet` -> `["veterinary","pet_shop"]`.

Feature: Comments
-----------------
1) POST /api/v1/posts/{post_id}/comments
- Purpose: create a comment on a post
- Auth: Bearer
- Request model: CommentCreate
  Example:
  {"content":"So cute! Hope it's OK.","parent_comment_id":null}
- Validation: content required, max 1000 chars; `parent_comment_id` is optional and must reference a comment on the same target post
- Response: CommentResponse (201)
  Example:
  {
    "success": true,
    "data": {
      "id":"comment-uuid",
      "post_id":"post-uuid",
      "parent_comment_id":null,
      "user": {"id":"user-uuid","name":"Sardor"},
      "content":"So cute!",
      "created_at":"...",
      "edited_at":null,
      "edit_until":"..."
    }
  }
- Side effects: increment post.comment_count; replies use the same counter and retain their parent relationship
- Errors: 400, 401, 404
- Pydantic: CommentCreate, CommentResponse

2) GET /api/v1/posts/{post_id}/comments
- Purpose: list comments for a post
- Auth: optional
- Query: cursor, limit, order=asc|desc (default asc)
- Response: GenericListResponse[CommentResponse]
- The response is a flat page of comments with `parent_comment_id`; clients build the nested conversation tree.
- Every comment response (all comment lists, Forum replies, `/users/{id}/comments`, create and
  edit) carries `like_count` and `is_liked_by_me` (see Feature: Likes).

3) POST /api/v1/lost-pets/{lost_pet_id}/comments
- Purpose: create a comment on a lost pet post
- Auth: Bearer
- Request/response: same shape as post comments, with `lost_pet_id` populated and `post_id` null.

4) GET /api/v1/lost-pets/{lost_pet_id}/comments
- Purpose: list comments for a lost pet post
- Auth: optional
- Query: cursor, limit, order=asc|desc (default asc)
- Response: GenericListResponse[CommentResponse]

5) POST /api/v1/adoption-posts/{adoption_post_id}/comments
- Purpose: create a comment on an adoption post
- Auth: Bearer
- Request/response: same shape as post comments, with `adoption_post_id` populated and `post_id` null.

6) GET /api/v1/adoption-posts/{adoption_post_id}/comments
- Purpose: list comments for an adoption post
- Auth: optional
- Query: cursor, limit, order=asc|desc (default asc)
- Response: GenericListResponse[CommentResponse]

6a) POST and GET /api/v1/forum/topics/{topic_id}/comments
- Forum replies: same shape as post comments, with `forum_topic_id` populated and the other
  targets null. See Feature: Forum.

7) DELETE /api/v1/comments/{comment_id}
- Purpose: soft-delete a comment (owner or moderator)
- Auth: Bearer
- Response: 204 No Content
- Errors: 401,403,404
- Side effects: decrement the target comment counter. The deletion actor is
  retained for moderation/audit purposes and deleted comments are excluded
  from normal comment lists.

8) PATCH /api/v1/comments/{comment_id}
- Purpose: edit the author's comment while it is inside the configured edit window
- Auth: Bearer; only the comment author may edit (moderators cannot edit another user's comment)
- Request: `{"content":"Updated text"}`; unknown fields are rejected
- Response: CommentResponse (200), with `edited_at` set after a real change
- Edit window: `COMMENT_EDIT_WINDOW_MINUTES` (default `30`). A comment is editable
  only while database age is strictly less than the configured duration; at the
  exact boundary (`age >= duration`) the API returns `403 COMMENT_EDIT_WINDOW_EXPIRED`.
- Errors: 401,403,404,422

Feature: Likes
---------------
1) POST /api/v1/posts/{post_id}/likes
- Purpose: like a post
- Auth: Bearer
- Request: none
- Response: LikeResponse (200 or 201)
  Example:
  {"success": true, "data": {"liked": true, "like_count": 10}}
- Errors:
  - 401 UNAUTHORIZED
  - 404 POST_NOT_FOUND
  - 409 ALREADY_LIKED -> {"success": false, "error": {"code":"ALREADY_LIKED","message":"User already liked this post."}}
- Pydantic: LikeResponse
- Side effects: insert into likes table and increment posts.like_count transactionally

2) DELETE /api/v1/posts/{post_id}/likes
- Purpose: remove a like
- Auth: Bearer
- Response: 204 No Content or 200 with updated like_count
- Behavior: idempotent; deleting non-existing like returns 204

3) Likes on lost-pet posts, adoption posts, Forum topics and comments (migration `20261216_0042`)
- `POST` and `DELETE` on:
  - `/api/v1/lost-pets/{lost_pet_id}/likes` (404 `LOST_PET_NOT_FOUND`)
  - `/api/v1/adoption-posts/{adoption_post_id}/likes` (404 `ADOPTION_POST_NOT_FOUND`)
  - `/api/v1/forum/topics/{topic_id}/likes` (404 `FORUM_TOPIC_NOT_FOUND`)
  - `/api/v1/comments/{comment_id}/likes` (404 `COMMENT_NOT_FOUND`): comments on any publication,
    Forum replies included
- Contract: the same as cat posts. Bearer required (401 otherwise). POST answers 200 with
  LikeResponse `{"liked": true, "like_count": n}`; a repeated POST is 409 `ALREADY_LIKED` (clients
  treat it as success); DELETE is idempotent (204, also when there is no like).
- Who can like: the target must be visible to the viewer under its read path, otherwise the 404
  above. Lost-pet and adoption posts: public and not deleted; resolved (found) and rehomed posts
  stay readable by id, so they can still be liked. Forum topics: not deleted. Comments: not
  deleted, and their publication visible to the viewer (for a cat post: public with a visible cat,
  or the viewer is its author or a moderator). A block in either direction with, or a suspension
  of, the target's author (for a comment also its publication's author) answers 404
  (docs/BLOCKING.md). Authors may like their own items, as with cat posts.
- Unlike skips the block and suspension checks, so a like can always be retracted; a deleted
  or hidden target still answers 404, as for cat posts.
- Side effects: insert into (delete from) the target's like table and add (subtract) 1 to the
  target's stored `like_count` in the same transaction. No notification is sent for a like.
- Read side: every response that returns these objects carries `like_count` (stored, global: it
  includes likes of users the viewer blocked) and `is_liked_by_me` (false without a token):
  lost-pet and adoption lists, details, `/mine` and their Feed items, Forum topic lists and
  pages, and every comment response.
- Analytics (server-side, PostHog, no ids or text): `post_liked {like_target}` for every
  publication like, `like_target` one of `post`, `lost_pet`, `adoption_post`, `forum_topic` (cat
  posts send `post`); `comment_liked {comment_target}` with the kind of publication the comment
  belongs to (`post`, `lost_pet`, `adoption_post`, `forum_topic`). Unlikes and rejected likes send
  nothing.

Feature: Post views
-------------------
1) POST /api/v1/posts/{post_id}/views
2) POST /api/v1/lost-pets/{lost_pet_id}/views
3) POST /api/v1/adoption-posts/{adoption_post_id}/views
- Purpose: record that a person opened the post (ADR-0024). Clients call it once when a post page opens.
- Auth: optional. Guests send `X-Viewer-Id: <random per-install UUID>`; a missing or non-UUID value is not counted.
- Request: none
- Response: PostViewResponse (200)
  Example:
  {"success": true, "data": {"view_count": 12, "counted": true}}
- Behavior: each signed-in account and each guest id counts once per post; the author's own views and
  guests without an id return `counted: false`. Visibility follows the matching detail endpoint
  (blocked, hidden, deleted -> 404).
- Errors: 404 POST_NOT_FOUND / LOST_PET_NOT_FOUND / ADOPTION_POST_NOT_FOUND, 422
- Side effects: insert into post_views and increment the post's view_count in one transaction
- Feed, list and detail items of all three kinds include `view_count`.

4) POST /api/v1/views/seen
- Purpose: record Feed cards the viewer saw on screen (ADR-0024). Clients queue seen cards and send
  them together; seeing a card and opening the post are the same view.
- Auth: optional, with the same `X-Viewer-Id` rule as above.
- Request:
  {"items": [{"kind": "post" | "lost_pet" | "adoption", "id": "uuid"}]}
  1 to 20 items; repeated items are counted once.
- Response: PostViewBatchResponse (200)
  Example:
  {"success": true, "data": {"items": [{"kind": "post", "id": "uuid", "view_count": 12, "counted": true}]}}
- Behavior: the same counting rules as opening a post. Items the viewer may not see (missing,
  hidden, deleted, blocked) are left out of `items` instead of failing the request.
- Errors: 422 (empty list, more than 20 items, unknown kind, invalid id)
- Side effects: as above, for each counted item, in one transaction

Feature: Saved posts
--------------------
A signed-in user can save other users' cat posts (`kind=observation`) and see them in a
private list. Needs-help posts, Lost Pets and Adoption posts cannot be saved.

1) POST /api/v1/posts/{post_id}/saved
- Purpose: add a post to the caller's saved posts. Idempotent: saving again succeeds.
- Auth: required
- Response: 204 No Content
- Errors: 404 POST_NOT_FOUND (missing, deleted, hidden or blocked author),
  422 POST_NOT_SAVEABLE (not a cat post), 422 CANNOT_SAVE_OWN_POST

2) DELETE /api/v1/posts/{post_id}/saved
- Purpose: remove a post from the caller's saved posts. Idempotent, also for deleted posts.
- Auth: required
- Response: 204 No Content

3) GET /api/v1/users/me/saved-posts
- Purpose: the caller's saved posts, most recently saved first. Private to the caller.
- Auth: required
- Query params: limit (1-100, default 20), cursor
- Response: GenericListResponse[PostListItem] (same items as GET /users/{id}/posts)
- Only posts the caller can still see are listed: deleted, private, hidden-cat and
  blocked-author posts drop out (and return if they become visible again).
- Post list, feed and detail items include `is_saved_by_me` (always false for guests).

Feature: Leaderboards
---------------------
1) GET /api/v1/leaderboards/{type}
- Purpose: retrieve leaderboard
- Auth: optional
- Path param: type in [most_active, most_popular]
- Query params: period=day|week|month|all (default month), limit
- Response: LeaderboardResponse
  Example:
  {
    "success": true,
    "data": [
      {
        "rank": 1,
        "user": {"id": "u1", "name": "Alice", "avatar_url": null},
        "observation_count": 37,
        "like_count": 184
      },
      {"rank":2,...}
    ]
  }
 - Notes: For MVP compute on read for small datasets; include optional leaderboard_cache for later optimization.
 - Definition:
   - most_active: count of eligible public observations/posts created in the selected period
   - most_popular: total likes received by eligible public observations/posts created in the selected period
   - both metrics are returned separately; the ranking type determines which metric is sorted and displayed
   - eligible posts are public and not deleted, and belong to active, non-deleted, non-merged cats
   - deterministic tie-breaking: the selected metric descending, then user ID ascending
- Pydantic: LeaderboardResponse

Feature: Feedback
-----------------
1) POST /api/v1/feedback
- Purpose: a signed-in user sends product feedback to the developer
- Auth: Bearer (active account)
- Request model: FeedbackCreate
  Example:
  {
    "category":"bug",
    "message":"The map freezes when switching between tabs.",
    "platform":"android",
    "app_version":"0.1.0+8"
  }
- Validation: category in bug|suggestion|other; message 10-2000 characters after trimming; platform optional, web|android; app_version optional, up to 32 characters; unknown fields are rejected
- Response: FeedbackResponse (201) containing only id, category, created_at
- Errors: 401, 403 (disabled account), 422 (validation), 429 `FEEDBACK_RATE_LIMITED` with a Retry-After header (more than FEEDBACK_RATE_LIMIT_PER_HOUR submissions, default 3, in a rolling hour per user)
- Notification: after the row is committed, a best-effort Telegram message is sent to the developer in a background task. A missing or failing Telegram configuration never affects the response or the stored feedback.
- There are no read, list, update or delete endpoints; feedback is read directly from the database and in Telegram.

Feature: Forum (ADR-0026)
-------------------------
Topics in five fixed categories; replies are comments with `forum_topic_id` (see Feature:
Comments). Free chat is an external Telegram group served as a link. Blocking follows
`docs/BLOCKING.md`: topics and replies of a user who has a block with the viewer, in either
direction, are hidden and interactions answer 404 like a missing topic.

1) GET /api/v1/forum/meta
- Auth: none
- Response: `{"categories":["health","food_care","behavior","street_cats","about_app"],"chat_url":"https://t.me/mushukistan_chat"}`.
  `chat_url` comes from the setting `FORUM_CHAT_URL` (default `https://t.me/mushukistan_chat`,
  empty or an `https://` link); it is `null` when the setting is empty and the client hides the
  chat card. Category labels are localized in the client.

2) GET /api/v1/forum/topics?category=&mine=&unanswered=&limit=&cursor=
- Auth: optional (a token applies the viewer's blocks)
- Query: `category` one of the five keys (422 otherwise), `limit` 1-50 (default 20), opaque `cursor`
- `mine=true`: only the viewer's own topics in every category (or the given one), same order and
  cursor; blocks do not hide them; 401 without a token (UX-01, the "Forum" tab of "My posts").
- `unanswered=true` (UX-07, "Без ответов"): only topics with no live reply from anyone other than
  their author (the author's own follow-up is not an answer; a deleted reply no longer counts).
  Pinned topics are left out. Combines with `category`; blocks apply as usual. Order: `created_at`
  desc, then id desc, with its own cursor format (a cursor of the other order is refused with 422).
  Ignored together with `mine=true`.
- Order: pinned topics first, then `last_activity_at` desc, then id desc. A reply moves its topic
  up, so a topic can move between pages while a reader pages through the list.
- Response: GenericListResponse[ForumTopicListItem]: `id`, `category`, `title`, `preview` (first
  200 characters of the text), `author` (`id`, `name`, `avatar_url`; null for a deleted account),
  `thumb_url` (first photo), `photo_count`, `is_pinned`, `reply_count`, `last_activity_at`,
  `created_at`, `edited_at`, `like_count`, `is_liked_by_me`. `reply_count` is the number of replies
  the same viewer gets from the reply list (`docs/COMMENT_COUNTS.md`). Likes: see Feature: Likes.

3) POST /api/v1/forum/topics
- Auth: Bearer
- Request: multipart form `category`, `title` (1-120 characters after trimming), `body`
  (1-5,000), `photos` (0-3 JPEG/PNG files, 10 MB each). Optional UUID `Idempotency-Key` header:
  the same publication protocol as posts (`docs/PUBLICATION_RELIABILITY.md`, operation
  `target_kind = forum_topic`).
- Response: ForumTopicResponse (201): the list fields plus `body` and `photos`
  (`[{photo_url, thumb_url}]`).
- Errors: 400 `INVALID_PAYLOAD` (more than 3 photos), 401, 409 publication codes, 413, 422
  `VALIDATION_ERROR` / `INVALID_IMAGE`, 429 `FORUM_TOPIC_RATE_LIMITED` with `Retry-After` when the
  account created `FORUM_TOPIC_CREATE_LIMIT_PER_HOUR` topics (default 5) in the last rolling hour.
  Moderators are exempt from that cap (to seed starter topics). The request also counts in the
  upload rate-limit bucket.

4) GET /api/v1/forum/topics/{topic_id}
- Auth: optional. Response: ForumTopicResponse. 404 `FORUM_TOPIC_NOT_FOUND` for a missing,
  deleted or blocked topic.

5) PATCH /api/v1/forum/topics/{topic_id}
- Auth: Bearer; only the author (moderators cannot edit another user's topic)
- Request JSON: any of `category`, `title`, `body` (same limits; explicit null or empty is 422;
  unknown fields such as `photos` are rejected). Photos cannot be changed in this version.
- Response: ForumTopicResponse with `edited_at` set after a real change. Does not change
  `last_activity_at`.
- Errors: 401, 403, 404, 422; 429 from the per-user `RATE_LIMIT_FORUM_EDIT_PER_MINUTE` bucket
  (default 10).

6) DELETE /api/v1/forum/topics/{topic_id}
- Auth: Bearer; the author or a moderator. Soft delete; repeating it is a no-op (204). A moderator
  deletion creates the existing `publication_removed` notification for the author
  (`target_kind = forum_topic`).

7) POST /api/v1/forum/topics/{topic_id}/pin and DELETE /api/v1/forum/topics/{topic_id}/pin
- Auth: Bearer, moderators only (403 otherwise). Both are idempotent and return ForumTopicResponse.

8) GET/POST /api/v1/forum/topics/{topic_id}/comments
- Replies. Same request, response, pagination, editing (`PATCH /comments/{id}`) and deletion
  (`DELETE /comments/{id}`) as post comments, with `forum_topic_id` populated. A new reply adds 1
  to the topic's stored `reply_count` and sets `last_activity_at` to now; deleting a reply lowers
  the count but does not lower `last_activity_at`. Notifications: a top-level reply notifies the
  topic author (`comment`), a reply to a reply notifies the parent-comment author (`reply`),
  never the actor; both use the existing comment/reply settings.

Analytics (server-side, PostHog): `forum_topic_created {category, photo_count}`,
`forum_reply_created {category, is_reply_to_reply}`, and `comment_created
{comment_target: "forum_topic"}` for each reply. No text or personal data.

Feature: Analytics (client events, ADR-0027)
--------------------------------------------
1) POST /api/v1/analytics/events
- Purpose: product events from the apps, forwarded to PostHog through a whitelist
- Auth: optional Bearer. Signed in, events are attributed to the account; otherwise to the PostHog
  distinct id `install:<install_id>` (never a bare UUID, so it cannot be an account id).
  An expired or invalid token only makes the batch anonymous.
- Request:
  ```json
  {
    "install_id": "3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d",
    "events": [
      {"name": "forum_topic_viewed", "properties": {"category": "health"},
       "timestamp": "2026-12-04T10:00:00Z"}
    ]
  }
  ```
- Validation: `install_id` is a UUID; 1-20 events; names up to 64 characters; up to 8 properties,
  each a string (up to 64 characters) or a boolean. A client timestamp older than 24 hours or more
  than 5 minutes ahead is replaced by the server time. Unknown events and properties, and values
  outside each property's closed set, are dropped silently.
- Accepted events and properties (`EVENT_WHITELIST`): `app_opened {first_open, src}`,
  `feed_opened`, `map_opened`, `post_create_started {post_type}`,
  `post_create_abandoned {post_type, step}`, `post_publish_failed {post_type, reason}`,
  `notification_opened {type}`, `forum_opened`, `forum_topic_viewed {category}`,
  `forum_chat_link_opened`, `push_permission_prompted {context}`,
  `push_permission_answered {context, accepted, granted}`, `auth_gate_shown {trigger}`,
  `sign_up_started {method}`, `verification_shown`, `share_opened {target}`,
  `share_target_selected {target, channel}`, `content_shared {target, channel}`
  (`target` post|lost_pet|adoption_post|forum_topic, `channel`
  instagram_story|telegram|whatsapp|copy|system).
- Response: 204 for a well-formed body, whether or not analytics is configured; 422 for a malformed
  one. Rate limit: the telemetry bucket.
- Related headers on other requests: `X-Client-Platform` (`android`/`web`) and `X-App-Version`
  (`0.3.0+18`) tag every event of the request; `X-Install-Id` on `auth/login`, `auth/google`,
  `auth/register` and `auth/verify-email` links the installation's earlier events to the account.

Feature: Link previews (ADR-0034)
---------------------------------
For messenger crawlers only; see docs/LINK_PREVIEWS.md. nginx rewrites a known preview crawler's
request for `/posts/{id}`, `/lost-pets/{id}`, `/adoption-posts/{id}` or `/forum/topics/{id}` to
these routes; apps do not call them.

1) GET /api/v1/link-preview/{kind}/{id}
- `kind`: `posts`, `lost-pets`, `adoption-posts` or `forum-topics`; `id`: any string (a non-UUID
  gets the generic card, never 422).
- Auth: none. The Authorization header is ignored, so the answer is the same for every caller.
- Response: always 200, `Content-Type: text/html; charset=utf-8`,
  `Cache-Control: public, max-age=300`, `X-Robots-Tag: noindex`, no cookie, no JSON envelope. A
  small HTML page with `<title>`, `og:site_name` (Mushukistan), `og:locale` (ru_RU), `og:type`,
  `og:title`, `og:description`, `og:url` (the public page without the query string), `og:image` (the
  first photo, absolute; the homepage social image with `og:image:width`/`height` when there is no
  photo), `twitter:card` `summary_large_image`, `robots` `noindex`, a canonical link and a plain link.
- Visible publication: the same rules as the anonymous detail route of that kind. Title from
  structured fields only (cat name or «Кошка на Mushukistan»; «Кошке нужна помощь[: name]»; «Пропал
  питомец: name» / «Питомец нашёлся: name»; «name ищет дом» / «Нашёлся дом: name»; the Forum
  title cut to 100 characters); the description is a fixed sentence per type. Never contacts,
  coordinates, addresses, descriptions or the topic body.
- Missing, deleted, not public, removed cat, suspended author or invalid id: one identical generic
  card (`og:title` Mushukistan, `og:url` the site root).
- Rate limit: the public-read bucket.

Feature: Moderation
-------------------
1) POST /api/v1/reports
- Purpose: report inappropriate content
- Auth: Bearer
- Request model: ReportCreate
  Example:
  {
    "target_type":"post",
    "target_id":"post-uuid",
    "reason":"Contains graphic content",
    "metadata": {"screenshot_url":"https://..."}
  }
- Validation: target_type in post|comment|user|cat|lost_pet|adoption_post|forum_topic; target_id UUID; reason optional but recommended
- A `forum_topic` report can be resolved with the action `soft_delete_post`, which removes the topic like other publications; a reported forum reply is a `comment` (its preview subtitle is `forum_topic:<id>`).
- User-facing report reasons include `Child safety / exploitation`. The backend stores the selected reason as the existing free-text `reason` value so these reports enter the same moderation pipeline as other reports.
- Response: ReportResponse (201)
- Errors: 400, 401, 404 (if target not found)
 - Idempotency: duplicate open reports from the same reporter for the same target return the existing open report
- Pydantic: ReportCreate, ReportResponse

2) GET /api/v1/moderation/reports
- Purpose: moderators list reports
- Auth: Bearer + moderator role
- Query: status=open|resolved|dismissed, limit, cursor
- Response: GenericListResponse[ReportResponse]
- Errors: 401, 403

3) GET /api/v1/moderation/reports/{report_id}
- Purpose: moderators retrieve one report directly, including its target preview
- Auth: Bearer + moderator role
- Response: ReportResponse
- Errors: 401, 403, 404

4) PATCH /api/v1/moderation/reports/{report_id}
- Purpose: handle report and optionally take action
- Auth: Bearer + moderator
- Request model: ReportHandleRequest
  Example:
  {"status":"resolved","action":"soft_delete_post","note":"Removed spam","removal_reason":"spam"}
- Response: updated ReportResponse. Its `status`, `handled_by`, `handled_at` and target preview
  (`is_active`, `deleted_at`) reflect the committed decision, so they equal an immediately
  following GET of the same report.
- Errors: 401, 403, 404, 409 `REPORT_ALREADY_HANDLED` (the report is no longer open, for example
  after a concurrent decision by another moderator; nothing is changed)
- Side effects: any action (delete post, suspend user) must be recorded in an audit trail.
  `soft_delete_post` removes the reported publication of any kind: a post (Needs Help included),
  a lost-pet post or an adoption post. A target that is already deleted is left unchanged, so
  several reports about one publication cause one deletion. The report keeps `handled_by`,
  `handled_at` and a target preview with `deleted_at`; deleted targets cannot be reported again.
- Pydantic: ReportHandleRequest

5) DELETE /api/v1/moderation/posts/{post_id}
- Purpose: moderator deletes content
- Auth: Bearer + moderator
- Response: 204 No Content
- Side effects: set deleted_at and append a moderator-attributed `deleted` post-history event.

Moderator removals (any route above, posts included) notify the publication owner once with a
`publication_removed` notification (no actor, so the moderator is not revealed) and a push.
Owners deleting their own publication are not notified.

Removal reason (QA P9, migration `20261211_0041`): the moderator's category for the owner's notice,
one of `child_safety`, `inappropriate`, `harassment`, `spam`, `other` (the report form's
categories). It is optional, so moderator apps released before it keep working and the owner then
sees the generic text; any other value is 422 and nothing is removed.
- Direct deletion: `?removal_reason=<category>` on `DELETE /api/v1/posts/{id}`,
  `/moderation/posts/{id}`, `/lost-pets/{id}`, `/adoption-posts/{id}` and
  `/forum/topics/{id}`. Ignored when the owner deletes their own publication.
- Report decision: `"removal_reason"` in `ReportHandleRequest`, allowed only with
  `"action": "soft_delete_post"` (422 otherwise). The app preselects the report's own category.

Attribution (`deleted_by_id` on lost-pet and adoption posts, the `deleted` post-history actor and
`reports.handled_by`) lasts while the moderator's account exists. Deleting that account clears
these references, as the Privacy Policy describes ("removes the user as creator/reporter/handler
where possible"); the removal itself and its timestamps remain. Keeping a pseudonymous tombstone
reference instead would be a policy change and needs the owner's decision.

7) POST /api/v1/moderation/users/{user_id}/unsuspend
- Purpose: lift a moderator suspension (SEC-06). The account can sign in again and its content
  becomes visible again.
- Auth: Bearer + moderator
- Request: empty body
- Response: 204 No Content (also when the account is not suspended)
- Errors: 401, 403, 404 `USER_NOT_FOUND` (missing or deleted account)
- In a `user` report's target preview, `status` is `"suspended"` while the account is suspended,
  so clients show the action only then; a deleted account has `is_active: false` without it.

Suspended accounts (AZ-03): while an account is suspended, its posts, comments, Forum topics,
lost-pet and rehoming posts are left out of every list and their detail routes answer 404; its
contact numbers cannot be revealed (404); its leaderboard entry is hidden.

New reports (SEC-05) send an alert to the ops Telegram chat after the response; a repeated open
report does not.

6) GET /api/v1/moderation/posts/{post_id}/history
- Purpose: inspect immutable edit/deletion history for one post.
- Auth: Bearer + moderator required.
- Response: newest-first records with action, actor, timestamp, and before/after editable-field snapshots (including photo URLs).
- Errors: 401 UNAUTHORIZED, 403 FORBIDDEN, 404 POST_NOT_FOUND.

Common error response examples
------------------------------
- 400 INVALID_PAYLOAD
  {"success":false,"error":{"code":"INVALID_PAYLOAD","message":"Missing required field: email"}}
- 401 UNAUTHORIZED
  {"success":false,"error":{"code":"UNAUTHORIZED","message":"Missing or invalid Authorization header."}}
- 403 FORBIDDEN
  {"success":false,"error":{"code":"FORBIDDEN","message":"You do not have permission to perform this action."}}
- 404 NOT_FOUND
  {"success":false,"error":{"code":"POST_NOT_FOUND","message":"Post not found."}}
- 409 CONFLICT
  {"success":false,"error":{"code":"GOOGLE_IDENTITY_CONFLICT","message":"Google identity could not be connected."}}
- 422 VALIDATION_ERROR
  {"success":false,"error":{"code":"VALIDATION_ERROR","message":"Validation failed.","details":{"password":["too_short"]}}}
- 429 RATE_LIMIT_EXCEEDED
  {"success":false,"error":{"code":"RATE_LIMIT_EXCEEDED","message":"Too many requests."}}

Notification API (authenticated)
--------------------------------
- `GET /api/v1/notifications?limit=20&cursor=...`: newest-first keyset page. Items contain `id`, structured `kind` (`comment`, `reply`, `nearby_lost_pet`, `publication_removed`, `friend_request`, `friend_accepted`, `friend_post`), nullable actor name, `target_kind` (`post`, `lost_pet`, `adoption_post`, `forum_topic`, `user`), `target_id`, nullable `comment_id`, `created_at`, and nullable `read_at`. A `publication_removed` item also has nullable `removal_reason` (the
moderator's category, see Moderation; null for other kinds). Every item has nullable `target_title`:
the topic's title, the pet's name or the cat's name while the target exists (a removal notice names
the owner's own removed item), and nullable `snippet`: the first 120 characters of the comment or
reply ("…" when cut) while it and its publication exist (UX-02; computed when read, no migration).
The cursor is opaque. Deleted actors display generically; unavailable targets remain in history.
`friend_request` and `friend_accepted` point at the other person (`target_kind` `user`, `target_id` = actor);
`friend_post` points at a friend's new public post, lost-pet or adoption listing.
- `GET /api/v1/notifications/unread-count`: `{count}` for the current user.
- `POST /api/v1/notifications/{id}/read`: mark one of the caller's items read; 404 for another user's or missing item.
- `POST /api/v1/notifications/read-all`: mark unread items read, returning `{marked}`. Opening the inbox itself does not change read state.
- `GET/PATCH /api/v1/notifications/preferences`: owner-only status: categories `push_comments`, `push_replies`, `push_followups`, `inactivity_enabled` and `friend_posts_enabled` (all true for a new user; each can be switched with PATCH and the choice is kept; `friend_posts_enabled=false` stops `friend_post` notices both in the app and as push), `nearby_enabled`, private `alert_location`, and `push_available`. Every nearby enable/location upload must include `nearby_enabled=true`, `nearby_consent=true` (explicit disclosure acknowledgement), and an authorized `alert_location` pair. Without consent, enabling returns 422 `NEARBY_CONSENT_REQUIRED`; without a point, 422 `ALERT_LOCATION_REQUIRED`. `nearby_enabled=false` or `nearby_consent=false` removes the stored point. Nearby consent is never inferred from category normalization or OS permission. Automatic location writes/clears also send `expected_user_id`; a mismatch with the authenticated account returns 409 `SESSION_CHANGED` before any preference/location write, guarding account switches during token acquisition. These fields are never included in public profiles. Rollout compatibility: older installed clients may still submit the exact explicit save-point pair (`nearby_enabled=true` plus `alert_location`) without either new field. This retains their existing disclosure/owner-action contract. Bare enabling, point-only writes, explicit refusal, and modern automatic writes missing `nearby_consent=true` remain rejected; OS permission never implies consent.
- `POST /api/v1/notifications/activity`: coarse authenticated launch/resume signal; the server limits writes to once per 15 minutes. 204.
- `POST /api/v1/notifications/devices` and `POST /api/v1/notifications/devices/unregister`: body `{platform:"android",token:"..."}`. Registration may also include `previous_token` to replace an older token belonging to the same authenticated user atomically. These endpoints require the current user. Registration returns 503 until private FCM configuration is provisioned. Tokens are encrypted at rest, hashed for uniqueness, and never returned by public APIs.

The inbox works without Firebase. Android FCM payloads include only event kind, notification ID and allowlisted target identifiers; no contact details, full comment body, or precise coordinates. Due follow-ups and inactivity are push-only. The worker derives due follow-ups from existing records; it does not add an alternate follow-up API.

Implementation notes for backend engineers
------------------------------------------
- Use Pydantic models listed above to validate request/response shapes and generate OpenAPI later.
- Use SQLAlchemy + Alembic for schema from docs/DATABASE.md. Use GeoAlchemy2 for geometry columns.
- Keep controllers thin; business logic sits in application/use-case layer.
- Transactions: use DB transactions where multi-table consistency is needed (create post + update cat counters, likes insert + increment like_count).
- Publication creation supports optional UUID `Idempotency-Key` and owner-scoped
  `GET /api/v1/publication-operations/{key}`. Replays return the existing publication;
  conflicting payloads and active attempts return distinct 409 codes. Unknown commit
  outcomes preserve media. See `PUBLICATION_RELIABILITY.md` for recovery and legacy-client guarantees.
- Tests: implement unit tests for validation rules and integration tests for DB transactions.

Change log
----------
- 2026-07-23: Expanded API.md with full examples, validation, Pydantic model names and operational notes.
- 2026-12-02: Forum (ADR-0026): `/forum/meta`, `/forum/topics`, forum replies as comments, `forum_topic` report and notification targets.
- 2026-12-05: AZ-01: `POST /posts` no longer accepts `photo_url`; `POST`/`PATCH /cats` no longer accept `cover_photo_url`. Photos and covers arrive only as uploads.
- 2026-12-06: Audit batch 2: `POST /moderation/users/{user_id}/unsuspend`; report target `status: "suspended"`; suspended accounts' content is hidden; a cat with no visible post answers 404 and is not listed (except for its creator and moderators); cat totals count public posts only.
- 2026-12-04: Client analytics events (ADR-0027): `POST /analytics/events`, `X-Client-Platform`, `X-App-Version`, `X-Install-Id`.
- 2026-12-14: Map photo pins: `GET /cats` items carry `preview_thumb_url`; `GET /lost-pets/map` items carry `thumb_url`.
- 2026-12-16: Likes on lost-pet posts, adoption posts, Forum topics and comments (Forum replies included): `POST`/`DELETE /lost-pets/{id}/likes`, `/adoption-posts/{id}/likes`, `/forum/topics/{id}/likes`, `/comments/{id}/likes`; `like_count` and `is_liked_by_me` on those objects; `post_liked` gains `like_target`, new `comment_liked {comment_target}`.
- 2026-12-16: Link previews (ADR-0034): `GET /link-preview/{posts|lost-pets|adoption-posts|forum-topics}/{id}` returns an Open Graph HTML page for messenger crawlers (nginx routes them there); public-read bucket.
- 2026-12-16: Friends (docs/FRIENDS.md): friend request, accept, decline, cancel and remove endpoints; `GET /users/me/friends` and `/users/me/friend-requests`; `friend_count` on own and public profiles, `friendship_status` on public profiles; feed `filter=friends`; notification kinds `friend_request`, `friend_accepted`, `friend_post`, target kind `user` and preference `friend_posts_enabled`.
