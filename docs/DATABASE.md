DATABASE.md

Purpose
-------
This document defines the canonical database design for Mushukistan MVP. It is the source of truth for schema, types, indexes and migration notes used by the backend (FastAPI + SQLAlchemy + Alembic) and follows the Clean Architecture principle: domain entities are represented in the database but business rules remain in application/domain code.

MVP constraints and decisions
----------------------------
- MVP only (no AI, Redis, or RabbitMQ). Notification push delivery uses one lightweight Compose worker backed by PostgreSQL.
- Single relational database: PostgreSQL with PostGIS extension (hosted on a Hetzner VPS for MVP).
- Images live in Cloudflare R2; DB stores URLs only.
- Use UUID primary keys (v4) for entities to avoid accidental coupling to integer IDs and to make later migrations easier.
- SRID: EPSG:4326 (WGS 84) for all geospatial points.
- Soft-delete semantics for user-facing content to allow moderation/appeals.
- Denormalized counters (likes/comments) allowed for performance; maintain them transactionally when possible.

Extensions required
-------------------
The database must enable these extensions:
- postgis
- pgcrypto (for gen_random_uuid() if generating UUIDs in SQL)

SQL to enable extensions (run once per database):

-- Enable PostGIS and pgcrypto
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

Naming conventions
------------------
- Tables: plural, snake_case (users, cats, posts, post_history, comments, likes, reports, leaderboard_cache, places, place_category_links, lost_pets, lost_pet_photos, adoption_posts, adoption_post_photos, user_blocks, friend_requests, friendships).
- Columns: snake_case.
- Primary keys: id (UUID) using gen_random_uuid() as default value.
- Timestamps: created_at (TIMESTAMP WITH TIME ZONE), updated_at, deleted_at (nullable).
- Soft-delete: set deleted_at instead of hard delete for posts/comments/cats; users may be deactivated.

High-level ER summary
---------------------
- users 1 --- * posts
- cats 1 --- * posts
- posts 1 --- * comments
- posts 1 --- * post_photos
- posts 1 --- * post_history (immutable editable-field versions and deletion audit events)
- posts * --- * likes (through likes table)
- users * --- * reports (reporter -> report target)
- places are independent map points used for pet shops, veterinary clinics, veterinary pharmacies and shelters
- place_category_links allows one real place to belong to multiple supported categories
- lost_pets 1 --- * lost_pet_photos
- lost_pets 1 --- * comments
- adoption_posts 1 --- * adoption_post_photos
- adoption_posts 1 --- * comments
- users 1 --- * lost_pets
- users 1 --- * adoption_posts
- users * --- * users through user_blocks
- users * --- * users through friend_requests (sender -> recipient) and friendships (one row per pair)

Table definitions (recommended DDL)
----------------------------------
-- Users
CREATE TABLE users (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email TEXT UNIQUE NOT NULL,
    email_verified BOOLEAN NOT NULL DEFAULT FALSE,
    password_hash TEXT NULL, -- nullable for OAuth-only accounts
    google_subject TEXT NULL UNIQUE, -- stable Google sub, populated on verified sign-in
    legacy_google_unbound BOOLEAN NOT NULL DEFAULT FALSE, -- historical migration marker for pre-subject Google accounts
    name TEXT,
    avatar_url TEXT,
    phone_number TEXT NULL, -- Uzbekistan format: +998 XX XXX XXXX
    telegram_username TEXT NULL, -- 5-32 letters/numbers/underscores
    preferred_language TEXT NOT NULL DEFAULT 'en',
    allow_public_activity_view BOOLEAN NOT NULL DEFAULT TRUE,
    bio TEXT,
    accepted_terms_version TEXT NULL,
    accepted_privacy_version TEXT NULL,
    accepted_legal_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_moderator BOOLEAN NOT NULL DEFAULT FALSE,
    registered_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    last_login_at TIMESTAMPTZ NULL
);
-- App canonicalization trims and lowercases email; this guards case/space variants too.
CREATE UNIQUE INDEX uq_users_email_normalized ON users (lower(trim(email)));
CREATE INDEX idx_users_registered_at ON users (registered_at);

-- Cats (the primary domain entity)
CREATE TYPE cat_status AS ENUM ('healthy','injured','needs_help','adopted','unknown','feed');

CREATE TABLE cats (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NULL,
    status cat_status NOT NULL DEFAULT 'unknown',
    approximate_age_smallyears SMALLINT NULL,
    created_by UUID REFERENCES users(id) ON DELETE SET NULL,
    first_seen_at TIMESTAMPTZ NULL,
    last_seen_at TIMESTAMPTZ NULL,
    cover_photo_url TEXT NULL,
    canonical_location GEOMETRY(POINT, 4326) NULL, -- optional canonical location for the cat
    total_observations INTEGER NOT NULL DEFAULT 0,
    total_contributors INTEGER NOT NULL DEFAULT 0,
    total_likes INTEGER NOT NULL DEFAULT 0,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    merged_into UUID NULL, -- if two cats are merged (manual moderator action)
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ NULL
);
-- GIST index on canonical_location for radius searches when cat has canonical point
CREATE INDEX cats_canonical_location_gist ON cats USING GIST (canonical_location);
CREATE INDEX idx_cats_created_at ON cats (created_at);

-- Posts (observations)
CREATE TYPE post_kind AS ENUM ('observation', 'needs_help');
CREATE TABLE posts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    cat_id UUID REFERENCES cats(id) ON DELETE CASCADE,
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    photo_url TEXT NOT NULL,
    thumb_url TEXT NULL,
    -- store both geometry and lat/lon to simplify some client queries and debugging
    location GEOMETRY(POINT, 4326) NULL,
    latitude DOUBLE PRECISION GENERATED ALWAYS AS (ST_Y(location::geometry)) STORED,
    longitude DOUBLE PRECISION GENERATED ALWAYS AS (ST_X(location::geometry)) STORED,
    description TEXT NULL,
    kind post_kind NOT NULL DEFAULT 'observation', -- explicit observation purpose
    status cat_status NULL, -- observation may indicate perceived cat status at time of sighting
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ NULL,
    is_public BOOLEAN NOT NULL DEFAULT TRUE,
    like_count INTEGER NOT NULL DEFAULT 0,
    comment_count INTEGER NOT NULL DEFAULT 0,
    view_count INTEGER NOT NULL DEFAULT 0
);
-- GIST index for nearby queries
CREATE INDEX posts_location_gist ON posts USING GIST (location);
-- Common filters
CREATE INDEX idx_posts_created_at ON posts (created_at DESC);
CREATE INDEX idx_posts_user_id ON posts (user_id);
CREATE INDEX idx_posts_cat_id ON posts (cat_id);
CREATE INDEX idx_posts_kind ON posts (kind);

CREATE TABLE post_photos (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    photo_url TEXT NOT NULL,
    thumb_url TEXT NULL,
    position INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_post_photos_post_id_position ON post_photos (post_id, position);

-- Durable post edit/deletion audit history. Normal post deletion is soft, so
-- these records remain available to moderators for appeals and review.
-- Account deletion retains event metadata but redacts content snapshots and
-- clears the deleted account's actor link.
CREATE TABLE post_history (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    actor_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    action TEXT NOT NULL CHECK (action IN ('edited', 'deleted')),
    before JSONB NOT NULL,
    after JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_post_history_post_id_created_at
    ON post_history (post_id, created_at);
CREATE INDEX idx_post_history_actor_id ON post_history (actor_id);

-- Comments
CREATE TABLE comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NULL REFERENCES posts(id) ON DELETE CASCADE,
    lost_pet_id UUID NULL REFERENCES lost_pets(id) ON DELETE CASCADE,
    adoption_post_id UUID NULL REFERENCES adoption_posts(id) ON DELETE CASCADE,
    forum_topic_id UUID NULL REFERENCES forum_topics(id) ON DELETE CASCADE,
    parent_comment_id UUID NULL REFERENCES comments(id) ON DELETE CASCADE,
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    content TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    edited_at TIMESTAMPTZ NULL,
    deleted_at TIMESTAMPTZ NULL,
    deleted_by_id UUID REFERENCES users(id) ON DELETE SET NULL
);
CREATE INDEX idx_comments_post_id ON comments (post_id);
CREATE INDEX idx_comments_lost_pet_id ON comments (lost_pet_id);
CREATE INDEX idx_comments_adoption_post_id ON comments (adoption_post_id);
CREATE INDEX idx_comments_forum_topic_id ON comments (forum_topic_id);
CREATE INDEX idx_comments_forum_topic_visible ON comments (forum_topic_id, user_id)
    WHERE deleted_at IS NULL;
-- Exactly one target: post_id, lost_pet_id, adoption_post_id or forum_topic_id.
CREATE INDEX idx_comments_parent_comment_id ON comments (parent_comment_id);
CREATE INDEX idx_comments_user_id ON comments (user_id);
CREATE INDEX idx_comments_deleted_by_id ON comments (deleted_by_id);

Comment edits are limited by the backend `COMMENT_EDIT_WINDOW_MINUTES`
setting (default 30 minutes) and record the real change in `edited_at`.
Comments remain soft-deleted so threaded replies and moderation references are
not broken; `deleted_by_id` records the owner or moderator who performed the
deletion while the account remains available.

-- Likes: ensure unique (user + post) to prevent duplicate likes
CREATE TABLE likes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID REFERENCES posts(id) ON DELETE CASCADE,
    user_id UUID REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (post_id, user_id)
);
CREATE INDEX idx_likes_post_id ON likes (post_id);
CREATE INDEX idx_likes_user_id ON likes (user_id);

-- Saved posts (Alembic 20261110_0031): cat posts a user saved for later; private.
CREATE TABLE saved_posts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    post_id UUID NOT NULL REFERENCES posts(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (user_id, post_id)
);
CREATE INDEX idx_saved_posts_user_id_created_at ON saved_posts (user_id, created_at, id);
CREATE INDEX idx_saved_posts_post_id ON saved_posts (post_id);

CREATE TABLE user_blocks (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    blocker_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    blocked_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (blocker_id, blocked_id),
    CHECK (blocker_id <> blocked_id)
);
CREATE INDEX idx_user_blocks_blocker_id ON user_blocks (blocker_id);
CREATE INDEX idx_user_blocks_blocked_id ON user_blocks (blocked_id);

-- Friends (migration 20261216_0043, docs/FRIENDS.md)
CREATE TABLE friend_requests (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    sender_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    recipient_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'accepted', 'declined', 'cancelled')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    responded_at TIMESTAMPTZ,
    CHECK (sender_id <> recipient_id)
);
-- At most one pending request per direction.
CREATE UNIQUE INDEX uq_friend_requests_pending_pair ON friend_requests (sender_id, recipient_id)
    WHERE status = 'pending';
CREATE INDEX idx_friend_requests_recipient_pending ON friend_requests (recipient_id, created_at DESC)
    WHERE status = 'pending';
-- Rate limits count a sender's recent requests of any status.
CREATE INDEX idx_friend_requests_sender_created ON friend_requests (sender_id, created_at DESC);

CREATE TABLE friendships (
    user_low_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    user_high_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_low_id, user_high_id),
    CHECK (user_low_id < user_high_id)  -- one row per pair, smaller id first
);
CREATE INDEX idx_friendships_user_high_id ON friendships (user_high_id);

-- Reports (content moderation)
CREATE TYPE report_target_type AS ENUM ('post','comment','user','cat','lost_pet','adoption_post','forum_topic');
CREATE TYPE report_status AS ENUM ('open','resolved','dismissed');

CREATE TABLE reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reporter_id UUID REFERENCES users(id) ON DELETE SET NULL,
    target_type report_target_type NOT NULL,
    target_id UUID NOT NULL,
    reason TEXT NULL,
    metadata JSONB NULL, -- optional structured data (e.g., screenshot url, extra info)
    status report_status NOT NULL DEFAULT 'open',
    handled_by UUID REFERENCES users(id) ON DELETE SET NULL,
    handled_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Index commonly queried fields
CREATE INDEX idx_reports_status ON reports (status);
CREATE INDEX idx_reports_target ON reports (target_type, target_id);

-- Product feedback (developer inbox; write-only from the API)
CREATE TABLE feedback (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    category TEXT NOT NULL CHECK (category IN ('bug','suggestion','other')),
    message TEXT NOT NULL CHECK (char_length(message) BETWEEN 10 AND 2000),
    platform TEXT NULL, -- 'web' | 'android' as reported by the client
    app_version TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
-- Serves the per-user hourly submission cap
CREATE INDEX idx_feedback_user_created ON feedback (user_id, created_at);
-- Added by Alembic revision 20261013_0026. Category is text + CHECK so new categories need no enum migration.

-- Leaderboard cache (optional, used to store precomputed leaderboard snapshots)
CREATE TYPE leaderboard_type AS ENUM ('most_active','most_popular','top_helpers');

CREATE TABLE leaderboard_cache (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    leaderboard_type leaderboard_type NOT NULL,
    period TEXT NOT NULL, -- e.g. "daily", "weekly", "monthly", or ISO range
    data JSONB NOT NULL, -- array of leaderboard entries with separate observation_count and like_count metrics
    computed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_leaderboard_type_period ON leaderboard_cache (leaderboard_type, period);

`top_helpers` remains only as a legacy value in the original database enum so
existing cached/history data does not require a destructive enum migration. It
is not accepted by the Leaderboard API or used by the current application.

-- Places (free OSM/manual cat-support POIs)
CREATE TYPE place_category AS ENUM ('pet_shop','veterinary','veterinary_pharmacy','shelter');
CREATE TYPE place_source AS ENUM ('osm','manual');

CREATE TABLE places (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL,
    category place_category NOT NULL, -- primary/backward-compatible category
    location GEOMETRY(POINT, 4326) NOT NULL,
    latitude DOUBLE PRECISION GENERATED ALWAYS AS (ST_Y(location::geometry)) STORED,
    longitude DOUBLE PRECISION GENERATED ALWAYS AS (ST_X(location::geometry)) STORED,
    address TEXT NULL,
    phone TEXT NULL,
    phone_2 TEXT NULL,
    instagram TEXT NULL,
    telegram TEXT NULL,
    website TEXT NULL,
    opening_hours TEXT NULL,
    days_off TEXT NULL,
    description TEXT NULL,
    source place_source NOT NULL DEFAULT 'manual',
    source_id TEXT NULL,
    verified_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX places_location_gist ON places USING GIST (location);
CREATE INDEX idx_places_category ON places (category);
CREATE INDEX idx_places_source ON places (source, source_id);
CREATE UNIQUE INDEX uq_places_source_source_id ON places (source, source_id) WHERE source_id IS NOT NULL;

CREATE TABLE place_category_links (
    place_id UUID NOT NULL REFERENCES places(id) ON DELETE CASCADE,
    category place_category NOT NULL,
    PRIMARY KEY (place_id, category)
);
CREATE INDEX idx_place_category_links_category ON place_category_links (category);

-- Lost pet posts
CREATE TABLE lost_pets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    pet_name TEXT NOT NULL,
    owner_phone_number TEXT NOT NULL, -- copied from users.phone_number in Uzbekistan format: +998 XX XXX XXXX
    owner_telegram_username TEXT NULL, -- copied from users.telegram_username when provided
    owner_phone_publication_consent BOOLEAN NOT NULL DEFAULT FALSE,
    last_seen_location GEOMETRY(POINT, 4326) NOT NULL,
    last_seen_latitude DOUBLE PRECISION GENERATED ALWAYS AS (ST_Y(last_seen_location::geometry)) STORED,
    last_seen_longitude DOUBLE PRECISION GENERATED ALWAYS AS (ST_X(last_seen_location::geometry)) STORED,
    additional_info TEXT NULL,
    is_resolved BOOLEAN NOT NULL DEFAULT FALSE,
    is_public BOOLEAN NOT NULL DEFAULT TRUE,
    comment_count INTEGER NOT NULL DEFAULT 0,
    view_count INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ NULL,
    deleted_by_id UUID NULL REFERENCES users(id) ON DELETE SET NULL -- who soft-deleted it (owner or moderator)
);
CREATE INDEX lost_pets_last_seen_location_gist ON lost_pets USING GIST (last_seen_location);
CREATE INDEX idx_lost_pets_created_at ON lost_pets (created_at DESC);
CREATE INDEX idx_lost_pets_user_id ON lost_pets (user_id);

CREATE TABLE lost_pet_photos (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lost_pet_id UUID NOT NULL REFERENCES lost_pets(id) ON DELETE CASCADE,
    photo_url TEXT NOT NULL,
    thumb_url TEXT NULL,
    position INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_lost_pet_photos_lost_pet_id_position ON lost_pet_photos (lost_pet_id, position);

-- In-app Lost Pet contact follow-ups (migration 20260928_0022)
-- A contact is recorded on the Contact Owner action. The first contact in a
-- cycle creates one follow-up with due_at = contact time + 1 hour. A partial
-- unique index on (lost_pet_id) where completed_at IS NULL prevents duplicates.
-- Follow-ups remain available on app checks. The notification worker uses these
-- existing records to send due push reminders without changing follow-up state.
CREATE TABLE lost_pet_contact_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lost_pet_id UUID NOT NULL REFERENCES lost_pets(id) ON DELETE CASCADE,
    owner_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    contacting_user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_lost_pet_contacts_lost_pet_id ON lost_pet_contact_events (lost_pet_id);

CREATE TABLE lost_pet_follow_ups (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lost_pet_id UUID NOT NULL REFERENCES lost_pets(id) ON DELETE CASCADE,
    owner_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    due_at TIMESTAMPTZ NOT NULL,
    completed_at TIMESTAMPTZ NULL,
    answer_yes BOOLEAN NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT lost_pet_follow_ups_answer_state CHECK (
        (completed_at IS NULL AND answer_yes IS NULL) OR
        (completed_at IS NOT NULL AND answer_yes IS NOT NULL)
    )
);
CREATE UNIQUE INDEX uq_lost_pet_follow_ups_pending ON lost_pet_follow_ups (lost_pet_id)
    WHERE completed_at IS NULL;
CREATE INDEX idx_lost_pet_follow_ups_owner_due ON lost_pet_follow_ups (owner_id, due_at);

-- Adoption posts
CREATE TABLE adoption_posts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    pet_name TEXT NOT NULL,
    owner_phone_number TEXT NOT NULL, -- copied from users.phone_number in Uzbekistan format: +998 XX XXX XXXX
    owner_telegram_username TEXT NULL,
    owner_phone_publication_consent BOOLEAN NOT NULL DEFAULT FALSE,
    additional_info TEXT NULL,
    is_resolved BOOLEAN NOT NULL DEFAULT FALSE,
    is_public BOOLEAN NOT NULL DEFAULT TRUE,
    comment_count INTEGER NOT NULL DEFAULT 0,
    view_count INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ NULL,
    deleted_by_id UUID NULL REFERENCES users(id) ON DELETE SET NULL -- who soft-deleted it (owner or moderator)
);
CREATE INDEX idx_adoption_posts_created_at ON adoption_posts (created_at DESC);
CREATE INDEX idx_adoption_posts_active_created_at ON adoption_posts (created_at DESC) WHERE deleted_at IS NULL;
CREATE INDEX idx_adoption_posts_user_id ON adoption_posts (user_id);

CREATE TABLE adoption_post_photos (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    adoption_post_id UUID NOT NULL REFERENCES adoption_posts(id) ON DELETE CASCADE,
    photo_url TEXT NOT NULL,
    thumb_url TEXT NULL,
    position INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_adoption_post_photos_post_id_position ON adoption_post_photos (adoption_post_id, position);

-- In-app Rehoming contact follow-ups (migration 20260928_0023)
-- Existing adoption posts default to is_resolved=false. The post row lock
-- serializes contacts, and the partial unique index enforces one pending cycle.
CREATE TABLE adoption_contact_events (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    adoption_post_id UUID NOT NULL REFERENCES adoption_posts(id) ON DELETE CASCADE,
    owner_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    contacting_user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_adoption_contacts_post_id ON adoption_contact_events (adoption_post_id);

CREATE TABLE adoption_follow_ups (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    adoption_post_id UUID NOT NULL REFERENCES adoption_posts(id) ON DELETE CASCADE,
    owner_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    due_at TIMESTAMPTZ NOT NULL,
    completed_at TIMESTAMPTZ NULL,
    answer_yes BOOLEAN NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT adoption_follow_ups_answer_state CHECK (
        (completed_at IS NULL AND answer_yes IS NULL) OR
        (completed_at IS NOT NULL AND answer_yes IS NOT NULL)
    )
);
CREATE UNIQUE INDEX uq_adoption_follow_ups_pending ON adoption_follow_ups (adoption_post_id)
    WHERE completed_at IS NULL;
CREATE INDEX idx_adoption_follow_ups_owner_due ON adoption_follow_ups (owner_id, due_at);

-- One row per person who opened a post or saw its Feed card (ADR-0024). Exactly one of user_id / guest_key is set.
-- guest_key is HMAC-SHA256 of the guest's random per-install id; the id itself is never stored.
CREATE TABLE post_views (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_kind TEXT NOT NULL CHECK (post_kind IN ('post', 'lost_pet', 'adoption')),
    post_id UUID NOT NULL,
    user_id UUID NULL REFERENCES users(id) ON DELETE CASCADE,
    guest_key TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK ((user_id IS NULL) <> (guest_key IS NULL)),
    CONSTRAINT uq_post_views_user UNIQUE (post_kind, post_id, user_id),
    CONSTRAINT uq_post_views_guest UNIQUE (post_kind, post_id, guest_key)
);
CREATE INDEX idx_post_views_user ON post_views (user_id);


Important constraints, indexes and rationale
------------------------------------------
- Use geometry(Point, 4326) and GIST indexes for all geospatial queries (nearby posts/cats). Use ST_DWithin for distance searches when querying in meters (note: ST_DWithin with geography is meter-accurate; if using geometry keep in mind the units).
- Posts.location is nullable for locationless observations. When present, generated latitude/longitude columns support geospatial reads.
- `posts.kind` is the user-facing observation purpose: `observation` or `needs_help`. A
  needs-help post requires location; a normal observation follows the normal optional-location
  policy. This is independent of cat-status metadata.
- Observation posts do not have tags or tag relations.
- New observations create a cat record automatically. The client may provide its optional name; if omitted the record remains unnamed (`unknown` for display). The client does not perform nearby-cat matching or existing-cat selection.
- Unique constraint (post_id, user_id) in likes enforces single-like policy. The like tables of the
  other targets (`lost_pet_likes`, `adoption_post_likes`, `forum_topic_likes`, `comment_likes`,
  migration `20261216_0042`) do the same with (target id, user_id).
- Soft-delete: queries should include WHERE deleted_at IS NULL where appropriate; consider adding partial indexes to speed up active-only queries. Example:
CREATE INDEX idx_posts_active_created_at ON posts (created_at DESC) WHERE deleted_at IS NULL;

Denormalized counters
---------------------
- posts.like_count and posts.comment_count and cats.total_observations/total_likes/total_contributors are denormalized for performance on feeds and cat pages.
- lost_pets.like_count, adoption_posts.like_count, forum_topics.like_count and comments.like_count
  (migration `20261216_0042`) are maintained like posts.like_count: +1 in the transaction that
  inserts a like row, -1 (never below 0) in the one that deletes it, and lowered on account
  deletion. They are global (likes of users the viewer blocked included, docs/BLOCKING.md).
- posts.view_count, lost_pets.view_count and adoption_posts.view_count count distinct viewers; each is incremented only when a new post_views row is inserted (ADR-0024).
- Update counters transactionally at the time of insert/delete where possible. If race conditions occur under heavy load, reconcile counters periodically with a background job (post-MVP), or use database triggers.

Transaction patterns and idempotency
-----------------------------------
- Migration `20261102_0030` adds `publication_operations` with account/key composite
  primary key, normalized payload fingerprint, fixed target UUID, attempt-owner token,
  state, lease and intended-object manifest. Reservation transactions release their
  connection before media work; publication writes and operation completion are atomic.
  Account deletion cascades operation records. See `PUBLICATION_RELIABILITY.md`.
- Creating a post (observation): transaction should
  1) insert post row
  2) update cats.total_observations, cats.total_contributors if this user is a new contributor (a simple upsert or check)
  3) set cats.first_seen_at/last_seen_at accordingly
  This should be implemented in application service layer; avoid heavy logic in DB. For safety, use a DB transaction to make the writes atomic.

- Deleting content: set deleted_at. Moderator actions should be recorded in an audit log (can be stored in application logs or a DB table if required). Keep soft-deleted content for appeals.

Search & pagination
-------------------
- Use cursor-based pagination for feeds and map tiles (paging by created_at,id) to avoid performance issues with large offsets.
- For map queries, return GeoJSON from backend; paginate by result windows (limit/offset or bounding box + limit).

Alembic / SQLAlchemy notes
--------------------------
- Represent PostGIS geometry columns in SQLAlchemy using GeoAlchemy2's Geometry type: Geometry(geometry_type='POINT', srid=4326).
- Use UUID columns with SQLAlchemy's UUID type or as postgresql.UUID; use server_default=text('gen_random_uuid()') when generating on DB side.
- Alembic migrations should enable extensions in a migration script or require DB admin to enable them.

Example SQLAlchemy column snippets (illustrative)
- from geoalchemy2 import Geometry
- Column('location', Geometry(geometry_type='POINT', srid=4326, management=True), nullable=False)
- Column('id', postgresql.UUID(as_uuid=True), primary_key=True, server_default=text('gen_random_uuid()'))

Operational notes (MVP)
-----------------------
- Backups: schedule nightly logical backups (pg_dump) and periodic physical backups. Store backups offsite (object storage). Test restore procedures regularly.
- Migrations: use Alembic for schema changes. Follow semantic migration naming and peer-review any migration that modifies existing data.
- Auth email matching uses `lower(trim(email))`; no Gmail dot or plus-address rewrites are applied. Migration `20260926_0021` adds a non-destructive unique expression index. It fails closed if a normalized collision exists; inspect those records manually and never merge user rows by email.
- Safe collision diagnostic before applying the index:
  `SELECT lower(trim(email)) AS normalized_email, count(*), array_agg(id) FROM users GROUP BY lower(trim(email)) HAVING count(*) > 1;`
- Local dev: recommend a docker-compose service for Postgres + PostGIS. Example image: postgis/postgis:15-3.4.

Sample docker-compose service for Postgres (dev)
-----------------------------------------------
postgres:
  image: postgis/postgis:15-3.4
  environment:
    POSTGRES_DB: mushukistan
    POSTGRES_USER: mushukistan
    POSTGRES_PASSWORD: mushukistan
  volumes:
    - ./data/postgres:/var/lib/postgresql/data
  ports:
    - "5432:5432"

Recommended queries & examples
-----------------------------
1) Nearby posts within X meters (use ST_DWithin with geography for meters accuracy):
SELECT id, ST_AsGeoJSON(location) as location_geojson, photo_url, created_at
FROM posts
WHERE deleted_at IS NULL
  AND ST_DWithin(location::geography, ST_SetSRID(ST_Point(:lon,:lat),4326)::geography, :radius_meters)
ORDER BY created_at DESC
LIMIT :limit;

2) Group observations by their automatically created cat record when displaying cat history:
SELECT c.id, c.name, count(p.id) as obs_count, ST_AsGeoJSON(c.canonical_location) as loc
FROM cats c
JOIN posts p ON p.cat_id = c.id
WHERE p.deleted_at IS NULL
  AND ST_DWithin(p.location::geography, ST_SetSRID(ST_Point(:lon,:lat),4326)::geography, :radius_meters)
GROUP BY c.id
ORDER BY obs_count DESC
LIMIT 50;

3) Feed (recent public posts):
SELECT p.id, p.description, p.photo_url, p.created_at, p.user_id, p.cat_id
FROM posts p
WHERE p.deleted_at IS NULL AND p.is_public = TRUE
ORDER BY p.created_at DESC
LIMIT :limit OFFSET :offset;
-- Prefer cursor pagination: WHERE (created_at, id) < (:last_created_at, :last_id)

4) Nearby cat-support places:
SELECT id, name, category, phone, website, opening_hours, ST_AsGeoJSON(location) as location_geojson
FROM places
WHERE is_active = TRUE
  AND category = ANY(:categories)
  AND ST_DWithin(location::geography, ST_SetSRID(ST_Point(:lon,:lat),4326)::geography, :radius_meters)
ORDER BY ST_Distance(location::geography, ST_SetSRID(ST_Point(:lon,:lat),4326)::geography)
LIMIT :limit;

Security & privacy considerations (DB-related)
----------------------------------------------
- Passwords: store only hashed password (bcrypt/argon2) in password_hash; never store plaintext. Normalized login email is unique and password login requires `email_verified=true`.
- Auth methods share one `users` row: `password_hash` and `google_subject` are independently nullable; `google_subject` is the stable unique provider key. Refresh sessions remain separate hashed-token rows. Account deletion keeps the Google subject on the inactive anonymized row as a tombstone while clearing login email/password.
- Sensitive PII: limit what is stored — do not store device identifiers in plain DB without hashing. Be careful with location retention policies for privacy-sensitive content.
- Data deletion: account deletion anonymizes the account, disables login, deletes likes (on cat posts, lost-pet and adoption posts, Forum topics and comments, lowering each stored `like_count`), hides/anonymizes owned posts/comments/lost-pet and rehoming posts, removes copied contact phone numbers, removes unanswerable pending Lost Pet and Rehoming follow-ups, preserves completed follow-ups without the deleted owner link, clears deleted-user contact-event links and report actor links where possible, and records the account's media keys in `media_deletion_jobs` for the worker to delete from R2 with retries (ADR-0025).
- Audit logs: keep moderator actions and important security events in write-once logs or a separate audit table. Don't store secrets in DB.

Data retention policy
---------------------
- Active account and content data is retained while the account or content remains active.
- Auth simplification requires no new migration. Keep IDs and credentials; apply
  the bounded linking and password-confirmation policy in AUTH.md under row locks.
- legacy_google_unbound is historical metadata, not an authorization rule.
- Account deletion anonymizes/deactivates the account and hides/anonymizes user-owned content according to `docs/legal/ACCOUNT_DELETION_POLICY.md`.
- Password reset records (`password_reset_tokens`) are kept for at most 24 hours.
- The repository includes `backend/scripts/cleanup_retention.py` for optional cleanup of some soft-deleted records, but production scheduling has not been verified.
- Do not publish a guaranteed automatic deletion period until production cleanup scheduling and backup retention are verified.
- Backups are not configured in the verified repository. If backups are enabled later, backup retention and deletion schedules must be documented before production release.

Open questions / decisions to confirm (these will affect final schema)
--------------------------------------------------------------------
1. Should we require unique human-friendly numeric IDs in addition to UUIDs for public references (e.g., cat numeric id visible in URLs)? If yes, we should add a serial 'seq' column.
2. Exact set of cat statuses: the docs list several; confirm the final enumeration and whether it changes often.
3. Do we need an explicit audit table for moderator actions now, or can app logs suffice for MVP?

Next steps (after approval)
--------------------------
- If you approve this design I will implement a first Alembic migration stub and provide a SQL file or Alembic migration script (not application code) for DB provisioning in dev/staging.
- I can also produce a short `docs/DB_QUERIES.md` with the most common queries used by the backend (nearby search, feed queries, leaderboards) optimized for the schema above.

Versioning and change control
-----------------------------
- Treat this file as authoritative. Any schema change must be accompanied by an entry in `docs/ADRS.md` explaining the reason and migration plan.

Appendix: rationale for key choices
----------------------------------
- UUID primary keys: avoid leaking cardinality and make merging data across environments easier. UUIDs are slightly larger but are standard for mobile-first apps.
- PostGIS SRID 4326: simplest and interoperable with mobile devices using lat/lon.
- Geometry + generated lat/lon columns: some clients and simple queries benefit from direct lat/lon; we keep them generated to avoid inconsistency.
- Notification push uses one lightweight Compose worker and PostgreSQL delivery rows. No Redis or external queue is required.

Notifications (migration `20261007_0025`)
---------------------------------------
- `users.last_active_at TIMESTAMPTZ NULL`: coarse authenticated launch/resume activity. `idx_users_active_last_activity` supports inactivity scans; writes are throttled to 15 minutes.
- `notification_preferences`: one row per user. Application writes and the worker idempotently normalize comments, replies, follow-ups, and inactivity to true, including legacy disabled rows and absent rows; historical migration defaults remain unchanged. `nearby_enabled` is the existing consent/eligibility flag, never normalized to true without consent and an authorized fix. The private `alert_location GEOMETRY(POINT,4326)` stores only the latest fix; withdrawal or unavailable permission/location clears it. `last_inactivity_cycle_at` is preserved. The existing point constraint and 500 m GiST lookup remain. No schema migration is required.
- `notifications`: recipient, nullable actor, structured kind/target/comment identifiers, creation/read timestamps, and unique event key. Recipient page and partial unread indexes support inbox reads. Actor deletion sets the actor reference null; recipient deletion removes inbox rows.
- `notification_devices`: Android device token ciphertext (Fernet), SHA-256 token hash for unique lookup, owner, and last seen timestamp. Raw tokens are not exposed by the API or normal logs.
- `notification_push_jobs`: one row per logical event and device (`UNIQUE(event_key,device_id)`), due/lease/attempt/status fields, optional inbox reference and activity-cycle snapshot. The worker claims with `FOR UPDATE SKIP LOCKED`, checks current eligibility, calls FCM outside originating transactions, and retries at 1, 5, and 30 minutes (four total attempts). Invalid tokens are removed; terminal failures remain recorded. Application-level deduplication cannot make an ambiguously acknowledged FCM request exactly once.
- `media_deletion_jobs` (migration `20261123_0036`): one row per R2 object key to delete (`UNIQUE(object_key)`), with reason, status (`pending`/`deleting`/`done`/`failed`), attempts, due time, lease and last error code; no user id or URL. Written in the account-deletion transaction; the notification worker claims with `FOR UPDATE SKIP LOCKED`, retries at 1 min, 5 min, 30 min, 2 h and 6 h (six attempts), then marks `failed` and emits `media_deletion_failed`. `done` rows are purged after 30 days (ADR-0025).
- `media_deletion_jobs.action` (migration `20261206_0039`): `delete` (account deletion, the default), `trash` (a deleted, removed or edited-away publication photo: copy to the private trash bucket, delete from the public bucket, purge the CDN URL) or `purge_trash` (delete the trash copy; set by a finished `trash` job, due 7 days later). Queuing a key whose job is `done` resets that job (ADR-0028).
- `users.suspended_at TIMESTAMPTZ NULL` (migration `20261206_0039`): set when a moderator suspends the account (with `is_active = false`), cleared on unsuspend and on account deletion. Distinguishes a suspension from a deletion tombstone. A partial index `idx_users_suspended` covers the suspended rows. The migration backfills `now()` for inactive accounts that are not deletion tombstones.
- `analytics_deletion_jobs` (migration `20261206_0039`): one row per PostHog distinct id to delete (`UNIQUE(distinct_id)`; the account id, no other data), with status (`pending`/`deleting`/`done`/`failed`), attempts, due time, lease, completion time and last error code. Written in the account-deletion transaction; the notification worker calls PostHog's person bulk delete with `delete_events`, retries at 5 min, 30 min, 2 h, 6 h, 12 h, 24 h and 24 h (eight attempts), then marks `failed` and sends an ops alert without the id. Jobs wait while `POSTHOG_API_HOST`, `POSTHOG_PROJECT_ID` or `POSTHOG_PERSONAL_API_KEY` is unset. Requeue failed jobs with `UPDATE analytics_deletion_jobs SET status='pending', attempts=0, next_attempt_at=now(), lease_until=NULL WHERE status='failed';`.
- Account deletion (PRIV-01, migration `20261206_0039` backfills earlier deletions): also clears `users.google_subject` (the Google account can sign up again), deletes `contact_reveals` the account made and those of its own lost-pet and rehoming posts, unlinks its `feedback` (the text stays, without the author) and queues its `analytics_deletion_jobs` row.

Removal reason (migration `20261211_0041`, QA P9)
-------------------------------------------------
- `notifications.removal_reason TEXT NULL`: the category a moderator chose when removing a
  publication (`child_safety`, `inappropriate`, `harassment`, `spam`, `other`). The CHECK
  `notifications_removal_reason_valid` allows a value only on `publication_removed` rows. Older
  notices and removals by older moderator apps have none.
- Additive: the previous release ignores the column, so a backend rollback needs no downgrade. The
  downgrade drops the column and the stored reasons. Covered by
  `backend/tests/test_removal_reason_migration.py`.

Password reset (migration `20261208_0040`, ADR-0029)
-----------------------------------------------------
```sql
CREATE TABLE password_reset_tokens (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    token_hash TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    expires_at TIMESTAMPTZ NOT NULL,
    used_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_password_reset_tokens_token_hash UNIQUE (token_hash)
);
CREATE INDEX idx_password_reset_tokens_user_created
    ON password_reset_tokens (user_id, created_at DESC);
CREATE INDEX idx_password_reset_tokens_created ON password_reset_tokens (created_at);
```

- One row per reset email (`AUTH.md` section 2.6). `token_hash` is the SHA-256 of the emailed
  token; the token itself is never stored. A link works once (`used_at`) and until `expires_at`
  (60 minutes). A successful reset sets `used_at` on every open row of the account.
- A Google-only account that asks for a reset gets a "sign in with Google" email and a row that
  is never usable (`used_at = expires_at = created_at`), so the per-account limits and the daily
  email cap count every reset email.
- Retention: rows are deleted 24 hours after `created_at` (by the next reset request and by the
  notification worker every minute), on account deletion, on a password change, and when Google
  claims the account. The rows hold no email address or IP.
- Additive table: a backend rollback needs no downgrade. The downgrade (local and test databases
  only) drops the table. Covered by `backend/tests/test_password_reset_migration.py`.

Forum (migration `20261202_0038`, ADR-0026)
--------------------------------------------
```sql
CREATE TABLE forum_topics (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    category TEXT NOT NULL CHECK (category IN
        ('health', 'food_care', 'behavior', 'street_cats', 'about_app')),
    title TEXT NOT NULL CHECK (char_length(title) BETWEEN 1 AND 120),
    body TEXT NOT NULL CHECK (char_length(body) BETWEEN 1 AND 5000),
    is_pinned BOOLEAN NOT NULL DEFAULT false,
    pinned_at TIMESTAMPTZ NULL,
    reply_count INTEGER NOT NULL DEFAULT 0 CHECK (reply_count >= 0),
    last_activity_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    edited_at TIMESTAMPTZ NULL,
    deleted_by_id UUID NULL REFERENCES users(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    deleted_at TIMESTAMPTZ NULL
);
CREATE INDEX idx_forum_topics_list ON forum_topics
    (is_pinned DESC, last_activity_at DESC, id DESC) WHERE deleted_at IS NULL;
CREATE INDEX idx_forum_topics_category_list ON forum_topics
    (category, is_pinned DESC, last_activity_at DESC, id DESC) WHERE deleted_at IS NULL;
CREATE INDEX idx_forum_topics_user_id_created_at ON forum_topics (user_id, created_at);
CREATE INDEX idx_forum_topics_deleted_by_id ON forum_topics (deleted_by_id);

CREATE TABLE forum_topic_photos (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    topic_id UUID NOT NULL REFERENCES forum_topics(id) ON DELETE CASCADE,
    photo_url TEXT NOT NULL,
    thumb_url TEXT NULL,
    position INTEGER NOT NULL DEFAULT 0 CHECK (position >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX idx_forum_topic_photos_topic_id_position ON forum_topic_photos (topic_id, position);
```

- Replies are rows of `comments` with `forum_topic_id` (fourth target of
  `comments_exactly_one_target`). The comment indexes are built `CONCURRENTLY`.
- `reply_count` is the global count of non-deleted replies, maintained on every reply write
  (create, delete, moderator/report delete, account deletion) like `comment_count`; API responses
  use the viewer-specific count (`docs/COMMENT_COUNTS.md`). `last_activity_at` is set at creation
  and on every new reply; it is not lowered when a reply is deleted.
- Categories are a check constraint, not a PostgreSQL enum type, so a later change is one
  constraint swap.
- `report_target_type` gains `forum_topic`; the value is added in its own autocommit step after the
  transactional part and is never used in the migration. `notifications.target_kind` and
  `publication_operations.target_kind` checks allow `forum_topic`.
- Downgrade (local and test databases only, never production) deletes all forum rows (reports,
  notifications and push jobs, publication operations, replies, topics), restores the previous
  checks and rebuilds `report_target_type` without `forum_topic`. Covered by
  `backend/tests/test_forum_migration.py` (upgrade, downgrade, upgrade with forum rows present).
- Account deletion anonymises the account's topics (title and text `[deleted]`, author null,
  unpinned, soft-deleted), marks their photo URLs deleted and queues the objects in
  `media_deletion_jobs`.

Likes on lost-pet posts, adoption posts, Forum topics and comments (migration `20261216_0042`)
----------------------------------------------------------------------------------------------
```sql
ALTER TABLE lost_pets      ADD COLUMN like_count INTEGER NOT NULL DEFAULT 0 CHECK (like_count >= 0);
ALTER TABLE adoption_posts ADD COLUMN like_count INTEGER NOT NULL DEFAULT 0 CHECK (like_count >= 0);
ALTER TABLE forum_topics   ADD COLUMN like_count INTEGER NOT NULL DEFAULT 0 CHECK (like_count >= 0);
ALTER TABLE comments       ADD COLUMN like_count INTEGER NOT NULL DEFAULT 0 CHECK (like_count >= 0);

-- One table per target, shaped exactly like `likes` (shown for lost pets; the others are
-- adoption_post_likes(adoption_post_id -> adoption_posts), forum_topic_likes(forum_topic_id ->
-- forum_topics) and comment_likes(comment_id -> comments)).
CREATE TABLE lost_pet_likes (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    lost_pet_id UUID NOT NULL REFERENCES lost_pets(id) ON DELETE CASCADE,
    user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_lost_pet_likes_lost_pet_id_user_id UNIQUE (lost_pet_id, user_id)
);
CREATE INDEX idx_lost_pet_likes_lost_pet_id ON lost_pet_likes (lost_pet_id);
CREATE INDEX idx_lost_pet_likes_user_id ON lost_pet_likes (user_id);
```

- Why one table per target and not one `target_type`/`target_id` table: every like row keeps a
  real foreign key with `ON DELETE CASCADE`, like the rest of the schema (the only polymorphic
  table, `reports`, has no foreign keys and is not counted); the existing `likes` table, the hot
  cat-post like path and the popular-feed index (`posts.like_count`) are not touched and no data
  moves; and each table stays as small and simple as `likes`. Forum replies are comments, so
  `comment_likes` covers comments on every publication and Forum replies alike.
- `is_liked_by_me` in API responses is read from these tables for the signed-in viewer (an
  `EXISTS` in the topic and comment queries, one query per page of lost-pet or adoption posts);
  `like_count` is the stored counter.
- Writes: a like locks the target row (`FOR UPDATE`), inserts with `ON CONFLICT DO NOTHING` and
  adds 1 to `like_count` only when a row was inserted; an unlike deletes the row and subtracts 1
  only when one was deleted. Lock order: a comment like locks only the comment row; comment
  deletion locks the publication row, then the comment; account deletion locks publications,
  then comments (its own and the ones it liked), each table sorted by id, so concurrent writes
  wait instead of deadlocking.
- Retention: a like lasts until it is retracted, its target is hard-deleted (cascade) or the
  account is deleted. Account deletion deletes the account's rows in all four tables and lowers
  each target's `like_count` by the number removed. Soft-deleting a target keeps its likes (they
  are no longer shown); likes other people gave a deleted account's comments are kept. A
  suspension writes nothing: the suspended account's likes keep counting, as on cat posts.
- Additive: the columns default to 0 without rewriting the tables; the previous release ignores
  the new tables and columns, so a backend rollback needs no downgrade. The downgrade (local and
  test databases only) drops the four tables and the four columns, losing these likes.

Friends (migration `20261216_0043`, docs/FRIENDS.md)
---------------------------------------------------
- `friend_requests` and `friendships` as in the DDL above. A friendship is stored once per pair
  with the smaller UUID in `user_low_id` (`friendships_ordered_pair` CHECK), so "are A and B
  friends" is one primary-key lookup and a duplicate pair cannot exist. Requests keep their final
  status (`accepted`, `declined`, `cancelled`) with `responded_at`; only `pending` rows are unique
  per direction.
- `notifications.kind` also allows `friend_request`, `friend_accepted` and `friend_post`;
  `notifications.target_kind` also allows `user` (friend request notices point at the other
  person). `notification_preferences.friend_posts_enabled BOOLEAN NOT NULL DEFAULT true`.
- Blocking deletes the pair's friendship and cancels its pending requests in the block
  transaction. Account deletion deletes the account's friendships and friend requests in both
  directions, and the friend notices it sent or that point at it.
- Retention: friend requests that are no longer pending stay until either account is deleted.
  Only the last 7 days are needed for the rate limits; no cleanup job exists yet.
- Downgrade (local and test databases only, never production) deletes friend notifications and
  their push jobs, restores the previous notification checks and drops the column and both
  tables. Covered by `backend/tests/test_friends_migration.py`.

Document history
----------------
- 2026-07-23: Initial draft (MVP-focused) by engineering.
- 2026-12-16: Likes on lost-pet posts, adoption posts, Forum topics and comments (migration
  `20261216_0042`): four like tables and `like_count` columns.
- 2026-12-16: Friends: `friend_requests`, `friendships`, friend notification kinds and the
  `friend_posts_enabled` preference (migration `20261216_0043`).



