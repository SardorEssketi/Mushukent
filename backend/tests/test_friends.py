# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Friends (docs/FRIENDS.md): requests, friendships, limits, blocking, account deletion,
suspension, the friends feed, friend notifications and their push delivery.

Every test runs against the disposable integration database (see conftest.py).
"""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from cryptography.fernet import Fernet
from fastapi.testclient import TestClient
from sqlalchemy import func, select

from app.core.config import Settings
from app.core.container import AppContainer
from app.features.auth.infrastructure.tokens import JoseAccessTokenService
from app.features.notifications.application.worker import NotificationWorker, push_copy_key
from app.features.notifications.infrastructure.repository import NotificationRepository
from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager
from app.infrastructure.repositories.friendships import ordered_pair
from app.main import app
from tests.test_blocking import (
    API,
    Person,
    _Sender,
    feed_ids,
    make_adoption,
    make_lost_pet,
    make_post,
    make_user,
    notification_items,
)
from tests.test_likes_all_targets import LIKE_MODEL, like, make_comment, make_topic, stored
from tests.test_posts import FakeObjectStorage, _jpeg_bytes, _with_photo

# --------------------------------------------------------------------------- fixtures


@pytest.fixture()
def runtime(monkeypatch: pytest.MonkeyPatch, db_session_manager: DatabaseSessionManager):
    monkeypatch.setenv("JWT_SECRET_KEY", "test-secret-key")
    monkeypatch.setenv("JWT_ISSUER", "mushukistan-api")
    monkeypatch.setenv("JWT_AUDIENCE", "mushukistan-mobile")
    monkeypatch.setenv("GOOGLE_OAUTH_CLIENT_ID", "google-client-id")
    settings = Settings()
    app.state.container = AppContainer(
        settings=settings,
        db_session_manager=db_session_manager,
        object_storage=FakeObjectStorage(),
    )
    app.dependency_overrides.clear()
    try:
        yield SimpleNamespace(
            settings=settings,
            token_service=JoseAccessTokenService(settings),
            manager=db_session_manager,
        )
    finally:
        app.dependency_overrides.clear()


@pytest.fixture()
def client(runtime):
    with TestClient(app, raise_server_exceptions=False) as test_client:
        yield test_client


# ---------------------------------------------------------------------------- helpers


def send(client: TestClient, sender: Person, target: Person | UUID):
    target_id = target.id if isinstance(target, Person) else target
    return client.post(f"{API}/users/{target_id}/friend-request", headers=sender.h)


def befriend(client: TestClient, a: Person, b: Person) -> None:
    assert send(client, a, b).status_code == 200
    response = client.post(f"{API}/users/{a.id}/friend-request/accept", headers=b.h)
    assert response.status_code == 200, response.text
    assert response.json()["data"]["status"] == "friends"


def profile(client: TestClient, user: Person, viewer: Person | None) -> dict:
    response = client.get(f"{API}/users/{user.id}", headers=viewer.h if viewer else {})
    assert response.status_code == 200, response.text
    return response.json()["data"]


def list_ids(client: TestClient, viewer: Person, path: str, **params) -> list[str]:
    ids: list[str] = []
    cursor = None
    for _ in range(20):
        query = {"limit": 2, **params}
        if cursor:
            query["cursor"] = cursor
        response = client.get(f"{API}{path}", params=query, headers=viewer.h)
        assert response.status_code == 200, response.text
        data = response.json()["data"]
        ids.extend(item["id"] for item in data["items"])
        cursor = data.get("next_cursor")
        if not cursor:
            return ids
    raise AssertionError("list did not terminate")


def count_rows(runtime, model) -> int:
    with runtime.manager.session_scope() as session:
        return int(session.scalar(select(func.count()).select_from(model)) or 0)


def add_requests(runtime, sender: Person, recipient_ids: list[UUID], *, ago: timedelta) -> None:
    """Historic (cancelled) requests, to fill the sender's limit windows."""
    with runtime.manager.session_scope() as session:
        for recipient_id in recipient_ids:
            session.add(
                schema.FriendRequest(
                    sender_id=sender.id,
                    recipient_id=recipient_id,
                    status="cancelled",
                    created_at=datetime.now(UTC) - ago,
                )
            )


def suspend(runtime, user: Person) -> None:
    with runtime.manager.session_scope() as session:
        row = session.get(schema.User, user.id)
        row.is_active = False
        row.suspended_at = datetime.now(UTC)


def unsuspend(runtime, user: Person) -> None:
    with runtime.manager.session_scope() as session:
        row = session.get(schema.User, user.id)
        row.is_active = True
        row.suspended_at = None


def kinds(client: TestClient, viewer: Person) -> list[str]:
    return [item["kind"] for item in notification_items(client, viewer)]


# ------------------------------------------------------------------- requests and states


def test_send_and_accept_request_with_states_counts_and_notifications(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")

    sent = send(client, alice, bob)
    assert sent.status_code == 200, sent.text
    assert sent.json()["data"] == {"status": "request_sent", "friend_count": 0}
    assert profile(client, bob, alice)["friendship_status"] == "request_sent"
    assert profile(client, alice, bob)["friendship_status"] == "request_received"

    [notice] = notification_items(client, bob)
    assert notice["kind"] == "friend_request"
    assert notice["target_kind"] == "user" and notice["target_id"] == str(alice.id)
    assert notice["actor_name"] == "Alice"

    accepted = client.post(f"{API}/users/{alice.id}/friend-request/accept", headers=bob.h)
    assert accepted.status_code == 200
    assert accepted.json()["data"] == {"status": "friends", "friend_count": 1}
    assert profile(client, bob, alice)["friendship_status"] == "friends"
    [accepted_notice] = notification_items(client, alice)
    assert accepted_notice["kind"] == "friend_accepted"
    assert accepted_notice["target_id"] == str(bob.id)

    # The count is public; the relation only for a signed-in viewer who is someone else.
    anonymous = profile(client, alice, None)
    assert anonymous["friend_count"] == 1 and "friendship_status" not in anonymous
    own = profile(client, alice, alice)
    assert own["friend_count"] == 1 and "friendship_status" not in own
    me = client.get(f"{API}/users/me", headers=alice.h).json()["data"]
    assert me["friend_count"] == 1
    with runtime.manager.session_scope() as session:
        assert session.scalar(select(schema.FriendRequest.status)) == "accepted"


def test_repeated_send_is_idempotent_and_creates_nothing(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    for _ in range(3):
        response = send(client, alice, bob)
        assert response.status_code == 200
        assert response.json()["data"]["status"] == "request_sent"
    assert count_rows(runtime, schema.FriendRequest) == 1
    assert kinds(client, bob) == ["friend_request"]

    befriend_response = client.post(f"{API}/users/{alice.id}/friend-request/accept", headers=bob.h)
    assert befriend_response.status_code == 200
    for sender, target in ((alice, bob), (bob, alice)):
        again = send(client, sender, target)
        assert again.status_code == 200
        assert again.json()["data"] == {"status": "friends", "friend_count": 1}
    assert count_rows(runtime, schema.FriendRequest) == 1
    assert count_rows(runtime, schema.Friendship) == 1
    assert kinds(client, alice) == ["friend_accepted"]


def test_sending_to_someone_who_asked_you_accepts_their_request(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    assert send(client, alice, bob).status_code == 200
    response = send(client, bob, alice)
    assert response.status_code == 200
    assert response.json()["data"] == {"status": "friends", "friend_count": 1}
    assert count_rows(runtime, schema.FriendRequest) == 1
    assert count_rows(runtime, schema.Friendship) == 1
    assert kinds(client, alice) == ["friend_accepted"]


def test_invalid_targets(client, runtime):
    alice, bob, carol = (make_user(runtime, name) for name in ("Alice", "Bob", "Carol"))
    own = send(client, alice, alice)
    assert own.status_code == 422
    unknown = send(client, alice, uuid4())
    assert unknown.status_code == 404 and unknown.json()["error"]["code"] == "USER_NOT_FOUND"
    suspend(runtime, carol)
    assert send(client, alice, carol).json()["error"]["code"] == "USER_NOT_FOUND"
    # A block either way answers like an unknown user (the block is not revealed).
    assert client.post(f"{API}/users/{alice.id}/block", headers=bob.h).status_code == 204
    for sender, target in ((alice, bob), (bob, alice)):
        blocked = send(client, sender, target)
        assert blocked.status_code == 404
        assert blocked.json()["error"]["code"] == "USER_NOT_FOUND"
    assert count_rows(runtime, schema.FriendRequest) == 0
    assert client.post(f"{API}/users/{bob.id}/friend-request").status_code == 401


def test_cancel_removes_the_notice_and_is_idempotent(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    assert send(client, alice, bob).status_code == 200
    for _ in range(2):
        cancelled = client.delete(f"{API}/users/{bob.id}/friend-request", headers=alice.h)
        assert cancelled.status_code == 204
    assert profile(client, bob, alice)["friendship_status"] == "none"
    assert notification_items(client, bob) == []
    with runtime.manager.session_scope() as session:
        assert session.scalar(select(schema.FriendRequest.status)) == "cancelled"
    # Sending again makes a new request; the cancelled one stays for the limits.
    assert send(client, alice, bob).json()["data"]["status"] == "request_sent"
    assert count_rows(runtime, schema.FriendRequest) == 2
    # Cancelling only ever touches the caller's own request.
    assert client.delete(f"{API}/users/{alice.id}/friend-request", headers=bob.h).status_code == 204
    assert profile(client, bob, alice)["friendship_status"] == "request_sent"


def test_decline_is_silent_and_accept_or_decline_need_a_request(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    missing = client.post(f"{API}/users/{alice.id}/friend-request/accept", headers=bob.h)
    assert missing.status_code == 404
    assert missing.json()["error"]["code"] == "FRIEND_REQUEST_NOT_FOUND"
    assert (
        client.post(f"{API}/users/{alice.id}/friend-request/decline", headers=bob.h).status_code
        == 404
    )
    assert send(client, alice, bob).status_code == 200
    # The sender cannot accept their own request.
    assert (
        client.post(f"{API}/users/{bob.id}/friend-request/accept", headers=alice.h).status_code
        == 404
    )
    declined = client.post(f"{API}/users/{alice.id}/friend-request/decline", headers=bob.h)
    assert declined.status_code == 200
    assert declined.json()["data"] == {"status": "none", "friend_count": 0}
    assert notification_items(client, alice) == []
    assert profile(client, bob, alice)["friendship_status"] == "none"
    with runtime.manager.session_scope() as session:
        assert session.scalar(select(schema.FriendRequest.status)) == "declined"


def test_remove_friend_is_idempotent(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    befriend(client, alice, bob)
    for _ in range(2):
        assert client.delete(f"{API}/users/{alice.id}/friend", headers=bob.h).status_code == 204
    seen = profile(client, alice, bob)
    assert seen["friend_count"] == 0 and seen["friendship_status"] == "none"
    assert count_rows(runtime, schema.Friendship) == 0


def test_analytics_events_are_captured_without_extra_properties(client, runtime):
    events: list[tuple[str, dict]] = []

    class Capture:
        def capture(self, event, **kwargs):
            events.append((event, kwargs))

    previous = getattr(app.state, "posthog_client", None)
    app.state.posthog_client = Capture()
    try:
        alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
        send(client, alice, bob)
        send(client, alice, bob)  # unchanged: no event
        client.post(f"{API}/users/{alice.id}/friend-request/accept", headers=bob.h)
        client.delete(f"{API}/users/{alice.id}/friend", headers=bob.h)
        client.delete(f"{API}/users/{alice.id}/friend", headers=bob.h)  # nothing removed
    finally:
        app.state.posthog_client = previous
    assert events == [
        ("friend_request_sent", {}),
        ("friend_request_accepted", {}),
        ("friend_removed", {}),
    ]


# ------------------------------------------------------------------------------- lists


def test_friend_list_is_private_newest_first_and_paginated(client, runtime):
    alice = make_user(runtime, "Alice")
    friends = [make_user(runtime, f"Friend{i}") for i in range(3)]
    for friend in friends:
        befriend(client, friend, alice)
    with runtime.manager.session_scope() as session:
        for index, friend in enumerate(friends):
            low, high = ordered_pair(alice.id, friend.id)
            session.get(schema.Friendship, (low, high)).created_at = datetime.now(UTC) - timedelta(
                days=3 - index
            )
    expected = [str(friend.id) for friend in reversed(friends)]
    assert list_ids(client, alice, "/users/me/friends") == expected
    first = client.get(f"{API}/users/me/friends", headers=alice.h).json()["data"]["items"][0]
    assert first["name"] == "Friend2" and "friends_since" in first
    assert client.get(f"{API}/users/me/friends").status_code == 401
    bad = client.get(f"{API}/users/me/friends", params={"cursor": "nope"}, headers=alice.h)
    assert bad.status_code == 422
    # No route lists someone else's friends.
    assert client.get(f"{API}/users/{alice.id}/friends", headers=friends[0].h).status_code in (
        404,
        405,
    )


def test_request_lists_by_direction(client, runtime):
    alice = make_user(runtime, "Alice")
    incoming = [make_user(runtime, f"In{i}") for i in range(3)]
    outgoing = make_user(runtime, "Out")
    for sender in incoming:
        assert send(client, sender, alice).status_code == 200
    assert send(client, alice, outgoing).status_code == 200
    assert list_ids(client, alice, "/users/me/friend-requests") == [
        str(user.id) for user in reversed(incoming)
    ]
    assert list_ids(client, alice, "/users/me/friend-requests", direction="outgoing") == [
        str(outgoing.id)
    ]
    assert (
        client.get(
            f"{API}/users/me/friend-requests", params={"direction": "sideways"}, headers=alice.h
        ).status_code
        == 422
    )


def test_suspended_and_blocked_people_are_left_out_of_lists_and_counts(client, runtime):
    alice, bob, carol, dave = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol", "Dave"))
    befriend(client, bob, alice)
    befriend(client, carol, alice)
    assert send(client, dave, alice).status_code == 200
    suspend(runtime, bob)
    suspend(runtime, dave)
    assert list_ids(client, alice, "/users/me/friends") == [str(carol.id)]
    assert list_ids(client, alice, "/users/me/friend-requests") == []
    assert profile(client, alice, None)["friend_count"] == 1
    # A suspended sender's request cannot be accepted while suspended.
    assert (
        client.post(f"{API}/users/{dave.id}/friend-request/accept", headers=alice.h).status_code
        == 404
    )
    # Lifting the suspension restores the friendship and the request (nothing was deleted).
    unsuspend(runtime, bob)
    unsuspend(runtime, dave)
    assert set(list_ids(client, alice, "/users/me/friends")) == {str(bob.id), str(carol.id)}
    assert list_ids(client, alice, "/users/me/friend-requests") == [str(dave.id)]
    # The SQL list filter also hides a blocked pair should a row ever survive a block.
    with runtime.manager.session_scope() as session:
        session.add(schema.UserBlock(blocker_id=carol.id, blocked_id=alice.id))
    assert list_ids(client, alice, "/users/me/friends") == [str(bob.id)]


# ------------------------------------------------------------------------------ limits


def _fresh_ids(runtime, count: int) -> list[UUID]:
    return [make_user(runtime, f"Filler{i}").id for i in range(count)]


def test_hourly_limit_counts_cancelled_requests_and_sets_retry_after(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    add_requests(runtime, alice, _fresh_ids(runtime, 20), ago=timedelta(minutes=30))
    limited = send(client, alice, bob)
    assert limited.status_code == 429
    assert limited.json()["error"]["code"] == "FRIEND_REQUEST_RATE_LIMITED"
    assert 1700 <= int(limited.headers["Retry-After"]) <= 1802
    assert kinds(client, bob) == []
    # Answering their request is not limited.
    assert send(client, bob, alice).status_code == 200
    accepted = client.post(f"{API}/users/{bob.id}/friend-request/accept", headers=alice.h)
    assert accepted.status_code == 200


def test_daily_limit(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    add_requests(runtime, alice, _fresh_ids(runtime, 50), ago=timedelta(hours=5))
    limited = send(client, alice, bob)
    assert limited.status_code == 429
    assert 19 * 3600 - 5 <= int(limited.headers["Retry-After"]) <= 19 * 3600 + 2


def test_per_recipient_limit_and_window(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    add_requests(runtime, alice, [bob.id, bob.id], ago=timedelta(days=2))
    add_requests(runtime, alice, [bob.id], ago=timedelta(days=8))  # outside the window
    assert send(client, alice, bob).json()["data"]["status"] == "request_sent"
    cancelled = client.delete(f"{API}/users/{bob.id}/friend-request", headers=alice.h)
    assert cancelled.status_code == 204
    limited = send(client, alice, bob)
    assert limited.status_code == 429
    assert limited.json()["error"]["code"] == "FRIEND_REQUEST_RATE_LIMITED"
    # Other people are still reachable.
    assert send(client, alice, make_user(runtime, "Carol")).status_code == 200


def test_parallel_requests_cannot_pass_the_hourly_limit(runtime):
    alice = make_user(runtime, "Alice")
    add_requests(runtime, alice, _fresh_ids(runtime, 18), ago=timedelta(minutes=10))
    targets = [make_user(runtime, f"Target{i}") for i in range(10)]
    with TestClient(app, raise_server_exceptions=False) as local_client:
        with ThreadPoolExecutor(max_workers=10) as pool:
            statuses = list(pool.map(lambda target: send(local_client, alice, target), targets))
    codes = sorted(response.status_code for response in statuses)
    assert codes == [200, 200] + [429] * 8, codes
    with runtime.manager.session_scope() as session:
        assert (
            session.scalar(select(func.count()).where(schema.FriendRequest.status == "pending"))
            == 2
        )


def test_crossing_parallel_requests_end_as_one_friendship(runtime):
    for _ in range(3):
        alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
        with TestClient(app, raise_server_exceptions=False) as local_client:
            with ThreadPoolExecutor(max_workers=2) as pool:
                results = list(
                    pool.map(lambda pair: send(local_client, *pair), [(alice, bob), (bob, alice)])
                )
        assert all(result.status_code == 200 for result in results)
        assert {result.json()["data"]["status"] for result in results} <= {
            "request_sent",
            "friends",
        }
        with runtime.manager.session_scope() as session:
            low, high = ordered_pair(alice.id, bob.id)
            assert session.get(schema.Friendship, (low, high)) is not None
            pending = session.scalar(
                select(func.count()).where(
                    schema.FriendRequest.status == "pending",
                    schema.FriendRequest.sender_id.in_([alice.id, bob.id]),
                )
            )
            assert pending == 0


def test_concurrent_duplicate_sends_create_one_request(runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    with TestClient(app, raise_server_exceptions=False) as local_client:
        with ThreadPoolExecutor(max_workers=8) as pool:
            results = list(pool.map(lambda _: send(local_client, alice, bob), range(8)))
    assert {result.status_code for result in results} == {200}
    assert count_rows(runtime, schema.FriendRequest) == 1


# --------------------------------------------------------------- blocking and deletion


def test_block_removes_friendship_and_requests_both_ways(client, runtime):
    alice, bob, carol = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol"))
    befriend(client, alice, bob)
    assert send(client, carol, alice).status_code == 200
    assert send(client, alice, make_user(runtime, "Dave")).status_code == 200

    assert client.post(f"{API}/users/{bob.id}/block", headers=alice.h).status_code == 204
    assert client.post(f"{API}/users/{alice.id}/block", headers=carol.h).status_code == 204
    assert count_rows(runtime, schema.Friendship) == 0
    with runtime.manager.session_scope() as session:
        statuses = {
            (sender, recipient): status
            for sender, recipient, status in session.execute(
                select(
                    schema.FriendRequest.sender_id,
                    schema.FriendRequest.recipient_id,
                    schema.FriendRequest.status,
                )
            ).all()
        }
    assert statuses[(carol.id, alice.id)] == "cancelled"
    assert statuses[(alice.id, bob.id)] == "accepted"  # history stays
    assert [status for (sender, _), status in statuses.items() if sender == alice.id].count(
        "pending"
    ) == 1  # to Dave: not part of the block
    assert profile(client, bob, None)["friend_count"] == 0
    # Unblocking does not bring anything back.
    assert client.delete(f"{API}/users/{bob.id}/block", headers=alice.h).status_code == 204
    assert profile(client, bob, alice)["friendship_status"] == "none"


def test_block_by_the_recipient_cancels_requests_in_both_directions(client, runtime):
    """The person who received a request blocks its sender, and a sender blocks the person
    they asked: either way no pending request is left and nobody is left as a friend."""
    alice, bob, carol = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol"))
    assert send(client, alice, bob).status_code == 200  # Bob received it
    assert send(client, carol, alice).status_code == 200  # Alice received it
    assert send(client, alice, carol).status_code == 200  # crossing: becomes a friendship
    assert profile(client, alice, carol)["friendship_status"] == "friends"
    assert send(client, bob, carol).status_code == 200

    assert client.post(f"{API}/users/{alice.id}/block", headers=bob.h).status_code == 204
    assert client.post(f"{API}/users/{carol.id}/block", headers=alice.h).status_code == 204
    assert list_ids(client, bob, "/users/me/friend-requests") == []
    assert list_ids(client, alice, "/users/me/friend-requests", direction="outgoing") == []
    assert list_ids(client, alice, "/users/me/friends") == []
    assert profile(client, alice, None)["friend_count"] == 0
    with runtime.manager.session_scope() as session:
        pending = session.execute(
            select(schema.FriendRequest.sender_id, schema.FriendRequest.recipient_id).where(
                schema.FriendRequest.status == "pending"
            )
        ).all()
    assert pending == [(bob.id, carol.id)]  # not part of either block


def test_account_deletion_removes_friendships_requests_and_friend_notices(client, runtime):
    alice, bob, carol, dave = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol", "Dave"))
    befriend(client, alice, bob)
    assert send(client, alice, carol).status_code == 200
    assert send(client, dave, alice).status_code == 200
    befriend(client, bob, dave)
    assert client.delete(f"{API}/users/me", headers=alice.h).status_code == 204

    with runtime.manager.session_scope() as session:
        involved = [alice.id]
        assert (
            session.scalar(
                select(func.count()).where(
                    (schema.Friendship.user_low_id.in_(involved))
                    | (schema.Friendship.user_high_id.in_(involved))
                )
            )
            == 0
        )
        assert (
            session.scalar(
                select(func.count()).where(
                    (schema.FriendRequest.sender_id == alice.id)
                    | (schema.FriendRequest.recipient_id == alice.id)
                )
            )
            == 0
        )
    # Others' notices about the deleted account are gone; their other friends stay.
    assert kinds(client, carol) == []
    assert kinds(client, bob) == ["friend_accepted"]  # from Dave, unrelated to Alice
    assert profile(client, bob, None)["friend_count"] == 1


def _like_every_target(client: TestClient, runtime, liker: Person, owner: Person) -> dict:
    """``liker`` likes one of ``owner``'s cat posts, lost-pet and adoption posts, Forum topics
    and comments. Returns {target: id}, where "post" is the cat post."""
    targets = {
        "post": make_post(runtime, owner),
        "lost_pet": make_lost_pet(runtime, owner),
        "adoption_post": make_adoption(runtime, owner),
        "forum_topic": make_topic(runtime, owner),
    }
    targets["comment"] = make_comment(runtime, owner, "forum_topic", targets["forum_topic"])
    response = client.post(f"{API}/posts/{targets['post']}/likes", headers=liker.h)
    assert response.status_code == 200, response.text
    for target in LIKE_MODEL:
        response = like(client, target, targets[target], liker)
        assert response.status_code == 200, response.text
    return targets


def _like_rows_of(runtime, user_id: UUID) -> int:
    with runtime.manager.session_scope() as session:
        return sum(
            session.scalar(select(func.count()).select_from(model).where(model.user_id == user_id))
            for model in (schema.Like, *(m for m, _, _ in LIKE_MODEL.values()))
        )


def _friend_rows_of(runtime, user_id: UUID) -> tuple[int, int]:
    """(friendships, friend requests) that involve the user."""
    with runtime.manager.session_scope() as session:
        friendships = session.scalar(
            select(func.count())
            .select_from(schema.Friendship)
            .where(
                (schema.Friendship.user_low_id == user_id)
                | (schema.Friendship.user_high_id == user_id)
            )
        )
        requests = session.scalar(
            select(func.count())
            .select_from(schema.FriendRequest)
            .where(
                (schema.FriendRequest.sender_id == user_id)
                | (schema.FriendRequest.recipient_id == user_id)
            )
        )
        return int(friendships), int(requests)


def _stored_post_likes(runtime, post_id: UUID) -> tuple[int, int]:
    with runtime.manager.session_scope() as session:
        count = session.scalar(select(schema.Post.like_count).where(schema.Post.id == post_id))
        rows = session.scalar(
            select(func.count()).select_from(schema.Like).where(schema.Like.post_id == post_id)
        )
        return int(count), int(rows)


def test_account_deletion_removes_likes_and_friendships_together(client, runtime):
    """Likes (ADR-0032) and friends (ADR-0033) both clean up in delete_me: the account's likes
    on every target, its friendships and its friend requests in both directions go, and the
    other people's counts drop."""
    alice, bob, carol, dave = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol", "Dave"))
    befriend(client, alice, bob)
    assert send(client, alice, carol).status_code == 200
    assert send(client, dave, alice).status_code == 200
    targets = _like_every_target(client, runtime, alice, bob)
    assert _like_rows_of(runtime, alice.id) == 5

    assert client.delete(f"{API}/users/me", headers=alice.h).status_code == 204

    assert _like_rows_of(runtime, alice.id) == 0
    assert _friend_rows_of(runtime, alice.id) == (0, 0)
    assert _stored_post_likes(runtime, targets["post"]) == (0, 0)
    for target in LIKE_MODEL:
        assert stored(runtime, target, targets[target]) == (0, 0), target
    assert profile(client, bob, None)["friend_count"] == 0
    assert list_ids(client, carol, "/users/me/friend-requests") == []


def test_concurrent_deletion_of_friends_who_liked_each_other(client, runtime):
    """Two friends who liked each other's publications and comments delete their accounts at
    the same time: both deletions succeed (no deadlock) and every stored like count is exact."""
    witness = make_user(runtime, "Witness")
    for round_index in range(3):
        first = make_user(runtime, f"A{round_index}")
        second = make_user(runtime, f"B{round_index}")
        befriend(client, first, second)
        assert send(client, first, witness).status_code == 200
        assert send(client, witness, second).status_code == 200
        targets = [
            _like_every_target(client, runtime, second, first),
            _like_every_target(client, runtime, first, second),
        ]
        for owned in targets:  # a like that must survive on the other side's targets
            for target in LIKE_MODEL:
                assert like(client, target, owned[target], witness).status_code == 200

        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(
                pool.map(
                    lambda person: client.delete(f"{API}/users/me", headers=person.h).status_code,
                    (first, second),
                )
            )
        assert results == [204, 204]
        for person in (first, second):
            assert _like_rows_of(runtime, person.id) == 0
            assert _friend_rows_of(runtime, person.id) == (0, 0)
        for owned in targets:
            assert _stored_post_likes(runtime, owned["post"]) == (0, 0)
            for target in LIKE_MODEL:
                assert stored(runtime, target, owned[target]) == (1, 1), target
        assert list_ids(client, witness, "/users/me/friend-requests") == []
    assert _like_rows_of(runtime, witness.id) == 3 * 2 * len(LIKE_MODEL)


# ---------------------------------------------------------------------------- the feed


def test_friends_feed_shows_only_friends_newest_first_with_pagination(client, runtime):
    alice, bob, carol, stranger = (
        make_user(runtime, n) for n in ("Alice", "Bob", "Carol", "Stranger")
    )
    befriend(client, alice, bob)
    befriend(client, carol, alice)
    base = datetime.now(UTC) - timedelta(hours=1)
    expected = []
    for index in range(4):
        author = bob if index % 2 else carol
        expected.append(str(make_post(runtime, author, created_at=base + timedelta(minutes=index))))
    lost = make_lost_pet(runtime, bob)
    adoption = make_adoption(runtime, carol)
    make_post(runtime, stranger)
    make_post(runtime, alice)  # own posts are not in the friends feed
    private = make_post(runtime, bob)
    with runtime.manager.session_scope() as session:
        session.get(schema.Post, private).is_public = False

    ids = feed_ids(client, alice, filter="friends")
    assert set(ids) == set(expected) | {str(lost), str(adoption)}
    assert ids.index(expected[3]) < ids.index(expected[0])  # newest first
    assert len(ids) == len(set(ids))

    assert client.get(f"{API}/feed", params={"filter": "friends"}).status_code == 401
    # A recent-feed cursor cannot be reused for the friends feed.
    page = client.get(f"{API}/feed", params={"limit": 1}, headers=alice.h).json()["data"]
    reused = client.get(
        f"{API}/feed",
        params={"filter": "friends", "cursor": page["next_cursor"]},
        headers=alice.h,
    )
    assert reused.status_code == 422


def test_friends_feed_respects_blocks_and_suspension(client, runtime):
    alice, bob, carol = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol"))
    befriend(client, alice, bob)
    befriend(client, alice, carol)
    bob_post, carol_post = make_post(runtime, bob), make_post(runtime, carol)
    assert set(feed_ids(client, alice, filter="friends")) == {str(bob_post), str(carol_post)}
    suspend(runtime, carol)
    assert feed_ids(client, alice, filter="friends") == [str(bob_post)]
    # A block row next to a surviving friendship is still filtered in SQL.
    with runtime.manager.session_scope() as session:
        session.add(schema.UserBlock(blocker_id=bob.id, blocked_id=alice.id))
    assert feed_ids(client, alice, filter="friends") == []


# ---------------------------------------------------------------- friend post notices


def _create_post_via_api(client: TestClient, author: Person, *, is_public: bool = True) -> str:
    response = client.post(
        f"{API}/posts",
        headers=author.h,
        **_with_photo(
            {
                "new_cat": {
                    "name": "Barsik",
                    "status": "healthy",
                    "canonical_location": {"latitude": 41.31, "longitude": 69.26},
                },
                "description": "A cat",
                "location": {"latitude": 41.31, "longitude": 69.26},
                "is_public": is_public,
            }
        ),
    )
    assert response.status_code == 201, response.text
    return response.json()["data"]["id"]


def _set_phone(runtime, user: Person) -> None:
    with runtime.manager.session_scope() as session:
        session.get(schema.User, user.id).phone_number = "+998 90 123 45 67"


def test_friend_posts_notify_friends_for_every_publication_type(client, runtime):
    alice, bob, carol, stranger = (
        make_user(runtime, n) for n in ("Alice", "Bob", "Carol", "Stranger")
    )
    befriend(client, alice, bob)
    befriend(client, alice, carol)
    _set_phone(runtime, alice)
    # Carol switched friend posts off: neither the notice nor its push is created for her.
    response = client.patch(
        f"{API}/notifications/preferences", headers=carol.h, json={"friend_posts_enabled": False}
    )
    assert response.status_code == 200 and response.json()["data"]["friend_posts_enabled"] is False

    post_id = _create_post_via_api(client, alice)
    files = [("photos", ("pet.jpg", _jpeg_bytes(), "image/jpeg"))]
    lost = client.post(
        f"{API}/lost-pets",
        headers=alice.h,
        data={
            "pet_name": "Rex",
            "last_seen_location": '{"latitude": 41.3, "longitude": 69.2}',
        },
        files=files,
    )
    assert lost.status_code == 201, lost.text
    adoption = client.post(
        f"{API}/adoption-posts", headers=alice.h, data={"pet_name": "Murka"}, files=files
    )
    assert adoption.status_code == 201, adoption.text

    notices = [n for n in notification_items(client, bob) if n["kind"] == "friend_post"]
    assert {(n["target_kind"], n["target_id"]) for n in notices} == {
        ("post", post_id),
        ("lost_pet", lost.json()["data"]["id"]),
        ("adoption_post", adoption.json()["data"]["id"]),
    }
    assert all(n["actor_name"] == "Alice" for n in notices)
    assert [n for n in notification_items(client, carol) if n["kind"] == "friend_post"] == []
    assert notification_items(client, stranger) == []


def test_friend_with_a_nearby_alert_is_told_once_about_a_lost_pet(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    befriend(client, alice, bob)
    _set_phone(runtime, alice)
    with runtime.manager.session_scope() as session:
        repo = NotificationRepository(session)
        pref = repo.preferences(bob.id)
        repo.set_alert_location(pref, 41.3, 69.2)
        pref.nearby_enabled = True
    files = [("photos", ("pet.jpg", _jpeg_bytes(), "image/jpeg"))]
    lost = client.post(
        f"{API}/lost-pets",
        headers=alice.h,
        data={"pet_name": "Rex", "last_seen_location": '{"latitude": 41.3, "longitude": 69.2}'},
        files=files,
    )
    assert lost.status_code == 201, lost.text
    lost_pet_kinds = [k for k in kinds(client, bob) if k in ("nearby_lost_pet", "friend_post")]
    assert lost_pet_kinds == ["nearby_lost_pet"]


def test_private_post_notifies_only_when_made_public(client, runtime):
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    befriend(client, alice, bob)
    post_id = _create_post_via_api(client, alice, is_public=False)
    assert "friend_post" not in kinds(client, bob)
    for _ in range(2):  # public, private, public again: one notice
        for value in (True, False):
            patched = client.patch(
                f"{API}/posts/{post_id}", headers=alice.h, json={"is_public": value}
            )
            assert patched.status_code == 200, patched.text
    assert kinds(client, bob).count("friend_post") == 1


def test_friend_post_skips_blocked_and_suspended_friends(client, runtime):
    alice, bob, carol = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol"))
    befriend(client, alice, bob)
    befriend(client, alice, carol)
    suspend(runtime, carol)
    with runtime.manager.session_scope() as session:
        session.add(schema.UserBlock(blocker_id=bob.id, blocked_id=alice.id))
    with runtime.manager.session_scope() as session:
        created = NotificationRepository(session).create_friend_post_events(
            author_id=alice.id, target_kind="post", target_id=uuid4()
        )
    assert created == 0


def test_preferences_expose_the_friend_posts_switch(client, runtime):
    alice = make_user(runtime, "Alice")
    data = client.get(f"{API}/notifications/preferences", headers=alice.h).json()["data"]
    assert data["friend_posts_enabled"] is True
    bad = client.patch(
        f"{API}/notifications/preferences", headers=alice.h, json={"friend_posts_enabled": None}
    )
    assert bad.status_code == 422


# -------------------------------------------------------------------------- push worker


def _device(runtime, user: Person, key: str) -> None:
    with runtime.manager.session_scope() as session:
        NotificationRepository(session).upsert_device(
            user.id, f"{user.name.lower()}-device-token-long-enough", key
        )


def _deliver(runtime, key: str) -> _Sender:
    sender = _Sender()
    worker = NotificationWorker(runtime.manager, Settings(PUSH_TOKEN_ENCRYPTION_KEY=key), sender)
    worker.deliver(datetime.now(UTC))
    return sender


def _job_statuses(runtime) -> dict[str, str]:
    with runtime.manager.session_scope() as session:
        return dict(
            session.execute(
                select(schema.NotificationPushJob.kind, schema.NotificationPushJob.status)
            ).all()
        )


def test_push_for_requests_and_acceptances_is_delivered_while_still_valid(client, runtime):
    key = Fernet.generate_key().decode()
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    _device(runtime, alice, key)
    _device(runtime, bob, key)
    assert send(client, alice, bob).status_code == 200
    assert _deliver(runtime, key).calls == 1
    assert client.post(f"{API}/users/{alice.id}/friend-request/accept", headers=bob.h)
    assert _deliver(runtime, key).calls == 1
    assert _job_statuses(runtime) == {"friend_request": "sent", "friend_accepted": "sent"}


def test_push_is_cancelled_when_the_request_or_friendship_is_gone(client, runtime):
    key = Fernet.generate_key().decode()
    alice, bob, carol = (make_user(runtime, n) for n in ("Alice", "Bob", "Carol"))
    for user in (alice, bob, carol):
        _device(runtime, user, key)
    # Declined before delivery: the request push is cancelled.
    assert send(client, alice, bob).status_code == 200
    client.post(f"{API}/users/{alice.id}/friend-request/decline", headers=bob.h)
    # Accepted, then removed before delivery: the acceptance push is cancelled.
    assert send(client, carol, alice).status_code == 200
    client.post(f"{API}/users/{carol.id}/friend-request/accept", headers=alice.h)
    client.delete(f"{API}/users/{alice.id}/friend", headers=carol.h)
    sender = _deliver(runtime, key)
    assert sender.calls == 0
    with runtime.manager.session_scope() as session:
        rows = session.execute(
            select(schema.NotificationPushJob.kind, schema.NotificationPushJob.status)
        ).all()
    # Bob's request push (declined), Alice's request push (already answered) and Carol's
    # acceptance push (friendship removed).
    assert sorted(rows) == [
        ("friend_accepted", "cancelled"),
        ("friend_request", "cancelled"),
        ("friend_request", "cancelled"),
    ]
    # Cancelling a request removes its notice and the queued push with it.
    assert send(client, bob, carol).status_code == 200
    client.delete(f"{API}/users/{carol.id}/friend-request", headers=bob.h)
    with runtime.manager.session_scope() as session:
        assert (
            session.scalar(
                select(func.count()).where(schema.NotificationPushJob.recipient_id == carol.id)
            )
            == 1  # only the earlier acceptance job
        )


@pytest.mark.parametrize(
    "change", ["none", "switch_off", "deleted", "private", "unfriended", "suspended", "blocked"]
)
def test_friend_post_push_rechecks_at_delivery(client, runtime, change):
    key = Fernet.generate_key().decode()
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    befriend(client, alice, bob)
    _device(runtime, bob, key)
    post_id = _create_post_via_api(client, alice)
    with runtime.manager.session_scope() as session:
        post = session.get(schema.Post, UUID(post_id))
        if change == "switch_off":
            NotificationRepository(session).preferences(bob.id).friend_posts_enabled = False
        elif change == "deleted":
            post.deleted_at = datetime.now(UTC)
        elif change == "private":
            post.is_public = False
    if change == "unfriended":
        client.delete(f"{API}/users/{alice.id}/friend", headers=bob.h)
    elif change == "suspended":
        suspend(runtime, alice)
    elif change == "blocked":
        with runtime.manager.session_scope() as session:
            session.add(schema.UserBlock(blocker_id=alice.id, blocked_id=bob.id))
    sender = _deliver(runtime, key)
    assert sender.calls == (1 if change == "none" else 0)
    assert _job_statuses(runtime)["friend_post"] == ("sent" if change == "none" else "cancelled")


def test_friend_listing_push_is_cancelled_once_resolved(client, runtime):
    key = Fernet.generate_key().decode()
    alice, bob = make_user(runtime, "Alice"), make_user(runtime, "Bob")
    befriend(client, alice, bob)
    _device(runtime, bob, key)
    pet = make_lost_pet(runtime, alice)
    with runtime.manager.session_scope() as session:
        NotificationRepository(session).create_friend_post_events(
            author_id=alice.id, target_kind="lost_pet", target_id=pet
        )
        session.get(schema.LostPet, pet).is_resolved = True
    assert _deliver(runtime, key).calls == 0


def test_unknown_push_kind_is_never_sent(runtime):
    key = Fernet.generate_key().decode()
    alice = make_user(runtime, "Alice")
    _device(runtime, alice, key)
    with runtime.manager.session_scope() as session:
        device_id = session.scalar(select(schema.NotificationDevice.id))
        session.add(
            schema.NotificationPushJob(
                recipient_id=alice.id, device_id=device_id, event_key="x:1", kind="mystery"
            )
        )
    assert _deliver(runtime, key).calls == 0
    assert _job_statuses(runtime) == {"mystery": "cancelled"}


def test_push_copy_is_chosen_by_publication_type():
    assert push_copy_key("friend_post", "post") == "friend_post"
    assert push_copy_key("friend_post", "lost_pet") == "friend_lost_pet"
    assert push_copy_key("friend_post", "adoption_post") == "friend_adoption"
    assert push_copy_key("friend_request", "user") == "friend_request"
