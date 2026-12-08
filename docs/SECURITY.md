SECURITY.md

Mushukistan Security Architecture (MVP)

Version: 1.0 (MVP)
Scope: Android app + FastAPI backend + PostgreSQL/PostGIS + Cloudflare R2

1. Purpose
----------
This document defines security principles and controls for Mushukistan MVP. It is implementation guidance for secure-by-default behavior while keeping MVP delivery practical.

2. Security Principles
----------------------
- Least privilege: every user/service gets minimum required permissions.
- Deny by default: protected endpoints require explicit auth/authorization.
- Validate all input server-side; never trust client-side checks.
- Fail safely: return controlled errors, never raw stack traces.
- Keep secrets out of source code and logs.
- Prefer simple, auditable controls over complex unverified designs in MVP.

3. Input Validation
-------------------
3.1 General
- All request payloads validated with strict Pydantic schemas.
- Reject unknown fields where appropriate.
- Enforce type checks, length bounds, enum constraints, and coordinate bounds.

3.2 Field-Level MVP Baselines
- UUID fields must be valid UUIDv4.
- Email max 254 chars and valid format.
- Password length 8-128.
- Text fields:
  - comment content max 1000,
  - post description max 2000,
  - display name max 100.
- Coordinates:
  - latitude in [-90, 90],
  - longitude in [-180, 180].

3.3 Response Errors for Validation
- Return 422 `VALIDATION_ERROR` with structured `details` map.
- Never expose internal schema paths that leak implementation details unnecessarily.

4. Authorization
----------------
4.1 Authentication Enforcement
- JWT Bearer required for protected endpoints.
- Token validation checks signature, exp, iat/nbf, iss, aud.

4.2 Role-Based Access Control (RBAC)
- Roles: `user`, `moderator`.
- Moderator-only routes under moderation namespace.

4.3 Ownership Checks
- Users may modify/delete only their own content unless moderator.
- Unauthorized ownership action -> 403 `FORBIDDEN`.

4.4 Account Status Checks
- Disabled users (`is_active = false`) cannot authenticate or mutate data.

5. Rate Limiting
----------------
MVP baseline limits:
- Anonymous endpoints: 30 req/min per IP.
- Public read endpoints used for Feed, Map, places, lost pets and leaderboards: 180 req/min per IP or authenticated token.
- Authenticated endpoints: 60 req/min per user.
- Auth endpoints and upload endpoints: 10 req/min per IP/user.
- Password reset requests: 3 req/min per IP (`RATE_LIMIT_PASSWORD_RESET_PER_MINUTE`), plus
  per-account limits in the service (3 links an hour, 1 minute apart) and a service-wide
  cap of 30 reset emails a day (`PASSWORD_RESET_DAILY_EMAIL_CAP`) that keeps the email
  provider's daily quota for verification emails. Over a service limit the answer is the
  usual success body, so a limit tells nothing about the address (`AUTH.md` section 2.6).
- Upload classification covers every multipart image route, including post create/edit, lost-pet, adoption/rehoming, cat, and avatar uploads.
- CORS preflight requests are not counted against user-facing request buckets.

Behavior:
- Exceeding limits returns 429 `RATE_LIMIT_EXCEEDED`.
- Include `Retry-After` header.

Notes:
- Implementation can use in-process limiter for MVP.
- External distributed limiter (Redis) is out of MVP scope.
- Current MVP implementation uses an in-process sliding-window limiter. It is exact for a single backend process (the deployed configuration: one uvicorn process, no `--workers`) and should be replaced with a shared Redis-backed limiter before running several workers or replicas, because each process keeps its own counters.
- Identity of a caller: a Bearer token only counts as a user when its signature, expiry, issuer, audience and type verify (bucket `user:<id>`, shared by all of that user's tokens). Anything else (missing, malformed, forged, expired, oversized) is rate-limited as an anonymous client by address. An invalid token can never create its own bucket.
- Address identity: the rightmost `X-Forwarded-For` entry that is not itself a trusted proxy, only when the immediate peer is trusted; otherwise the peer address. IPv6 callers are keyed by their /64; IPv4-mapped IPv6 by the IPv4 address. Callers behind one NAT share one anonymous bucket by design; signed-in users keep their own bucket.
- Memory: idle keys are swept every 30 s and the store is capped at 50,000 live keys (least recently active evicted first), so memory is bounded by traffic in the last window, not by the number of distinct identities seen.
- The limiter is split into rate-limit policy and storage. `RATE_LIMIT_BACKEND=memory` is active now; `RATE_LIMIT_BACKEND=redis` and `RATE_LIMIT_REDIS_URL` are reserved for a future Redis-backed store so route behavior and response envelopes do not need to change.
- Forwarded client IPs are used only when the immediate peer is in `TRUSTED_PROXY_CIDRS`; the proxy chain is walked from the trusted edge toward the first untrusted address. Direct clients cannot choose their rate-limit identity with `X-Forwarded-For`.

Deployment requirements for the settings above:
- Security-critical settings fail closed: `APP_ENV` defaults to `production` and must be one of `development`, `test`, `staging`, `production` (anything else stops startup). Production-like environments additionally require `APP_DEBUG=false`, `RATE_LIMIT_ENABLED=true`, a symmetric `JWT_ALGORITHM` (HS256/384/512) and the secrets listed below. Every process that loads settings (API, notification worker, `alembic upgrade head`, scripts) needs `APP_ENV` set explicitly, or a complete production environment. The backend must only be reachable through nginx: client addresses for rate limiting come from the `X-Forwarded-For` entry nginx appends, and `TRUSTED_PROXY_CIDRS` must cover the nginx container. If a CDN or load balancer is ever placed in front of nginx, configure nginx `real_ip` for it first, otherwise every client appears as the CDN address.

Analytics (PostHog)
-------------------
- Optional. With `POSTHOG_PROJECT_TOKEN` and `POSTHOG_HOST` both set the API sends events and logs to PostHog; otherwise (missing or partial configuration) analytics are disabled and a warning naming the missing setting is logged. The API and the test suite start either way.
- Startup or runtime PostHog failures (bad configuration, library errors, an unreachable host) never fail a request: every call goes through `app/core/analytics.py`, which logs the error type (never values) at most once a minute and drops the event. Application exceptions are not caught by this layer.
- Data minimisation: PostHog receives events (names plus `photo_count`, `comment_target`, `login_method`, and for `user_registered` `method` and `language`), the request's `platform` (android/web/unknown, from `X-Client-Platform` or the User-Agent, which itself is never stored), a valid `app_version`, the deployment `environment`, the pseudonymous account id, `preferred_language`, `is_moderator`, `signup_method` and `$internal_or_test_user` (moderators and `ANALYTICS_INTERNAL_USER_IDS`). It never receives email, name, phone, Telegram, bio or free text; `enable_exception_autocapture` is **off** (stack traces and messages can contain personal data) and `disable_geoip` is on. Tests: `backend/tests/test_analytics_privacy.py` (also scans every `capture`/`set` call for unapproved properties).
- Client events: the apps embed no analytics SDK. `POST /api/v1/analytics/events` (`app/api/v1/routes/analytics.py`) forwards only the whitelisted event names and closed-set, boolean or slug properties in `EVENT_WHITELIST` and drops everything else; at most 20 events per batch, telemetry rate-limit bucket, always 204. Before sign-in the distinct id is a random per-installation UUID (`install_id`); sign-in links it to the account (`X-Install-Id`, `$identify` with `$anon_distinct_id`). Session replay is not used. A new client event or property needs a privacy review and a test update (`test_analytics_privacy.py`). The app sends `X-Install-Id` only on the session-creating auth routes, never on other requests (ADR-0027). Anonymous events and the sign-in link use `install:<uuid>` as the PostHog distinct id, so an unauthenticated caller can never send events as a (public) account id; the app starts a new install id when an account signs out. The notification worker sends `push_sent` with the notification `kind` only, attributed to the recipient's account id.
- The public landing page sends cookieless page views only from `mushukistan.uz`/`www.mushukistan.uz`, without query string or fragment and with the referrer reduced to its origin; the only link parameters it reads are `src`/`utm_*` slugs.
- Earlier versions sent `email` and `name` as person properties. Disabling that in code does not remove what a PostHog project already stored: if analytics were ever enabled in production, delete or anonymize the existing person properties (and review retained events) in PostHog.
- `POSTHOG_REQUIRED=true` is the deliberate fail-fast switch: startup stops if PostHog is not configured or cannot be initialised. It is off by default, including in production, so an analytics problem cannot take the product down; enable it if missing analytics must block a release.
- Shutdown is bounded (log flush at most 3 s) and releases the client, its exit hook and the log exporter, so restarts and repeated test runs do not accumulate them.

6. File Upload Security
-----------------------
6.1 Allowed Types
- `image/jpeg`, `image/png` only.

6.2 Size Limits
- Max upload size: 10 MB per image.

6.3 Validation Controls
- Validate MIME type and magic bytes.
- Reject malformed/corrupt files.
- Strip EXIF metadata before long-term storage to reduce privacy leakage.
- Normalize image orientation and re-encode output.

6.4 Storage Controls
- Store files in Cloudflare R2 with an explicitly configured public/CDN URL suitable for app usage. Production requires `R2_PUBLIC_BASE_URL`; bucket accessibility must not be inferred.
- Save only generated canonical URLs in DB.
- Never trust user-provided path names.
- Never accept or serve a user-supplied image URL on another host. An external URL makes every
  viewer's client fetch it from a third party (leaks viewers' IP addresses, works as a tracking
  pixel) and bypasses our upload validation and moderation. Rules:
  - Images enter only as uploads. `avatar_url` is no longer applied by `PATCH /users/me`
    (accepted and ignored for older clients); the photo changes via `POST`/`DELETE
    /users/me/avatar`.
  - No request accepts a media URL any more (AZ-01, 2026-12-05): post creation refuses
    `photo_url` and cats refuse `cover_photo_url` (422). Even one of our own URLs was a hole: a
    post could reference another user's stored photo, and deleting that account queued the
    photo's deletion.
  - The media deletion worker deletes nothing a live record still uses
    (`app/infrastructure/storage/media_references.py`), whoever queued it; such a job closes as
    `done` with `STILL_REFERENCED`. `scripts/deploy/check-photo-ownership.sh` is a read-only
    check for records that point at another account's photo.
  - Photos of deleted, removed or edited-away publications leave the public bucket and the CDN
    within about a minute (SEC-04, ADR-0028): they are copied to a private trash bucket, purged
    from Cloudflare and deleted from the trash after 7 days. The purge token is a Cloudflare API
    token limited to Zone > Cache Purge on the site's zone; the R2 key needs write access to both
    buckets.
- Moderation (SEC-05, SEC-06, AZ-03):
  - Each new report sends one Telegram message to the ops chat at once: the target type, a
    category mapped from the app's reason labels (`child_safety` reports are marked URGENT) and
    the moderation link. No report text, names or ids of people go to Telegram.
  - A suspended account (`suspended_at` set) cannot sign in, and its posts, comments, Forum
    topics, lost-pet and rehoming posts and contact phone numbers are hidden from everyone
    (moderators included, in public lists) until a moderator lifts the suspension
    (`POST /moderation/users/{id}/unsuspend`). It gets no pushes sent on its behalf. A
    suspended user can still delete the account through the emailed deletion link.
  - A cat with no post the viewer may see is hidden from the cat list and detail, except from
    its creator and moderators (AZ-02).
  - "Ours" is decided in one place, `media_key_for_url` in
    `app/infrastructure/storage/service.py`: same scheme and host as the storage public URL (or
    a relative URL), and a path under the bucket or a media key prefix (`posts/`,
    `users/avatars/`, `cats/covers/`, `lost-pets/`, `adoption/`). Deletion of media by URL uses
    the same check, so a foreign URL is never deleted.
  - Responses pass every user `avatar_url` through `PublicMediaUrl`
    (`app/infrastructure/storage/public_media.py`): a stored value that is not ours is returned
    as null. This covers rows written before the rule without changing data. The filter fails
    closed when no storage is configured.
  - Known gap (2026-11-24): post `photo_url`/`photo_urls`/`thumb_url` and cat
    `cover_photo_url` are not filtered on output. Rows written through the JSON `photo_url` path
    before it was restricted, or cat covers before ab499f1, could still point elsewhere.
- For local storage and cleanup, URL-decode and canonicalize object paths and verify that the resolved path remains inside the configured media root.

7. Secrets Management
---------------------
7.1 Required Secrets
- JWT signing secret
- Database credentials
- Google OAuth client configuration
- Cloudflare R2 access key and secret key
- Resend API key for transactional email delivery
- Telegram bot token and feedback chat id (feedback notifications; optional)

7.2 Rules
- Secrets must come from environment variables.
- Never hardcode secrets in source files or docs examples.
- Never print secrets in logs.
- Use separate secrets per environment (dev/staging/prod).

7.3 Rotation
- Manual secret rotation process for MVP:
  - update environment values,
  - restart services,
  - verify health and auth behavior.

8. Logging and Auditing
-----------------------
8.1 Log What Matters
- Authentication success/failure (without credentials).
- Authorization failures.
- Upload validation failures.
- Moderation actions.
- Unhandled exceptions.

8.2 Sensitive Data Redaction
- Never log passwords, token values, or full secret material.
- Avoid logging full personal payloads when not needed.
- Password reset: tokens are random (`secrets.token_urlsafe(32)`), stored only as SHA-256,
  single use, 60 minutes. Reset logs (`password_reset_email_sent`/`_failed`,
  `password_reset_completed`, `password_reset_daily_cap_reached`,
  `unverified_account_claimed`) carry no email address, token or IP; email logs name the
  email domain only. The web page removes the token from the address bar on open; Nginx
  access logs do not record query strings. A CDN in front of the site may log full URLs
  (not verified).

8.3 Audit Expectations (MVP)
- At minimum, moderation actions should be traceable by user id and timestamp.
- Full immutable audit event store is post-MVP.

9. Security Headers
-------------------
Set headers at reverse proxy and/or app layer:
- `Strict-Transport-Security: max-age=31536000; includeSubDomains`
- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: DENY`
- `Referrer-Policy: no-referrer`
- `Content-Security-Policy` for API responses as applicable (minimal strict policy)

Notes:
- APIs typically return JSON; still enforce `nosniff` and HSTS.
- CORS should allow only trusted app origins/channels where applicable.

10. OWASP Considerations (MVP Mapping)
--------------------------------------
- A01 Broken Access Control:
  - enforce RBAC + ownership checks server-side.
- A02 Cryptographic Failures:
  - HTTPS only, secure password hashing, signed JWT.
- A03 Injection:
  - ORM parameterization, strict validation, no raw SQL with unsanitized input.
- A04 Insecure Design:
  - canonical docs-first design and review before implementation.
- A05 Security Misconfiguration:
  - hardened defaults, no debug mode in production.
- A06 Vulnerable Components:
  - pin and regularly update dependencies.
- A07 Identification and Authentication Failures:
  - strong token validation, rate-limited login.
- A08 Software and Data Integrity Failures:
  - controlled CI/CD and image provenance checks where possible.
- A09 Security Logging and Monitoring Failures:
  - structured logs for key security events.
- A10 SSRF:
  - do not fetch arbitrary remote URLs from user input in MVP flows.

11. Incident Handling (MVP)
---------------------------
- Detect: error spikes, auth failure spikes, suspicious moderation reports.
- Respond: temporarily tighten rate limits, disable abused endpoints if needed.
- Recover: rotate compromised secrets, patch vulnerable dependency, redeploy.
- Review: document incident and add preventive controls.

12. Out of Scope for MVP
------------------------
- WAF tuning program
- Advanced SIEM pipeline
- Distributed rate limit via Redis
- Hardware security module integration
- Formal penetration test report

13. Security Checklist Before Production
----------------------------------------
- HTTPS enforced end-to-end.
- All protected endpoints require JWT.
- Auth and upload rate limits active.
- Password hashing verified.
- Secret values loaded from environment.
- EXIF stripping enabled in image pipeline.
- Moderation actions logged.
- Debug mode disabled.

Change Log
----------
- 2026-07-23: Initial MVP security architecture document.

