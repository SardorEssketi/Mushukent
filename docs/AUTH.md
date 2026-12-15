AUTH.md

Mushukistan Authentication and Authorization (MVP)

Version: 1.0 (MVP)
Scope: Flutter Android/web app + FastAPI backend

1. Purpose
----------
This document defines the canonical authentication and authorization design for MVP. It aligns with `PROJECT_BIBLE.md`, `PRD.md`, `ARCHITECTURE.md`, `DATABASE.md`, and `API.md`.

MVP constraints:
- Authentication needs no Redis, RabbitMQ, or background worker. Notification push delivery has a separate PostgreSQL-backed Compose worker.
- No additional identity provider besides Google OAuth and email/password.
- Flutter web is available for the MVP production frontend.

2. Authentication Flows
-----------------------
2.1 Email/Password Registration
- Client submits name, email, password, and required Terms/Privacy acceptance.
- Backend validates payload and password policy.
- Backend creates user record with hashed password.
- Backend returns a verification-required response containing the email address and, only when `APP_ENV` is explicitly `development` or `test`, a verification token for local testing. `APP_ENV` defaults to `production` and unknown values stop startup, so a missing or mistyped value can never return tokens.
- A normalized-email duplicate returns the same public response shape and creates no second user; clients must not reveal whether an arbitrary address already has an account.
- Account remains inactive for password login until email verification is completed.

2.2 Email/Password Login
- Client submits email and password.
- Backend looks up user by normalized email.
- Backend verifies password hash.
- Backend rejects unverified users with `EMAIL_NOT_VERIFIED`.
- Backend issues a short-lived JWT access token and a refresh/session token.
- Android stores credentials in platform secure storage; web uses localStorage
  with a memory fallback. Only the access token is attached to protected requests.

2.3 Email Verification
- Client submits verification token received through email delivery.
- Backend validates token signature, issuer, audience, expiration, and token type.
- An account with a password must also send that password (AZ-04, owner decision 2026-12-06).
  Without it the answer is 422 `PASSWORD_REQUIRED`; a wrong password is 401
  `INVALID_CREDENTIALS` and the account stays unverified. A person who opens a link they did not
  ask for therefore cannot finish someone else's registration.
- With the right password the backend marks the user `email_verified = true`, records the
  sign-in and returns a session (the same tokens as login), so the user is signed in at once.
- An account without a password (created with Google) is verified by the token alone and gets
  no session: an emailed link never becomes a sign-in link. The app then says "sign in with
  Google".
- Verification tokens expire after 24 hours by default. Replay before expiry with the password
  signs in again; tokens are not strictly single-use.
- Development flow may expose the verification token in API responses for local testing; production must deliver the token by email provider only. Verification tokens are not logged.

2.4 Google OAuth Login
- The backend verifies signature, issuer, audience, applicable azp, expiry, iat,
  email, email_verified=true and a nonempty stable Google sub.
- A known sub signs in its original active user. A changed Google email never
  moves the subject or overwrites the stored Mushukistan email.
- For a new sub with no email collision, create one Google-only account after
  legal acceptance. Gmail/Googlemail and hosted Workspace email claims establish
  current email ownership; other Google emails remain locally unverified.
  Those Google-only users can still sign in by sub.
- For an email collision, lock and re-read the matching active user. Reject
  ambiguity, a different bound sub, or a changed stored email.
- An already verified Gmail/Googlemail account may bind automatically. These
  consumer addresses are treated as non-reassignable; do not canonicalize dots,
  plus aliases, or gmail.com/googlemail.com into a different email.
- A verified Workspace/custom-domain password account requires its current
  Mushukistan password in the same Google login request. The client asks once
  inside sign-in and reuses the token only in memory for that attempt. Every
  retry verifies the Google token again. Later Google sign-ins use sub directly.
- An unverified password account is claimed by Google only when all of these hold
  (AZ-04, ADR-0029): the Google email is authoritative (Gmail/Googlemail or a hosted
  Workspace domain), the account is active, unverified, has no bound sub, has a password,
  has never signed in (`last_login_at` is null) and owns no content (posts, comments, forum
  topics, lost-pet and adoption posts, cats it created, likes, saved posts, reports,
  feedback, publication operations). The claim binds the sub, clears the password someone
  else chose, marks the email verified, takes the Google name, records the legal
  acceptance sent with the request, deletes reset links, revokes refresh sessions, logs
  `unverified_account_claimed` (no personal data) and signs the user in, all in one
  transaction.
- Any other unverified account is not claimed: Google answers 409
  `GOOGLE_ACCOUNT_UNVERIFIED` ("finish email verification first, or reset your
  password"). A password reset (section 2.6) also verifies the address, so the mailbox
  owner can always recover it.
- Passwordless legacy Gmail/Googlemail rows with verified email follow the same
  bounded Gmail rule. External legacy rows without a bound sub need support;
  current ownership of a reassigned address does not prove historical ownership.
- No user rows are merged, deleted, or moved. Password hashes remain unchanged.
- Legal acceptance is displayed beside the Google action; the backend retains
  current versions and a timestamp, and does not rewrite unchanged acceptance.
- Token/password material is never logged. Google rejections log only status
  and error code. Both login methods use the same sessions.

2.5 Logout
- Client captures the current access and refresh tokens, deletes local
  credentials, then calls `POST /auth/logout` with the captured access token
  as Bearer proof and the refresh token when available. If the access token is
  expired, it may use the captured refresh token once to obtain access proof
  for revocation without storing the renewed credentials.
- Backend revokes the matching refresh session only when it belongs to the authenticated user, or all active refresh sessions for that user when no token is provided.
- Access-token blacklist remains out of MVP scope.

2.6 Password Reset (RET-03, owner decisions 2026-12-06)
- `POST /auth/password-reset-requests` with an email always answers the same success body,
  whether or not an account uses the address; the email is sent after the response
  (background task), so the answer time does not tell either.
- A link is created only for exactly one active account with that normalized email, and
  only within the limits: 3 per account per hour, 1 minute apart, and 30 reset emails per
  day for the whole service (counted from midnight UTC; the first refusal of the day logs
  `password_reset_daily_cap_reached`). The request route is also limited to 3 per minute
  per IP. A refused request still gets the same answer.
- An account without a password (Google-only) gets an email that says to sign in with
  Google; no link is created and no password can be set that way.
- The link (`/reset-password?token=...` on the web app) carries a random token
  (`secrets.token_urlsafe(32)`); only its SHA-256 hash is stored
  (`password_reset_tokens`). It works once and expires after 60 minutes. The web page
  moves the token out of the address bar into memory as soon as it opens.
- `POST /auth/password-reset-confirmations` with the token and the new password twice
  checks the password policy (section 7.3), then sets the password, marks the email
  verified, uses up every open link of the account, revokes every refresh session (all
  devices sign out) and logs `password_reset_completed`. A used, expired or unknown token,
  an inactive account, or an account without a password gets 401 `INVALID_RESET_TOKEN`.
- The app then opens Login with the email filled in and says that every device was signed
  out. Already issued access tokens stay valid until they expire (section 2.5).
- Reset records are deleted 24 hours after they were created (by the next request and by
  the notification worker) and when the account is deleted.
- Development (`APP_ENV` `development`/`test`) returns `dev_reset_token` in the answer and
  sends no email; production never returns it. Tokens and passwords are never logged;
  email logs name only the email domain.

3. JWT Strategy
---------------
3.1 Token Types
- Access token: Bearer JWT.
- Refresh/session token: opaque random token stored hashed server-side.

3.2 Signing
- Algorithm: HS256 for MVP simplicity.
- Signing secret stored in environment variable and never committed.
- Future: rotate to RS256 with key rotation when infra matures.

3.3 Required Claims
- `sub`: user UUID
- `exp`: expiration timestamp (UTC)
- `iat`: issued-at timestamp
- `nbf`: not-before timestamp
- `iss`: token issuer (backend service name)
- `aud`: token audience (`mushukistan-mobile`)
- `role`: `user` or `moderator`

3.4 Validation Rules
- Reject tokens with invalid signature.
- Reject expired tokens (`exp` in past).
- Reject tokens with invalid `iss` or `aud`.
- Reject tokens for deactivated users (`is_active = false`).

4. Token Lifetime
-----------------
- Access token lifetime: 60 minutes.
- Refresh/session lifetime: 30 days.
- Refresh uses sliding renewal and keeps the refresh token stable for MVP to avoid accidental sign-outs from stale tabs or clients.
- Clock skew tolerance: 60 seconds.
- Re-authentication is required only when the refresh/session token is expired, revoked, invalid, or the account is disabled/deleted.

Startup/session restore:
- public product UI renders independently of session restoration.
- valid access token -> restore the authenticated account without blocking public navigation.
- expired access token with valid refresh session -> silently refresh and persist renewed credentials.
- invalid/revoked/expired refresh session -> clear local auth state and continue as a guest; the
  app says the session expired (or that the account is suspended) and offers Login.
- a refresh refused while the app is in use (the API client deletes the credentials) -> the app
  shows Login over the current page with "session expired" and the email filled in; a sign-out
  in the app deletes the credentials too but has already left the signed-in state, so it shows
  no message.
- transient network/server failure during refresh -> keep public browsing available; protected actions can offer retry/sign-in.
- browsing public feed, map, public content details, places, leaderboards, and permitted public profiles does not require authentication.
- creating or changing content, liking, commenting, reporting, account routes, and moderation require authentication at the point of action.

5. Google OAuth Flow (Detailed)
-------------------------------
5.1 Client Steps
- User taps "Continue with Google".
- Flutter mobile or web obtains a Google ID token through its official Google Sign-In flow.
- Client sends `id_token` to `POST /api/v1/auth/google`.
- The app presents the linked notice "By continuing with Google, you agree to the Terms of Service and Privacy Policy" before the Google button and submits `accept_terms=true` and `accept_privacy=true` in the initial request. It does not retain a Google ID token for a legal-consent retry.
- Existing current-version acceptance is not recorded again. If legal versions change, clicking the linked agreement and continuing records the new current versions through the same server-side acceptance checks.

5.2 Backend Steps
Apply the verified-sub and collision rules in section 2.4 in a transaction.
Use unique normalized-email and Google-sub constraints, row locking, and one
bounded retry after an integrity violation. A locked read refreshes ORM state.

5.3 Error Handling
- Invalid token: 401 INVALID_GOOGLE_TOKEN; missing email: GOOGLE_EMAIL_MISSING.
- Missing legal acceptance: 422 LEGAL_ACCEPTANCE_REQUIRED.
- Disabled account: 403 ACCOUNT_DISABLED.
- Password proof needed: 409 GOOGLE_PASSWORD_REQUIRED, only after valid Google proof.
- Wrong confirmation password: 401 INVALID_CREDENTIALS; no binding/session.
- Pending email verification: 409 GOOGLE_ACCOUNT_UNVERIFIED; no mutation/session.
- Ambiguous, differently bound, or unrecoverable legacy match: GOOGLE_IDENTITY_CONFLICT.

6. User Roles and Permissions
-----------------------------
6.1 Roles (MVP)
- `user`: standard account.
- `moderator`: can process reports and remove violating content.

6.2 Permission Matrix
- `user` permissions:
  - create/update own profile;
  - create posts/cats/comments/likes;
  - delete own comments/posts;
  - report content.
- `moderator` permissions:
  - all user permissions;
  - view moderation queue;
  - resolve/dismiss reports;
  - soft-delete violating posts/comments;
  - suspend users (set `is_active = false`) if required.

6.3 Authorization Rules
- Ownership check for user-managed content.
- Role check for moderation endpoints.
- Return 403 `FORBIDDEN` when user lacks permission.
- Auth session responses and `GET /users/me` expose `is_moderator` so the client can show moderator navigation. This is a discoverability hint only; every moderation endpoint still enforces the server-side role check.

7. Password Hashing
-------------------
7.1 Algorithm
- Preferred: Argon2id.
- Acceptable fallback: bcrypt (cost factor >= 12).

7.2 Rules
- Never store plaintext password.
- Never log password or hash.
- Use constant-time compare via hashing library.
- Enforce max password length (128 chars) to prevent abuse.

7.3 Password Policy (MVP)
- Minimum length: 8
- Maximum length: 128
- No complexity hard-fail beyond length for MVP (to reduce registration friction), but UI should recommend strong passwords.

7.4 Account Security
- GET /auth/methods remains the small authenticated read used for has_password
  and email_verified. Its old google_connected field stays for response
  compatibility but is not displayed. Renaming this endpoint adds no value.
- POST /auth/change-password requires the current password and matching new
  password confirmation. Google-only users have no Password section.
- Add password and manual Google connection are removed from UI and backend.
  /auth/set-password and /auth/connect-google now return 404. Old clients must
  update for these actions and for inline collision confirmation.
- Google-only users continue using Google. Password reset (section 2.6) never sets
  a password on a Google-only account.
- legacy_google_unbound stays as historical schema metadata, is cleared on
  binding, and grants no authority. Removing the column would needlessly add a migration.
- A password change signs out every other device (AZ-06): the client sends its own
  refresh token with the request and the backend revokes every other refresh session of
  the user, and deletes open reset links. Without a matching refresh token all sessions
  are revoked. Account Security shows email verification, Change password when
  applicable, and Log out.

8. Account Lifecycle
--------------------
8.1 Creation
- Via email/password or Google OAuth.

8.2 Active State
- `is_active = true` means login allowed.
- `is_active = false` means authentication denied with 403 `ACCOUNT_DISABLED`. For a suspended
  account (`suspended_at` set) the error carries `details: {"reason": "suspended"}` and the app
  explains the suspension and the appeal address of the Terms instead of a bare "unavailable"
  (QA P9). A deleted account has no `details`; the code is unchanged for released apps.
- `email_verified = false` means password login is denied with 401 `EMAIL_NOT_VERIFIED`.
- Google email verification follows section 2.4; an external non-hosted claim alone does not establish current mailbox ownership.

8.3 Profile Updates
- User can update display name, bio, avatar URL.

8.4 Suspension (Moderator)
- Moderator can suspend account for abuse.
- Suspended users cannot authenticate or create content.

8.5 Deletion
- Account deletion is available from Settings -> About account -> Delete account.
- The backend anonymizes and deactivates the account instead of hard-deleting the `users` row.
- Login is disabled by setting `is_active = false`; existing access tokens are rejected on subsequent protected requests because the account is inactive.
- Authentication credentials and profile personal data are removed, including email address, password hash, name, avatar URL, phone number, Telegram username, bio, legal acceptance records, and last-login data. The Google `sub` remains on the inactive anonymized row as a tombstone so a deleted identity cannot silently create a replacement account.
- User-owned posts, comments, lost-pet posts, and adoption/rehoming posts are hidden and anonymized.
- User likes, user block rows, and affected leaderboard cache entries are removed.
- Shared domain records such as cats may remain when they no longer identify the deleted user; user attribution is cleared where possible.
- Some anonymized operational and moderation records may remain for service integrity, moderation, safety, abuse prevention, or legal compliance.

9. Security Controls Specific to Auth
-------------------------------------
- Rate limit auth endpoints (10 req/min per IP); password reset requests have their own
  bucket (3 req/min per IP) and the per-account and daily limits of section 2.6.
- Generic login error messages to avoid account enumeration.
- Use HTTPS in production only.
- Rotate JWT signing secret manually when needed.

10. API Alignment
-----------------
This document aligns to these endpoint families in `API.md`:
- `POST /api/v1/auth/register`
- `POST /api/v1/auth/login`
- `POST /api/v1/auth/resend-verification`
- `POST /api/v1/auth/verify-email`
- `POST /api/v1/auth/google`
- `POST /api/v1/auth/logout`
- `GET /api/v1/auth/methods`
- `POST /api/v1/auth/change-password`
- `POST /api/v1/auth/password-reset-requests`
- `POST /api/v1/auth/password-reset-confirmations`

11. Out of Scope for MVP
------------------------
- MFA
- Access-token revocation blacklist (refresh-session revocation is implemented)
- Single sign-on beyond Google
- Production email delivery provider implementation details

12. Future Evolution (Post-MVP)
-------------------------------
- Add MFA for moderators.
- Add audit table for auth events.
- Move to asymmetric JWT signing and automated key rotation.

Change Log
----------
- 2026-07-23: Initial MVP auth architecture document.
- 2026-12-08: Password reset by email (2.6); verification needs the password and signs in
  (2.3); Google may claim a never-used unverified account (2.4, ADR-0029); a password
  change signs out the other devices (7.4).


Compatibility and session audit (2026-09-27)
--------------------------------------------
- Commit 0179a7b included set-password without Google reauthentication;
  7213afb added required id_token. Both use Android version 0.1.0+8.
  Git proves source history, not Play publication; distributed client state is unknown.
- No schema/configuration/OAuth changes. Deployment requires existing migrations
  20260924_0020 and 20260926_0021; the latter refuses legacy email duplicates.
- Access JWT defaults to 60 minutes plus 60 seconds skew. Refresh tokens use
  secrets.token_urlsafe(48), SHA-256 storage and 30-day sliding expiry. They
  remain stable; the repository method named rotate_refresh_session renews them.
- Logout revokes the supplied owned refresh session; no token means all user
  refresh sessions. Already issued access JWTs survive logout until expiry.
- Inactive users fail login, refresh and protected requests. Revocation attempted
  while rejecting inactive refresh originally rolled back with the exception;
  rejection alone did not persist revocation. The rejection now occurs after
  the revocation transaction commits, preventing refresh revival on reactivation.
- Web localStorage exposes tokens to same-origin script/XSS. Cookie-based web
  session storage is a separate session-hardening design, not changed here.
- Separate follow-up: refresh rotation/reuse detection and absolute lifetime,
  password-change session revocation, and access-token immediate revocation.
- Google key fetching currently caches keys for the process lifetime; key-cache
  expiry/refresh is a separate reliability follow-up. Real OAuth must be checked.
- Reference: https://developers.google.com/identity/gsi/web/guides/verify-google-id-token
  explains stable sub and why non-hosted email_verified does not prove current ownership.

Client logout race guard (2026-09-30)
-------------------------------------
- Logout clears local credentials even when the logout request fails or an
  expired access token is refreshed while the logout request is retried.
- Credential writes and protected responses from an older client session are
  discarded after logout or account change. A late startup restore or login
  response cannot restore authenticated UI state after logout.
- A revoked refresh token discovered by an API request clears both credentials
  and authenticated UI state. Leaving an authenticated route returns to Feed.
- Account-scoped Flutter state, including profile, feed viewer state, mutation
  overrides, and the in-memory observation draft, is cleared on user change.
- Backend refresh tokens remain stable and access JWTs remain valid until
  expiry as specified above. A failed network logout cannot confirm server
  revocation; the client still removes its local credentials.
