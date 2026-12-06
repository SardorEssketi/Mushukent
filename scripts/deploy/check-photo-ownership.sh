#!/bin/sh
# READ-ONLY check for AZ-01 (a post or cat pointing at another user's stored photo). It changes
# nothing: one psql session with default_transaction_read_only=on inside BEGIN READ ONLY; no
# writes, no files, no R2 calls, no secrets. Output: counts and row/account ids (pseudonymous
# UUIDs), never emails, names, text or URLs. Keep the output private: do not commit it.
#
# Run it from the operator's machine (same pattern as remote-inspect.sh):
#   ssh "$(bash scripts/deploy/ssh-target.sh)" 'sh -s' < scripts/deploy/check-photo-ownership.sh
# Local test against another container: DB_CONTAINER=<name> sh scripts/deploy/check-photo-ownership.sh
#
# Sections:
#   1. objects used by more than one account (the AZ-01 pattern; one owner reusing their own
#      photo is not listed);
#   2. post photos and cat covers whose file was not uploaded for that row (keys contain the id
#      of the row they were uploaded for), i.e. created from a client-supplied URL;
#   3. deletion jobs for objects that a live record still uses (done = the object is gone).
# Deletion jobs are purged 30 days after completion, so section 3 cannot see older deletions.
DB_CONTAINER=${DB_CONTAINER:-mushukistan-db}
# Every stored media reference, with its owner and whether its record is live. A read-only
# transaction cannot create views, so each query repeats this as a WITH clause.
KEYED="refs AS (
  SELECT 'post' AS kind, p.id AS row_id, p.id AS own_id, p.user_id AS owner_id,
         p.deleted_at IS NULL AS live, p.photo_url AS url FROM posts p
  UNION ALL SELECT 'post_thumb', p.id, p.id, p.user_id, p.deleted_at IS NULL, p.thumb_url FROM posts p
  UNION ALL SELECT 'post_photo', ph.id, ph.id, p.user_id, p.deleted_at IS NULL, ph.photo_url
    FROM post_photos ph JOIN posts p ON p.id = ph.post_id
  UNION ALL SELECT 'post_photo_thumb', ph.id, ph.id, p.user_id, p.deleted_at IS NULL, ph.thumb_url
    FROM post_photos ph JOIN posts p ON p.id = ph.post_id
  UNION ALL SELECT 'lost_pet_photo', x.id, x.id, l.user_id, l.deleted_at IS NULL, x.photo_url
    FROM lost_pet_photos x JOIN lost_pets l ON l.id = x.lost_pet_id
  UNION ALL SELECT 'lost_pet_thumb', x.id, x.id, l.user_id, l.deleted_at IS NULL, x.thumb_url
    FROM lost_pet_photos x JOIN lost_pets l ON l.id = x.lost_pet_id
  UNION ALL SELECT 'adoption_photo', x.id, x.id, a.user_id, a.deleted_at IS NULL, x.photo_url
    FROM adoption_post_photos x JOIN adoption_posts a ON a.id = x.adoption_post_id
  UNION ALL SELECT 'adoption_thumb', x.id, x.id, a.user_id, a.deleted_at IS NULL, x.thumb_url
    FROM adoption_post_photos x JOIN adoption_posts a ON a.id = x.adoption_post_id
  UNION ALL SELECT 'forum_photo', x.id, x.id, t.user_id, t.deleted_at IS NULL, x.photo_url
    FROM forum_topic_photos x JOIN forum_topics t ON t.id = x.topic_id
  UNION ALL SELECT 'forum_thumb', x.id, x.id, t.user_id, t.deleted_at IS NULL, x.thumb_url
    FROM forum_topic_photos x JOIN forum_topics t ON t.id = x.topic_id
  UNION ALL SELECT 'cat_cover', c.id, c.id, c.created_by, c.deleted_at IS NULL, c.cover_photo_url
    FROM cats c
  UNION ALL SELECT 'avatar', u.id, u.id, u.id, u.is_active, u.avatar_url FROM users u
), keyed AS (
  SELECT kind, row_id, own_id, owner_id, live,
         substring(url from '((?:posts|users/avatars|cats/covers|lost-pets|adoption|forum)/[^?#]*)$') AS key
  FROM refs WHERE url IS NOT NULL AND url NOT LIKE 'deleted://%'
)"
docker exec -i -e PGOPTIONS='-c default_transaction_read_only=on' "$DB_CONTAINER"   sh -c 'psql -X -q -v ON_ERROR_STOP=1 -U "${POSTGRES_USER:-postgres}" -d "${POSTGRES_DB:-postgres}"' <<SQL
BEGIN READ ONLY;
\pset footer on
\echo '=== 0. references that are not a recognisable media key (review by hand)'
WITH ${KEYED} SELECT kind, row_id, owner_id, live FROM keyed WHERE key IS NULL;
\echo '=== 1. objects used by more than one account'
WITH ${KEYED} SELECT left(key, 40) || '...' AS key_start,
       count(DISTINCT coalesce(owner_id::text, 'none')) AS accounts,
       string_agg(kind || ' ' || row_id || ' owner=' || coalesce(owner_id::text, 'none')
                  || CASE WHEN live THEN ' live' ELSE ' deleted' END, E'\n' ORDER BY kind) AS refs
FROM keyed WHERE key IS NOT NULL
GROUP BY key HAVING count(DISTINCT coalesce(owner_id::text, 'none')) > 1;
\echo '=== 2. post photos and cat covers not uploaded for their row (client-supplied URL)'
WITH ${KEYED} SELECT k.kind, k.row_id, k.owner_id, k.live, p.created_at::date AS created
FROM keyed k LEFT JOIN post_photos ph ON k.kind = 'post_photo' AND ph.id = k.row_id
LEFT JOIN posts p ON p.id = ph.post_id
WHERE k.kind IN ('post_photo', 'cat_cover') AND k.key IS NOT NULL
  AND position(k.own_id::text IN k.key) = 0
  AND (p.id IS NULL OR position(p.id::text IN k.key) = 0)
ORDER BY created NULLS LAST;
\echo '=== 3. deletion jobs for objects a live record still uses (done = object deleted)'
WITH ${KEYED} SELECT j.status, j.reason, j.completed_at::date AS completed, k.kind, k.row_id, k.owner_id
FROM media_deletion_jobs j JOIN keyed k ON k.key = j.object_key
WHERE k.live ORDER BY j.completed_at NULLS LAST;
\echo '=== summary'
WITH ${KEYED} SELECT (SELECT count(*) FROM (SELECT key FROM keyed WHERE key IS NOT NULL GROUP BY key
          HAVING count(DISTINCT coalesce(owner_id::text, 'none')) > 1) s) AS shared_objects,
       (SELECT count(DISTINCT j.id) FROM media_deletion_jobs j JOIN keyed k ON k.key = j.object_key
          WHERE k.live AND j.status = 'done') AS objects_deleted_while_in_use;
ROLLBACK;
SQL
