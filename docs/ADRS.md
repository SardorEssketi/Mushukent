# Architecture Decision Records

## ADR-0016: Automatic cat records and nested comment replies

- Status: Accepted
- Date: 2026-09-14

### Context

The observation concept no longer includes manual nearby-cat matching or an
existing-cat/new-cat choice. Comments also need to support direct replies and
deeper conversation threads.

### Decision

- A new observation without a legacy `cat_id` or `new_cat` reference creates an
  unnamed `unknown` cat in the same transaction as the post.
- The mobile observation flow does not expose cat matching or nearby-cat
  suggestions. Optional naming of the automatically created cat is specified
  by ADR-0019.
- Comments store an optional self-referencing `parent_comment_id`. The API
  returns a flat page with that relationship, and clients render unlimited
  nesting recursively.

### Consequences

- Existing legacy API clients may continue to provide `cat_id` or `new_cat`.
  Mobile clients omit `cat_id` and may provide `new_cat.name` only to name the
  automatically created cat; they do not select or match existing cats.
- Cat records remain available for grouping, map visibility, and future
  separately approved identification work.
- Physical comment cleanup cascades to replies through the database foreign key;
  user-facing deletion uses the later soft-delete decision below.

## ADR-0017: Author comment edit window and auditable soft deletion

- Status: Accepted
- Date: 2026-09-20

### Context

Comments are threaded, so removing rows would break reply relationships. The
product requires authors to edit only shortly after publication while allowing
authors to delete at any time and moderators to remove any comment.

### Decision

- Keep the existing comment soft-delete strategy. Active comment queries also
  exclude comments whose parent post or other target has been soft-deleted.
- Add `edited_at` and `deleted_by_id` to comments through migration
  `20260920_0018_comment_edit_delete`.
- Enforce a centrally configured `COMMENT_EDIT_WINDOW_MINUTES` (default 30)
  using the database clock. The exact boundary is exclusive: age `< 30`
  minutes is editable; age `>= 30` minutes is rejected.
- Only the comment author may edit. Moderators receive deletion authority from
  the existing trusted RBAC flag but never an edit override.

### Consequences

- Deleted comments retain their rows and reply relationships but are omitted
  from normal active comment responses. The deletion actor is retained until
  that account is removed, at which point the foreign key is nulled.
- Clients receive `edit_until` for menu visibility and `edited_at` for the
  indicator, but the backend remains authoritative for authorization.

## ADR-0018: Deterministic pagination for the mixed feed

- Status: Accepted
- Date: 2026-09-20

### Context

The feed merges observations, lost-pet posts, and adoption/rehoming posts. A
cursor from only one source cannot represent the position in that global stream
and can therefore duplicate or skip records across pages.

### Decision

- Build one database-level key stream across all item types before pagination.
- For `recent`, order by `(created_at desc, item-type rank desc, id desc)`.
- For `nearby`, order geolocated observations and lost-pet posts by
  `(distance asc, created_at desc, item-type rank desc, id desc)`; adoption
  posts are excluded because they have no location.
- Return an opaque versioned cursor containing the complete last sort key,
  filter, and (for nearby) the normalized search scope.
- Apply a strict tuple boundary and batch-hydrate the selected source records
  while reconstructing the global order.

### Consequences

- Equal timestamps and equal distances paginate deterministically.
- A cursor cannot be reused under a different filter or nearby scope.
- Cursor internals are an API implementation detail and may evolve by version;
  clients only persist and return the opaque value.

## ADR-0019: Optional cat names on observations

- Status: Accepted
- Date: 2026-09-26

### Context

Users sometimes know the name of the cat in an observation. The existing flow
automatically creates one cat record per observation and intentionally has no
cat matching or existing-cat selection.

### Decision

- Add an optional cat-name field to the shared observation details form,
  including Needs help posts.
- Send a nonblank name for the newly created cat record. A blank field omits
  the name and keeps the existing `Unknown` display behavior.
- Keep one automatically created cat record per observation. Do not add
  nearby-cat search, matching, or existing-cat selection.
- Limit the name to 100 characters, matching the existing API schema.

### Consequences

- No database migration is needed; cat names are already nullable and the
  observation API already accepts `new_cat.name`.
- Existing observations and blank-name submissions remain unnamed.

## ADR-0020: Bind missed passwordless Gmail records on verified sign-in

- Status: Superseded by ADR-0021
- Date: 2026-09-26

### Context

The Google-subject migration marks existing active, verified consumer Gmail
records as eligible for binding. A passwordless legacy Gmail record that was
not marked by that migration can otherwise be rejected even when Google has
verified the same email address.

### Decision

- On Google sign-in, allow a passwordless, unlinked record to bind to the
  verified Google subject when its address is `gmail.com` or `googlemail.com`,
  even when the migration marker is absent.
- Keep the existing authenticated-linking requirement for ordinary
  email/password accounts and for passwordless external-domain accounts.
- Continue to reject a Google subject that is already linked to another user.

### Consequences

- The fix requires no database migration and handles eligible Gmail records
  missed by the migration.
- External-domain legacy records still require an existing authenticated
  session or support-assisted verification.

## ADR-0021: Keep Google and password methods on one user with bounded auto-linking

- Status: Superseded by ADR-0022
- Date: 2026-09-26

### Context

The `users` table already supports a nullable password hash and a unique nullable
Google subject on one row. The old login policy nevertheless rejected a Google
sign-in when a password account had the same verified email, while a separate
legacy Gmail exception allowed email matching. This split the account behavior
without requiring a different data model.

### Decision

- Keep one Mushukistan user row as the account; password hash and Google subject
  are independent sign-in methods. Use Google `sub` as the stable Google key.
- Automatically attach a new Google subject by email only when there is exactly
  one active matching row, Mushukistan already marks that email verified, and
  the verified Google address is consumer Gmail. Preserve the password hash and
  all user-owned data on that row.
- Require an authenticated Account Security link for Workspace and other
  external-domain email matches, and for unverified password accounts. Never
  merge two user rows by email.
- Treat a Google email as Mushukistan-verified only for an authoritative Gmail
  or verified hosted-domain claim. A non-hosted external email may still sign
  in through its `sub`, but it must pass Mushukistan email verification before
  password login.
- Preserve stable refresh-token sliding renewal per the existing MVP session
  policy. Do not add an unlink operation until an account-safe recovery flow is
  designed; currently Google cannot be disconnected.

### Consequences

- No identity-table rewrite is needed. An additive functional unique index
  prevents case/whitespace email duplicates; the migration refuses to proceed
  when legacy collisions exist and does not alter or merge records.
- Existing verified password accounts can use both password and Google sign-in
  when the conservative Gmail match rule applies. Workspace/external users keep
  their existing account and can link after authenticating to it.
- Adding a password to a Google account requires a fresh server-verified
  Google ID token matching the current account.

## ADR-0022: Keep bounded Gmail linking and confirm other collisions during sign-in

- Status: Accepted
- Date: 2026-09-27

The uncommitted broad verified-email linking proposal is rejected. Workspace
addresses can be reassigned, and non-hosted Google email verification can be
stale. Verifying a pending password row while preserving an attacker-selected
password also creates a pre-hijacking path.

Use the existing user row, optional password hash and unique Google subject.
Known sub wins over email. Already verified Gmail/Googlemail accounts can bind
automatically; verified Workspace/custom-domain password accounts must confirm
their password directly inside Google sign-in. Unverified accounts first complete
normal password registration verification; do not clear/reclaim historical rows.
Passwordless external legacy accounts require support. Preserve data and IDs.

Remove Add password and manual Google connection, including their backend
endpoints. Keep GET /auth/methods for the security screen's email/password state
and its existing response shape. Keep historical schema metadata without a new
migration. Present legal notice at the Google action and retain server version
and timestamp enforcement. No duplicated consent retry state.

No session redesign: stable sliding refresh remains. Fix only the existing
inactive-user revocation rollback. Rotation/reuse detection remains follow-up.

Source history confirms pre-7213afb clients omitted id_token on set-password;
Android version stayed 0.1.0+8. Play distribution cannot be established from Git.
Removed actions and non-Gmail collision confirmation require a client update.

## ADR-0023: Persist Lost Pet contact follow-ups without background delivery

- Status: Accepted
- Date: 2026-09-28

Contacting a Lost Pet owner creates a contact event and, when none is pending for
that pet, one follow-up due one hour later. PostgreSQL stores the due time and
enforces one pending follow-up per pet. The owner sees due follow-ups when the
authenticated app checks the API; there is no email, push, worker, or server
timer. The app checks on entry, resume, and periodically while open. The server
decides whether the hour has elapsed. Only the owner may answer, once.

The notification feature approved on 2026-10-07 adds an optional push reminder
for due follow-ups using these same records. The original on-demand in-app
check and Yes/No lifecycle remain the source of truth.

The existing `is_resolved` boolean remains the status source. Answering Yes
resolves the pet, removes it from public Feed and Map queries, and retains it in
the owner's existing profile area. Answering No leaves it active. Migration
`20260928_0022` adds contact-event and follow-up tables and a partial unique
index for pending follow-ups. It does not rewrite existing Lost Pet rows.

## ADR-0024: Count post views once per person when a post is opened or seen in the feed

- Status: Accepted
- Date: 2026-10-29, amended 2026-11-11 (feed cards count)

Observations, Lost Pet posts and adoption/rehoming posts show a public view
count. A view is recorded when a post page opens (the client calls
`POST /{kind}/{id}/views`) or when its Feed card stays at least half on screen
(or fills at least half the viewport, for a card taller than it) for one
second while the Feed is the visible page. Seen cards are queued on the device
and sent together to `POST /views/seen`, at most 20 per request, after a
10-second wait, when the Feed closes, or when the app is hidden. The long
wait keeps view reports to a few requests per minute, because they share the
per-minute API allowance with likes, comments and post pages. Reading a post through the API never
counts, so refreshes, moderation reads and link previews do not inflate it.
Only the main Feed reports seen cards; profile, saved-posts and activity lists
do not.

The 2026-11-11 amendment added the Feed rule because opening a post was the
only way to count, so posts that many people read in the Feed showed very few
views. Seeing a card and opening its post are the same view: whichever
happens first counts, and the other adds nothing. The batch endpoint applies
the same visibility rules as the detail endpoints, but skips posts the viewer
may not see instead of failing, because a Feed page can go stale while the
batch waits. The batch checks visibility first and then writes in a fixed
(kind, id) order, so concurrent batches cannot deadlock on post rows. The device reports each post at most once per app session, and
the counts the server returns update Feed cards and post pages without a
reload.

Each person counts once per post. Signed-in viewers are keyed by account.
Guests send a random per-install identifier; the server stores only an
HMAC-SHA256 of it keyed with the server secret. The author's own views and
guests without an identifier are not counted. A guest who clears storage or
reinstalls can be counted again; accounts cannot. Rotating the server secret
lets existing guests count again once.

`post_views` holds one row per (kind, post, viewer) and the posts'
denormalized `view_count` increases only when a row is inserted, in the same
transaction. Account deletion removes the user's rows and keeps the totals.
Migration `20261029_0028` adds the table and columns without rewriting rows.
The privacy and cookie policies disclose the guest identifier.


## ADR-0025: Delete account media from R2 through durable jobs, not inside the request

- Status: Accepted
- Date: 2026-11-23

Account deletion anonymises the account in one database transaction and then
used to delete every photo from R2 inside the request: about two R2 calls per
photo (full size and thumbnail), one after another. A large account took
longer than the app's 15 s request timeout (the user saw an error although the
account was deleted), and a restart or an R2 error during the loop left photos
in R2 that nothing referenced any more; the failure was only logged.

The request now records the storage keys of the account's media in
`media_deletion_jobs`, in the same transaction as the anonymisation, and
returns. It makes no R2 call, so it takes well under a second at any account
size. The response contract is unchanged (`DELETE /users/me` → 204,
`POST /users/account-deletion-confirmations` → the same body), so every app
version keeps working.

The notification worker processes the jobs on each pass (every 30 s): it
claims due jobs with a 5-minute lease, deletes each object (a missing object
counts as deleted), and marks the job `done`. Because the pass shares the loop
with push notifications it is bounded: at most 100 deletions and 15 s per pass,
and the worker's R2 client uses a 3 s connect and 5 s read timeout with a
single try, so a pass delays the next notification drain by about 23 s at
worst. A large account is spread over several passes. A failed delete is retried after
1 min, 5 min, 30 min, 2 h and 6 h; after 6 attempts the job becomes `failed`
and one `media_deletion_failed` event is logged and sent to PostHog (reason,
attempts, error code; no key). Like the API's critical alerts, give-ups are
also summarised to the ops Telegram chat (`OPS_ALERTS_ENABLED`, the ops chat,
else the feedback chat), at most once an hour, with counts per error code and
no keys. A worker killed mid-job leaves a lease that
expires, so another pass picks the job up again. On SIGTERM the worker puts
claimed jobs it has not started back without spending an attempt. `done` rows
are purged after 30 days; `failed` rows keep their key for a manual retry
(set `status = 'pending'`, `attempts = 0`).

Rejected: an in-process background task after the response, because a deploy
or crash kills it with the same loss as before; a new worker container,
because the existing worker already runs a durable job loop. The table holds
storage keys only (no user id or URL). Migration `20261123_0036` is additive:
rolling the application back leaves pending rows waiting until the new code
runs again. Without the notification worker (local development without the
`notifications` profile) jobs stay pending and nothing is deleted from storage.

## ADR-0026: Forum topics reuse comments; free chat is an external Telegram link

Date: 2026-12-02. Status: accepted (owner decision; the Forum was not on the roadmap).

Retention is very low: in the contest week of 16 Nov 2026, 89 users were active, 50 posted, 3
commented and 6 came back after 25 Nov. Users post once and leave and hardly talk to each other.
The Forum gives them a reason to come back: someone answered their question.

Decisions:

- **Topics are a new publication type** (`forum_topics`, `forum_topic_photos`) with the same
  soft-delete and moderation fields as lost-pet and adoption posts. Categories are a fixed list of
  five keys, a Python enum and a database check constraint (like `notifications.kind`), not a
  PostgreSQL enum type, so a later change is one constraint swap.
- **Replies are comments.** `comments` gets a fourth nullable target, `forum_topic_id`, under the
  same "exactly one target" check. Threading, pagination, editing, deletion, reports, blocking,
  viewer-specific counts (`docs/COMMENT_COUNTS.md`) and comment/reply notifications are therefore
  the existing, tested code, not a second reply engine. A reply also bumps the topic's
  `last_activity_at` and stored `reply_count` in the same transaction, so active topics rise.
  `last_activity_at` is not lowered when a reply is deleted, and a reply by a user hidden from a
  viewer by a block still moves the topic for everyone (accepted, documented limits).
- **Photos use the publication pipeline** (idempotency key, operation ledger, R2 prefix `forum/`,
  media-deletion jobs on account deletion). Photos cannot be edited after publishing in this
  version.
- **Pinning** is a moderator action (`is_pinned`), needed so the owner can seed starter topics.
  Pinned topics come first, then the rest by last activity. Moderators are exempt from the hourly
  topic-creation cap for the same reason.
- **Free chat is an external Telegram group**, not in-app chat. In-app chat needs real-time
  transport, its own moderation, retention and abuse handling, and would split the few active
  users across two places; the Forum is asynchronous and fits the existing moderation. The link is
  served by `GET /forum/meta` from the setting `FORUM_CHAT_URL` (default
  `https://t.me/mushukistan_chat`; empty hides the card), so it can change without an app release.
  The Telegram group is a third-party service with its own rules (Community Guidelines).
- **Analytics** are server-side: `forum_topic_created` (category, photo count) and
  `forum_reply_created` (category, whether it replies to a reply), plus the existing
  `comment_created` with `comment_target = forum_topic`. No text or personal data. A client
  `forum_chat_link_opened` event was not sent at first because the app had no client analytics
  path; ADR-0027 added one, and the app now sends it with `forum_opened` and `forum_topic_viewed`.

Rejected: a separate reply table (duplicates comments, counts, blocking and notifications);
in-app chat or direct messages (out of scope); likes, following and search on topics (not needed
for the retention goal).

## ADR-0027: Client product events go through the server whitelist

Date: 2026-12-04. Status: accepted (owner approval of audit batch 1, 2026-12-04).

The Forum shipped to improve retention (ADR-0026), but PostHog only saw actions the server
handles: a user who comes back and only reads, the sign-up funnel, notification permission and
forum reading were invisible.

Decisions:

- **No analytics SDK in the apps.** The app sends events to our own `POST /api/v1/analytics/events`
  (`backend/app/api/v1/routes/analytics.py`). The server keeps only the event names in
  `EVENT_WHITELIST` and, for each, properties from closed sets, booleans or our campaign slugs, and
  forwards them to PostHog without the client's IP address. Free text, ids, URLs and error messages
  cannot pass: a publish failure is reported as one of six reasons, a sign-in gate as an app
  section, never the address.
- **Identity.** Before sign-in the distinct id is a random per-installation UUID kept in shared
  preferences (`install_id`). The app sends it as `X-Install-Id` only on the auth routes that
  create a session (`auth/login`, `auth/google`, `auth/register`, `auth/verify-email`), where the
  server links it to the account. Signed in, events are attributed to the account. In PostHog the
  anonymous distinct id is `install:<uuid>`, both in the events route and in the `$anon_distinct_id`
  sent at sign-in: account ids are bare UUIDs and public in the API, and an unauthenticated caller
  chooses its install id, so the prefix keeps it from ever acting as an account. When an account
  signs out (or deletion signs it out) the app replaces the install id with a new one, so later
  anonymous events are not merged into the account that left.
- **Client behaviour** (`frontend/lib/core/analytics/app_analytics.dart`): events tracked in one
  turn of the event loop go out as one batch (at most 20); a failed batch is dropped; nothing waits
  on analytics. It is off unless `main.dart` turns it on, so widget tests send nothing. Every
  request carries `X-Client-Platform` and, in release builds, `X-App-Version` (passed by
  `build_production.ps1` from `pubspec.yaml`).
- **Events.** `app_opened` (launch, and a return after 30 minutes away), `feed_opened`,
  `map_opened`, `forum_opened`, `forum_topic_viewed`, `forum_chat_link_opened`,
  `post_create_started`, `post_publish_failed`, `push_permission_prompted`,
  `push_permission_answered`, `notification_opened`, `auth_gate_shown`, `sign_up_started`,
  `verification_shown`, and the share menu (PLAN_BATCH3B 0.3): `share_opened` (`target`
  post/lost_pet/adoption_post/forum_topic) when the menu opens, `share_target_selected` (`target`,
  `channel` instagram_story/telegram/whatsapp/copy/system) for the option chosen, and
  `content_shared` (`target`, `channel`) once the share went out; a messenger, Instagram or share
  sheet that could not be opened falls back to copying the link and reports `copy`. The worker
  adds `push_sent` (notification kind) for each delivered push.
  Completion steps stay server-side (`user_registered`, `user_logged_in`, `email_verified`,
  `post_created`, `forum_topic_created`, `comment_created`, `app_active`).
- **Notification permission** is asked once per account after a first successful cat post,
  rehoming post, forum topic or comment/reply, with a one-line reason (RET-01), still never at
  launch.

Rejected: the PostHog Flutter SDK (it would send the IP address and device data directly and
needs its own privacy review); `post_create_abandoned` from the client for now (started without
created answers the same question); a server-side "first post" flag (PostHog's "first time for
user" counting covers it).


## ADR-0028: Removed publication photos go to a private trash, then are deleted after 7 days

Date: 2026-12-06. Status: accepted (owner approval of audit batch 2, decision E).

Deleting or removing a post, lost-pet post, rehoming post or Forum topic only set `deleted_at`;
its photos stayed reachable at their public R2 and Cloudflare URLs for anyone who had the link
(SEC-04). That includes content a moderator removed for child safety.

Decisions:

- The deleting transaction (author delete, moderator removal directly or through a report, and a
  post, lost-pet or rehoming edit that replaces photos) queues each photo and thumbnail key in
  `media_deletion_jobs` with action `trash`. The request makes no R2 call (as in ADR-0025).
- The notification worker copies the object to a private bucket (`R2_TRASH_BUCKET`, no public
  access), deletes it from the public bucket and purges its URL from the Cloudflare cache. Then the
  job becomes `purge_trash`, due 7 days later, which deletes the copy. The 7 days allow an
  accidental removal to be restored by hand (copy back, clear `deleted_at`).
- In production a trash job is never run without the cache purge: until the trash bucket and
  `CLOUDFLARE_ZONE_ID`/`CLOUDFLARE_CACHE_PURGE_TOKEN` are configured, trash jobs wait (logged as
  `media_trash_not_configured`) instead of half-running.
- Before trashing, the worker checks that no live record still uses the object (AZ-01). Account
  deletion keeps action `delete` (no trash copy) and also purges the cache when configured.

Rejected: deleting immediately (no way to undo a mistaken removal); a signed-URL or private bucket
for all media (a larger change to every client and the CDN); keeping files and relying on the
removed record (the URL stays public).


## ADR-0029: Password reset by single-use emailed token; Google may claim a never-used unverified account

Date: 2026-12-08. Status: accepted (owner decisions for audit batch 3, 2026-12-06).

A user who forgot the password had no way back in (RET-03, E2E-02). And anyone could register a
stranger's address with a password; until the mailbox owner verified it, that address was
blocked for them: Google sign-in refused unverified accounts, and only support could help
(registration squatting, AZ-04). Verifying needed only the emailed link, so an owner who clicked
a link they had not asked for finished the squatter's registration.

Decisions:

- **Password reset.** A reset request always gets the same answer and the email is sent after
  the response. The link carries a random token; only its SHA-256 is stored, in a new table
  `password_reset_tokens`. It works once, for 60 minutes. Limits: 3 per account per hour, 1
  minute apart, 3 requests per minute per IP, 30 reset emails a day for the whole service (the
  Resend free plan allows 100 emails a day, shared with verification). A Google-only account
  gets a "sign in with Google" email; a reset never sets a password on it. A successful reset
  verifies the email and signs out every device. Records are deleted after 24 hours.
- **Verification needs the password.** Verifying a password account needs its password; with
  it the user is signed in. A Google-created account is verified by the link alone and gets no
  session, so an emailed link never signs anyone in.
- **Google may claim a never-used unverified account.** The owner of an authoritative Google
  email (Gmail/Googlemail, hosted Workspace) takes over an unverified password account with that
  address when it has never signed in and owns no content. The password is cleared, sessions
  and reset links are deleted, and the claim is logged without personal data. This reverses the
  earlier rule "an unverified account is never claimed by Google" only for accounts with
  nothing to take over. Others still answer `GOOGLE_ACCOUNT_UNVERIFIED`; the owner can reset
  the password, which also verifies the address.
- **A password change signs out the other devices** (AZ-06): the caller's own refresh session is
  kept, every other one is revoked.

Rejected: a reset by signed JWT without a table (no single use, no per-account limits); a
6-digit code (needs attempt limits per code and more UI); expiring old unverified accounts (Q9:
left as they are); letting Google take over accounts with content or a past sign-in (the email
flag is not proof that the earlier activity was the Google owner's).

## ADR-0030: Visual identity B «Чистый город» with the Onest typeface

- Status: Accepted (owner confirmed on 2026-12-16; the warmth layer of ADR-0031 builds on it)
- Date: 2026-12-13

The owner chose design direction B on 2026-12-13. It replaces the warm paper palette, the
persimmon accent and the Manrope typeface in the app and on the public homepage.

Decisions:

- **Typeface.** Onest (SIL Open Font License 1.1) replaces Manrope. It is bundled as one variable
  font file with its licence in `frontend/assets/fonts/` and `website/src/`, and is never fetched
  at runtime. It covers Russian Cyrillic and Uzbek Latin, including `ʻ` and `ʼ`.
- **Colour.** White paper, near-black ink, one orange accent used only as a fill, and three
  status colours (lost, needs help, home) that always come with a word or an icon. Primary
  buttons and selected chips are ink, not the accent.
- **Photos are cropped to fill.** The Feed's contained photo with a blurred backdrop is removed.
  A photo can lose its edges in the Feed; the post page still shows the gallery.
- **The own profile shows no email, phone or Telegram.** They stay in Edit profile and Settings.
  The list of «Мои …» rows is replaced by tabs per publication type over a photo grid.
- **No new packages and no architecture change.** The work is a theme, shared widgets and
  screen layouts. Tokens and rules are in `docs/design/DESIGN_SYSTEM.md`.

Not included: the app icon and its green launch colour (unchanged), map tile styling, and the
mockups' rank stat and follow button, which are features that do not exist.

Consequences: the profile makes one list request for its open tab (own cat posts) and one more
for each other tab the user opens; cat pins on the map load the cover photo that the map data
already carries, which is a full photo and not a thumbnail.

## ADR-0031: Warmth pass «Соседи»: Nunito for titles, stickers, the mascot and serious mode

- Status: Accepted (owner confirmed on 2026-12-16)
- Date: 2026-12-15

The owner found direction B (ADR-0030) clear but too formal for an app about cats, and on
2026-12-15 picked the warmth direction «Соседи» (a friendly courtyard notice board) with two
changes: serious mode from the direction «Кошачий квартал» and a cat-head Add button. B's layouts,
navigation and flows stay; this is a visual layer on top of them.

Decisions:

- **Second typeface.** Nunito (SIL Open Font License 1.1, no Reserved Font Name) is used for
  titles, numbers, buttons, chips and tab labels; Onest stays for body text. Nunito is bundled as
  one variable font with its licence in `frontend/assets/fonts/` and `website/src/`, never fetched
  at runtime. Its Uzbek apostrophes `ʻ` (U+02BB) and `ʼ` (U+02BC) are narrowed to Onest's proportion
  by `frontend/tool/patch_nunito.py`, because the upstream glyphs set «qo ʻ shamiz» with gaps.
- **Warm palette.** Warm paper, ink and muted tones, an oat board under white-matted photo cards and
  an apricot pill for the active tab. The "looking for a home" green becomes `#087F58` so white text
  on it reaches 5:1 (B's `#0E9F6E` gave 3.4:1).
- **The app icon stays as it is**, in its own dark green and cream: not redrawn and not recoloured
  (owner decision, 2026-12-15); the recolour candidates of the redesign are dropped. **The mascot** is
  the icon's cat in those colours with a dark-green die-cut outline, cut out of the icon by
  `frontend/tool/make_mascot.py`, never redrawn or animated. It appears in empty states and on the homepage.
- **Stickers** are small die-cut vector shapes in the interface chrome only: at most three per
  screen, never on or next to lost or help content.
- **Serious mode.** The lost-pet and help-post detail screens drop the playful layer: a full-width
  status band with the word, a full-width ink contact button, no stickers, mascot, rotation or
  accent fields. It is enforced in code: `SeriousMode` marks those screens, and the sticker and
  mascot widgets refuse to render inside it (a widget test guards this).
- **The cat-head shape** (a rounded square with two ears) is used only for the central Add button
  and, as ears, for the map's photo pins and clusters. Avatars stay round.
- **The homepage** follows the same direction. Its statuses section shows the newest real lost,
  needs-help and adoption posts from the public API, with the built demo cards as the fallback
  (owner decision, 2026-12-16: no manual selection; moderation and the contact filter apply). It
  has no visible demo-data notes and keeps a short forum section.
- **No new packages and no architecture change.** Tokens and rules are in
  `docs/design/DESIGN_SYSTEM.md`.

Not included: the proposals from the design pass that need features or data (a «мурр» reaction,
district lines, distance on lost posts, a nearby-lost strip, time-of-day greetings, sticker
rewards, a printable poster). The app icon keeps its colours; the mascot is regenerated from it by the same
script whenever the icon file changes.

Consequences: one more font file in the app (about 280 KB) and on the homepage; map pins paint
ears and are cached once per photo, status and size.

## ADR-0032: Likes on every publication type and on comments, one like table per target

Date: 2026-12-16. Status: accepted (owner decision). Supersedes the "no likes on topics" part of
ADR-0026's rejected list.

Lost-pet posts, adoption posts, Forum topics and comments (Forum replies included) get the cat-post
like: a heart with a count, the same API contract (`POST`/`DELETE .../likes`, 409
`ALREADY_LIKED`, idempotent unlike) and the same rules (blocks and suspensions as in
`docs/BLOCKING.md`, a global `like_count`, no notification).

Decisions:

- **One like table per target** (`lost_pet_likes`, `adoption_post_likes`, `forum_topic_likes`,
  `comment_likes`), each shaped exactly like `likes`, and a stored `like_count` on each target
  maintained in the like's transaction. Every row keeps a real foreign key with `ON DELETE
  CASCADE`, like the rest of the schema; the existing `likes` table, the cat-post like path and the
  popular-feed index are untouched and no data moves. `comment_likes` covers Forum replies, which
  are comments (ADR-0026).
- **One service, per-target configuration**: `LikesService.like_target`/`unlike_target` and a
  repository map (like model, target model). Visibility is each target's read path; cat posts keep
  their own unchanged methods.
- **Analytics**: `post_liked` gains `like_target`; `comment_liked {comment_target}` is new.
- **Client**: one like behaviour (`LikeToggle`: optimistic, rollback with a message, "already
  liked" is success, guests go through the sign-in gate and the like is replayed after it) and one
  shared state per item, so a card, its page and its list agree.

Rejected: one polymorphic `target_type`/`target_id` table (no foreign keys or cascades, the only
such table, `reports`, is not counted); migrating `likes` into it (risk to the hottest write path
and the popular feed for no user benefit). Likes on the new targets do not count towards the
profile's "likes received" or the Leaderboard, which stay cat-post metrics.

## ADR-0032: Friends with requests, a private list and a public count

Date: 2026-12-16. Status: accepted (owner decisions: the list is visible only to its owner; the
count is visible to everyone).

Users asked to follow the people they know. Following would add one-sided audiences to a
neighbourhood app; a mutual friendship with consent fits better.

Decisions:

- Two tables (migration `20261216_0043`): `friend_requests` keeps each request and its final
  status; `friendships` keeps one row per pair, smaller UUID first, so a pair cannot be duplicated
  and a lookup is a primary-key read. No counter column: the public count is computed and leaves
  out deleted and suspended accounts.
- Endpoints under `/users`: send, withdraw, accept, decline, remove, the own friends list and the
  own request lists. No endpoint exposes another user's friends.
- Anti-spam limits per sender (hour, day, and per recipient per week, configurable), enforced under
  a per-sender advisory lock. All changes of one pair, a block included, take one pair lock.
- A block ends the friendship and cancels pending requests; account deletion removes everything
  friend-related; suspension only hides.
- Notifications reuse the existing pipeline: `friend_request`, `friend_accepted` and a bulk
  `friend_post` fan-out in the publication transaction, controlled by the new
  `friend_posts_enabled` preference; target kind `user` for profile notices.
- The Feed gets a `friends` filter in the existing mixed keyset query.

Rejected: one-way following (audiences without consent); storing a friend count on `users` (one
more counter to keep correct under blocks, deletion and suspension); a public friends list (owner
decision).

Details: `docs/FRIENDS.md`.

## ADR-0034: Link previews: nginx sends preview crawlers to a backend Open Graph page

- Status: Accepted (owner approved a separate PR after Share, 2026-12-16)
- Date: 2026-12-16

Shared links to posts, lost-pet and rehoming posts and Forum topics returned the Flutter
`index.html`, which has no `og:` tags, so Telegram and WhatsApp showed no title or photo. Their
crawlers do not run JavaScript.

Decisions:

- **nginx picks the crawler, the backend builds the card.** A `map` on the `User-Agent` marks a short
  list of link-card crawlers. For exactly the four detail paths, a crawler is rewritten (inside `if`,
  only `rewrite ... last`) to `GET /api/v1/link-preview/{kind}/{id}`, which the existing
  `location /api/` proxies. Everyone else gets the same `try_files` as `location /`.
- **Visibility is the anonymous detail read.** The routes call the same service methods as an
  anonymous detail request, so no visibility rule is duplicated. Anything a guest cannot open, and
  an invalid id, gets one identical generic card with status 200.
- **Structured fields only.** Names, kind, status and the Forum title; never contacts,
  coordinates, addresses or free text (which may hold a phone number). Russian only.
- **Viewer-independent and cacheable.** The token is ignored; `Cache-Control: public, max-age=300`.
- **No new service, dependency, migration or environment variable.** The default image is the
  homepage's existing social image.

Rejected: tags in the Flutter `index.html` (one static file cannot carry per-post titles);
server-side rendering or a prerender service for everyone (a new component, and it would change
what people get); serving the card to every visitor (people must keep getting the app unchanged).

Consequences: the backend and the nginx config ship in the same release; a hidden publication can
still show its card for up to five minutes in a cache; crawlers that are not in the list keep
getting no card. Details and the post-release check: `docs/LINK_PREVIEWS.md`.
