# User Blocking

Status: implemented on branch `fix/user-blocking` (resolves audit finding F-01).

## Decision

Before this change a block was stored in `user_blocks` and nothing else read it, so blocking looked like protection but changed nothing. Blocking is now enforced **on the server, in the query layer**, with one shared rule. The Flutter client does not filter anything itself; it only reloads data after a block change.

### Rule

A block between two users is **symmetric in effect**. If a row exists in `user_blocks` in either direction, then for those two users:

1. **Content is invisible both ways.** Neither user sees the other's observations, lost-pet posts, adoption posts, Forum topics or comments (including Forum replies) in the feed, map, lists, the Forum, cat pages, comment threads, user activity lists or notifications.
2. **Interaction is rejected as "not found".** Commenting, replying, liking (cat posts, lost-pet and adoption posts, Forum topics, comments and Forum replies) and "Contact owner" against the other user's content return the same 404 as a missing item (`POST_NOT_FOUND`, `LOST_PET_NOT_FOUND`, `ADOPTION_POST_NOT_FOUND`, `FORUM_TOPIC_NOT_FOUND`, `COMMENT_NOT_FOUND`, `LOST_PET_NOT_ACTIVE`, `ADOPTION_POST_NOT_ACTIVE`). A blocked user is not told that they are blocked.
3. **No notifications.** A comment/reply notification, its push job and nearby-lost-pet alerts are not created between blocked users. Notifications that already exist are hidden (and not counted as unread) while the block exists. A push that was queued before the block is cancelled by the worker at delivery time.

Directionality: *who* blocked is stored (`blocker_id` -> `blocked_id`) so only the blocker can remove the block and sees it in their blocked list. Visibility and interaction rules do not depend on the direction. If both users block each other, both rows must be removed before content is visible again.

### What is deliberately not affected

- **Anonymous visitors and third parties** see everyone's content. Blocking one person never changes what other users see.
- **Public profiles** stay reachable (`GET /users/{id}`), because the blocker needs a place to unblock, and the profile now says whether the viewer has blocked that user (`is_blocked_by_viewer`). Their post and comment *lists* are empty for the blocked pair.
- **Own content**: editing and deleting your own posts is unchanged. Retracting a like (`DELETE /posts/{id}/likes`, and the same on lost-pet posts, adoption posts, Forum topics and comments) stays allowed so old likes can be removed.
- **Moderation** is unaffected: moderator routes do not apply block filters.
- **Reports** against a user's content use their own read path and are not filtered.
- **Existing data is kept.** Blocking never deletes likes, comments or notifications, so unblocking restores everything (friendships are the exception, see below). `like_count` is global and still includes a blocked user's likes, on every target (cat posts, lost-pet and adoption posts, Forum topics, comments). `comment_count` in API responses is viewer-specific and matches the comment list (see "Comment counts" below).
- **Aggregates not tied to a viewer** (leaderboards, `GET /places`, cat records in non-map list views) are not filtered. Map pins and cat observation histories are filtered because they expose individual observations.
- **Replies to a hidden comment** from third parties stay visible (they are the third party's content); the client already renders a reply with a missing parent as a top-level comment.
- Account deletion still removes block rows in both directions (unchanged).

### Friends (docs/FRIENDS.md)

- **A block ends the friendship.** In the same transaction as the new `user_blocks` row, the pair's `friendships` row is deleted and every pending `friend_requests` row between them, in either direction, becomes `cancelled`. Unblocking does not restore the friendship; either user has to send a new request.
- While a block exists, sending or accepting a request answers 404 `USER_NOT_FOUND`, as if the account did not exist; withdrawing and removing find nothing to change (204) and declining finds no request (404 `FRIEND_REQUEST_NOT_FOUND`). The other user is not told.
- The pair is left out of both users' friend and request lists and of the Friends feed. `friend_count` on public profiles is not viewer-specific and is not affected by blocks (a block removes the friendship anyway).
- Friend notifications (`friend_request`, `friend_accepted`, `friend_post`) are not created between blocked users; existing ones are hidden like other notifications, and queued pushes are dropped by the worker.
- Block and friend changes of one pair take the same transaction-scoped advisory lock (`friend_pair:<low>:<high>`), so a block and a concurrent accept cannot leave a friendship next to a block.

### Where the rule lives

`backend/app/infrastructure/repositories/blocking.py` provides `blocked_between`, `exclude_blocked` (SQL predicate, used in WHERE clauses so pagination stays correct) and `users_are_blocked` (single check used before writes). Read paths call `exclude_blocked` with the viewer id; write paths either use the same filter when loading the target (posts, likes) or call `users_are_blocked` (lost-pet/adoption comments and contact, replies, notification creation, worker delivery).

Because enforcement is on every read, a race between a block and an in-flight interaction is harmless: anything written just before the block commits is hidden by the read-time filter, and the worker re-checks blocks before sending a push. Duplicate or concurrent block requests collapse into one row (`INSERT ... ON CONFLICT DO NOTHING` on the unique `(blocker_id, blocked_id)`).

Public read endpoints that now apply the filter accept an optional access token (`/feed`, `/posts/{id}`, comment lists, `/lost-pets`, `/lost-pets/map`, `/lost-pets/{id}`, `/adoption-posts`, `/adoption-posts/{id}`, `/cats`, `/cats/{id}`, `/cats/{id}/posts`, `/users/{id}`, `/users/{id}/posts`, `/users/{id}/comments`, `/forum/topics`, `/forum/topics/{id}`, `/forum/topics/{id}/comments`). Without a token they behave exactly as before. As with `/feed` before, an invalid token on these routes now returns 401 so the client refreshes it.

### Query cost (measured)

On a disposable PostGIS database with 200,000 posts, 600,000 comments and a viewer with 100 block relations, through the real repository code: recent feed 8.9 ms -> 10.4 ms, popular feed 143.6 ms -> 143.4 ms (its existing sequential scan dominates), mixed feed key query 68 ms -> 80 ms. The two directions are two separate `NOT EXISTS` conditions because that planned as index-friendly anti joins (about 35 ms in a raw-SQL test), while `NOT (a OR b)` and an `OR` inside one subquery planned as per-row subplans (150-240 ms).

## API

| Method | Path | Behaviour |
|---|---|---|
| POST | `/users/{id}/block` | Idempotent (204 on repeat). 404 for unknown/inactive user, 422 for self |
| DELETE | `/users/{id}/block` | Idempotent (204 even when no block exists). Only removes the caller's own block |
| GET | `/users/me/blocks` | Caller's blocks, newest first: `id`, `name`, `avatar_url`, `blocked_at` |
| GET | `/users/{id}` | Adds `is_blocked_by_viewer` (false for anonymous viewers) |
| POST | `/users/{id}/block` | Also deletes the pair's friendship and cancels pending friend requests both ways |

## Client

- Profile overflow menu offers Block or Unblock depending on `is_blocked_by_viewer`; both show a snackbar and failures show "Could not update the block".
- The profile of a user the viewer blocked replaces the recent-posts list with a notice («Вы заблокировали этого пользователя. Его публикации и комментарии от вас скрыты.») and an Unblock button; the counters do not open the hidden lists.
- Settings > Blocked users lists blocked accounts with an Unblock button.
- After any change the client bumps `postMutationRevisionProvider` (feed, map, post, profile and activity providers reload), reloads the friend lists and counts, and refreshes the unread-notification badge.
- The friend button is hidden on the profile of a user the viewer blocked.
- Public reads that the server filters are sent with the viewer's token (previously several were explicitly anonymous).

## Comment counts

The `comment_count` returned with a post (any kind, including Needs Help), lost-pet post or adoption
post is the number of comments **the same viewer** gets from that publication's comment list, all
pages together (top-level comments and replies, the list is flat). Both use one predicate,
`backend/app/infrastructure/repositories/comment_visibility.py`:

- the comment is not soft-deleted (user deletion, moderator deletion, report action, and account
  deletion all soft-delete);
- no block exists between the viewer and the comment's author, in either direction;
- anonymous viewers are not affected by blocks.

The count is computed in the same SQL as the publication (a correlated count on the comment target
index that PostgreSQL evaluates only for the rows of the returned page) or, for lost-pet and adoption
pages, in one grouped query per page. Blocking and unblocking change counts immediately, with no
counter writes.

The stored `comment_count` columns (`posts`, `lost_pets`, `adoption_posts`) are still maintained on
every write (create, delete, moderator/report delete, account deletion) and stay global, but no API
response reads them. Historic drift in them is therefore not visible to users; see
`docs/COMMENT_COUNTS.md` for the optional, operator-run reconciliation.

## Known limits

- A Forum reply by a user hidden from the viewer by a block still moves the topic up the list for everyone (`last_activity_at` is global, ADR-0026); the reply itself stays hidden.

- `like_count` includes likes from blocked users (see above).
- Liking a comment also requires its publication to be visible to the viewer: a comment of a
  third party under the post of a blocked or suspended author answers `COMMENT_NOT_FOUND` (that
  post and its comments are hidden from the viewer anyway).
- Android behaviour was not exercised; the code is shared with Flutter Web.
- A comment or like written in the instant before a block commits is stored but hidden; it is not deleted.
