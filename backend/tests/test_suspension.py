"""Suspension (SEC-06, AZ-03): a suspended user's content and contacts disappear for everyone,
come back when a moderator lifts the suspension, and the account can still be deleted."""

from __future__ import annotations

import sys
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

from cryptography.fernet import Fernet
from sqlalchemy import select

from app.core.config import Settings
from app.features.notifications.application.worker import NotificationWorker
from app.features.notifications.infrastructure.repository import NotificationRepository
from app.infrastructure.db.models import schema

sys.path.insert(0, str(Path(__file__).parent))
from test_blocking import (  # noqa: E402,F401  (pytest fixtures)
    API,
    Person,
    _Sender,
    client,
    make_adoption,
    make_comment,
    make_lost_pet,
    make_post,
    make_user,
    runtime,
)


def suspend(client, moderator: Person, reporter: Person, target: Person) -> None:
    created = client.post(
        f"{API}/reports",
        json={"target_type": "user", "target_id": str(target.id), "reason": "Spam"},
        headers=reporter.h,
    )
    assert created.status_code == 201, created.text
    handled = client.patch(
        f"{API}/moderation/reports/{created.json()['data']['id']}",
        json={"status": "resolved", "action": "suspend_user"},
        headers=moderator.h,
    )
    assert handled.status_code == 200, handled.text


def unsuspend(client, moderator: Person, target: Person):
    return client.post(f"{API}/moderation/users/{target.id}/unsuspend", headers=moderator.h)


def make_topic(runtime, author: Person) -> UUID:
    with runtime.manager.session_scope() as session:
        topic = schema.ForumTopic(
            user_id=author.id, category="health", title="Sneezing", body="Help please"
        )
        session.add(topic)
        session.flush()
        return topic.id


def ids(client, path: str, viewer: Person | None, **params) -> set[str]:
    response = client.get(
        f"{API}{path}", params={"limit": 50, **params}, headers=viewer.h if viewer else {}
    )
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    items = data["items"] if isinstance(data, dict) else data
    return {str(item.get("id") or item.get("user_id")) for item in items}


def listed_or_missing(client, path: str, viewer: Person | None, item_id) -> bool:
    """False when the item is not listed or the whole list is gone (404)."""
    response = client.get(f"{API}{path}", params={"limit": 50}, headers=viewer.h if viewer else {})
    if response.status_code == 404:
        return False
    assert response.status_code == 200, response.text
    return str(item_id) in {item["id"] for item in response.json()["data"]["items"]}


def leaderboard_users(client) -> set[str]:
    response = client.get(f"{API}/leaderboards/most_active", params={"limit": 100})
    assert response.status_code == 200, response.text
    return {entry["user"]["id"] for entry in response.json()["data"]}


def contents(client, path: str, viewer: Person | None) -> set[str]:
    response = client.get(f"{API}{path}", params={"limit": 50}, headers=viewer.h if viewer else {})
    assert response.status_code == 200, response.text
    return {item["content"] for item in response.json()["data"]["items"]}


def visibility(client, viewer: Person | None, *, post, lost, adoption, topic, host_post, author):
    """What a viewer can see of ``author``'s content, everywhere it shows."""
    h = viewer.h if viewer else {}
    return {
        "post": client.get(f"{API}/posts/{post}", headers=h).status_code,
        "feed": str(post) in ids(client, "/feed", viewer),
        "profile_posts": listed_or_missing(client, f"/users/{author.id}/posts", viewer, post),
        "lost_detail": client.get(f"{API}/lost-pets/{lost}", headers=h).status_code,
        "lost_list": str(lost) in ids(client, "/lost-pets", viewer),
        "adoption_detail": client.get(f"{API}/adoption-posts/{adoption}", headers=h).status_code,
        "adoption_list": str(adoption) in ids(client, "/adoption-posts", viewer),
        "topic_detail": client.get(f"{API}/forum/topics/{topic}", headers=h).status_code,
        "topic_list": str(topic) in ids(client, "/forum/topics", viewer),
        "comment": "from the suspended" in contents(client, f"/posts/{host_post}/comments", viewer),
        "leaderboard": str(author.id) in leaderboard_users(client),
    }


VISIBLE = {
    "post": 200,
    "feed": True,
    "profile_posts": True,
    "lost_detail": 200,
    "lost_list": True,
    "adoption_detail": 200,
    "adoption_list": True,
    "topic_detail": 200,
    "topic_list": True,
    "comment": True,
    "leaderboard": True,
}
HIDDEN = {
    key: (404 if isinstance(value, int) and not isinstance(value, bool) else False)
    for key, value in VISIBLE.items()
}


def test_suspension_hides_everything_and_lifting_it_restores_it(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    author, viewer, reporter = (make_user(runtime, n) for n in ("Author", "Viewer", "Reporter"))
    content = {
        "post": make_post(runtime, author),
        "lost": make_lost_pet(runtime, author),
        "adoption": make_adoption(runtime, author),
        "topic": make_topic(runtime, author),
        "host_post": make_post(runtime, viewer),
    }
    make_comment(runtime, author, post_id=content["host_post"], content="from the suspended")

    for who in (None, viewer, moderator):
        assert visibility(client, who, author=author, **content) == VISIBLE

    suspend(client, moderator, reporter, author)

    for who in (None, viewer, moderator):
        assert visibility(client, who, author=author, **content) == HIDDEN
    # Contacts cannot be revealed, nor the owner contacted.
    for path in (f"/lost-pets/{content['lost']}", f"/adoption-posts/{content['adoption']}"):
        assert client.post(f"{API}{path}/contact-reveal", headers=viewer.h).status_code == 404
    assert (
        client.post(f"{API}/lost-pets/{content['lost']}/contact", headers=viewer.h).status_code
        == 404
    )
    adoption_contact = client.post(
        f"{API}/adoption-posts/{content['adoption']}/contact", headers=viewer.h
    )
    assert adoption_contact.status_code == 404, adoption_contact.text
    with runtime.manager.session_scope() as session:
        row = session.get(schema.User, author.id)
        assert row.is_active is False and row.suspended_at is not None

    assert unsuspend(client, moderator, author).status_code == 204

    for who in (None, viewer):
        assert visibility(client, who, author=author, **content) == VISIBLE
    assert (
        client.post(
            f"{API}/lost-pets/{content['lost']}/contact-reveal", headers=viewer.h
        ).status_code
        == 200
    )
    with runtime.manager.session_scope() as session:
        row = session.get(schema.User, author.id)
        assert row.is_active is True and row.suspended_at is None


def test_only_moderators_unsuspend_and_only_suspended_accounts(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    target, other, reporter = (make_user(runtime, n) for n in ("Target", "Other", "Reporter"))
    suspend(client, moderator, reporter, target)

    assert unsuspend(client, other, target).status_code == 403
    assert client.post(f"{API}/moderation/users/{target.id}/unsuspend").status_code == 401
    assert unsuspend(client, moderator, other).status_code == 204  # active: nothing to do
    with runtime.manager.session_scope() as session:
        tombstone = schema.User(email="deleted+x@mushukistan.invalid", is_active=False)
        session.add(tombstone)
        session.flush()
        tombstone_id = tombstone.id
    response = client.post(f"{API}/moderation/users/{tombstone_id}/unsuspend", headers=moderator.h)
    assert response.status_code == 404  # a deleted account never comes back
    assert unsuspend(client, moderator, target).status_code == 204
    assert unsuspend(client, moderator, target).status_code == 204  # repeat is harmless


def test_the_report_shows_a_suspended_user_as_suspended(client, runtime):
    moderator = make_user(runtime, "Mod", moderator=True)
    target, reporter = make_user(runtime, "Target"), make_user(runtime, "Reporter")
    suspend(client, moderator, reporter, target)
    reports = client.get(
        f"{API}/moderation/reports", params={"status": "resolved"}, headers=moderator.h
    ).json()["data"]["items"]
    user_report = next(r for r in reports if r["target_id"] == str(target.id))
    assert user_report["target"]["status"] == "suspended"
    assert user_report["target"]["is_active"] is False

    unsuspend(client, moderator, target)
    reports = client.get(
        f"{API}/moderation/reports", params={"status": "resolved"}, headers=moderator.h
    ).json()["data"]["items"]
    user_report = next(r for r in reports if r["target_id"] == str(target.id))
    assert "status" not in user_report["target"]


def test_a_suspended_user_can_still_delete_the_account_by_email(client, runtime, monkeypatch):
    from app.features.users.application.service import UsersService

    moderator = make_user(runtime, "Mod", moderator=True)
    target, reporter = make_user(runtime, "Target"), make_user(runtime, "Reporter")
    suspend(client, moderator, reporter, target)
    with runtime.manager.session_scope() as session:
        email = session.get(schema.User, target.id).email

    sent: list[str] = []

    class _Sender:
        def send_confirmation_email(self, *, email: str, token: str) -> None:
            sent.append(token)

    original_init = UsersService.__init__

    def init(self, *args, **kwargs):
        kwargs["account_deletion_email_sender"] = _Sender()
        original_init(self, *args, **kwargs)

    monkeypatch.setattr(UsersService, "__init__", init)

    response = client.post(f"{API}/users/account-deletion-requests", json={"email": email})
    assert response.status_code in (200, 202, 204), response.text
    assert len(sent) == 1  # the link is sent to a suspended account
    response = client.post(f"{API}/users/account-deletion-confirmations", json={"token": sent[0]})
    assert response.status_code in (200, 204), response.text

    with runtime.manager.session_scope() as session:
        row = session.get(schema.User, target.id)
        assert row.email == f"deleted+{target.id}@mushukistan.invalid"
        assert row.is_active is False and row.suspended_at is None  # a tombstone now
    assert unsuspend(client, moderator, target).status_code == 404


def test_a_queued_push_from_a_user_suspended_since_is_not_sent(client, runtime):
    key = Fernet.generate_key().decode()
    moderator = make_user(runtime, "Mod", moderator=True)
    owner, commenter, reporter = (make_user(runtime, n) for n in ("Owner", "Commenter", "Rep"))
    post = make_post(runtime, owner)
    with runtime.manager.session_scope() as session:
        NotificationRepository(session).upsert_device(owner.id, "owner-device-token-long-1", key)
    assert (
        client.post(
            f"{API}/posts/{post}/comments", headers=commenter.h, json={"content": "hi"}
        ).status_code
        == 201
    )
    suspend(client, moderator, reporter, commenter)

    sender = _Sender()
    worker = NotificationWorker(runtime.manager, Settings(PUSH_TOKEN_ENCRYPTION_KEY=key), sender)
    assert worker.deliver(datetime.now(UTC)) == 0
    assert sender.calls == 0
    # The inbox hides it as well, until the suspension is lifted.
    inbox = client.get(f"{API}/notifications", headers=owner.h).json()["data"]["items"]
    assert inbox == []
    unsuspend(client, moderator, commenter)
    inbox = client.get(f"{API}/notifications", headers=owner.h).json()["data"]["items"]
    assert len(inbox) == 1


def test_a_deleted_comment_sends_no_push_and_leaves_the_inbox(client, runtime):
    key = Fernet.generate_key().decode()
    owner, commenter = make_user(runtime, "Owner"), make_user(runtime, "Commenter")
    post = make_post(runtime, owner)
    with runtime.manager.session_scope() as session:
        NotificationRepository(session).upsert_device(owner.id, "owner-device-token-long-2", key)
    created = client.post(
        f"{API}/posts/{post}/comments", headers=commenter.h, json={"content": "oops"}
    )
    assert created.status_code == 201
    assert len(client.get(f"{API}/notifications", headers=owner.h).json()["data"]["items"]) == 1
    assert (
        client.delete(
            f"{API}/comments/{created.json()['data']['id']}", headers=commenter.h
        ).status_code
        == 204
    )

    sender = _Sender()
    worker = NotificationWorker(runtime.manager, Settings(PUSH_TOKEN_ENCRYPTION_KEY=key), sender)
    assert worker.deliver(datetime.now(UTC)) == 0  # BE-04
    assert sender.calls == 0
    assert client.get(f"{API}/notifications", headers=owner.h).json()["data"]["items"] == []
    count = client.get(f"{API}/notifications/unread-count", headers=owner.h).json()["data"]
    assert count.get("count", count.get("unread_count")) == 0
    with runtime.manager.session_scope() as session:
        assert session.scalar(select(schema.NotificationPushJob.status)) == "cancelled"
