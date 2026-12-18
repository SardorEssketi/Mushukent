# Friends

Status: implemented on branch `feat/friends` (migration `20261216_0043`, ADR-0033).

Two users become friends when one sends a friend request and the other accepts it. Friends see
each other's new public posts and listings in the Feed's «Друзья» filter and, if they want, as
notifications.

## Owner decisions

- **The friends list is private.** Only the user sees their own list (`GET /users/me/friends`). No
  endpoint returns another user's friends or requests.
- **The friend count is public.** `friend_count` is on every profile (`GET /users/{id}` and
  `GET /users/me`), for everyone, including anonymous visitors. It counts friends whose accounts are
  active: deleted and suspended accounts are not counted.

## States

From the signed-in viewer's side (`friendship_status` on `GET /users/{id}`):

| Status | Meaning | Profile button |
|---|---|---|
| `none` | Nothing between the two | «Добавить в друзья» |
| `request_sent` | The viewer's request is pending | «Заявка отправлена»; a tap offers to withdraw it |
| `request_received` | The other user's request is pending | «Принять заявку» and «Отклонить» |
| `friends` | Friends | «В друзьях»; a tap asks before removing |

Guests see «Добавить в друзья», which opens the sign-in gate. The button is hidden on the viewer's
own profile and on the profile of a user the viewer blocked.

Rules:

- Sending a request to someone who already asked you accepts their request.
- Repeating a send while a request is pending, or while you are friends, changes nothing.
- Declining is silent: the sender is not notified. Their view goes back to `none`.
- Withdrawing a request also removes the recipient's notification about it.
- Removing a friend is silent and takes effect for both users at once.

## Anti-spam

Per sender, counting every request sent (any later status):

| Setting | Default | |
|---|---|---|
| `FRIEND_REQUEST_LIMIT_PER_HOUR` | 20 | requests in the last hour |
| `FRIEND_REQUEST_LIMIT_PER_DAY` | 50 | requests in the last 24 hours |
| `FRIEND_REQUEST_LIMIT_PER_RECIPIENT_WEEK` | 3 | requests to the same person in 7 days |

Over a limit the API answers 429 `FRIEND_REQUEST_RATE_LIMITED` with `Retry-After` (seconds until
the oldest counted request leaves the window). Accepting is never limited. The check and the insert
run under a transaction-scoped advisory lock per sender, so parallel sends cannot pass the limit.

## Consistency

- Every change of one pair (send, accept, decline, withdraw, remove, block) takes the advisory lock
  `friend_pair:<low>:<high>`. Crossing requests therefore resolve into one friendship, and a block
  cannot race an accept.
- Send and accept lock both users' rows (`FOR SHARE`); account deletion locks the account row
  (`FOR UPDATE`) first, so no friendship or request can be written for an account being deleted.
- A friendship is one row per pair (`user_low_id < user_high_id`), so it cannot be duplicated.

## Blocking, suspension, deletion

- A block deletes the friendship and cancels pending requests both ways (docs/BLOCKING.md). Unblocking
  does not restore it.
- Suspended accounts are left out of friend lists, request lists, counts and the Friends feed, and
  cannot receive requests (404 `USER_NOT_FOUND`). Unsuspending brings their friendships back as they
  were; they were never deleted.
- Account deletion deletes the account's friendships, its friend requests in both directions and the
  friend notices it sent or that point at it.

## Friends feed

`GET /feed?filter=friends` (signed-in only, 401 otherwise): public posts, lost-pet and adoption
listings by the viewer's friends, newest first, in the same mixed keyset as `recent`, with blocks
and suspensions applied. Private posts are not included, also for moderators. The app shows the
«Друзья» filter only to signed-in users.

## Notifications

| Kind | To | Target | Push |
|---|---|---|---|
| `friend_request` | the recipient | `user` = sender | always |
| `friend_accepted` | the sender | `user` = the friend who accepted | always |
| `friend_post` | every friend | the new post, lost-pet or adoption listing | only with `friend_posts_enabled` |

- `friend_post` is created when a public post, lost-pet or adoption listing is published, and when a
  private post becomes public (once per friend and publication: `event_key`
  `friend_post:<friend>:<kind>:<id>`). It is one bulk `INSERT … SELECT` in the publication's
  transaction, so a large friend list does not cost one query per friend.
- The preference «Посты друзей» (`friend_posts_enabled`, default on) controls both the in-app notice
  and the push.
- The push worker checks again before sending: the actor is still active and not blocked, the request
  is still pending or the two are still friends, and for `friend_post` the toggle is on and the
  publication is still public (not deleted or resolved).
- Opening a `friend_request`/`friend_accepted` notice or push opens the person's profile; a
  `friend_post` opens the publication.

## Analytics

Server-side PostHog events without properties: `friend_request_sent`, `friend_request_accepted`
(also when a send accepts a pending request), `friend_removed`.

## Client

- Public profile: friend count line under the counters; the friend button (optimistic, rolled back
  with a SnackBar on failure; 429 says «Вы отправили много заявок. Попробуйте позже.»).
- Own profile: the friend count opens «Друзья» (`/profile/friends`); a «Друзья» row in the profile
  links. The screen shows incoming requests (accept, decline) and the friends list (open profile,
  remove after confirmation).
- Feed: «Друзья» filter for signed-in users, with its own empty state.
- Settings → Notifications: «Посты друзей» switch.

## Not included

- Showing another user's friends, mutual friends, friend suggestions.
- A list of outgoing requests in the app (the API has `direction=outgoing`).
- Cleanup of old non-pending requests (see docs/DATABASE.md, retention).
