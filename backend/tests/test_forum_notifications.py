# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Forum reply notifications reuse the comment/reply rules and settings (ADR-0026)."""

from __future__ import annotations

from datetime import UTC, datetime
from uuid import UUID

from cryptography.fernet import Fernet
from forum_support import (  # noqa: F401
    API,
    block,
    forum_client,
    forum_runtime,
    make_topic,
    make_user,
    reply,
)
from sqlalchemy import select

from app.core.config import Settings
from app.features.notifications.application.worker import NotificationWorker, forum_topic_body
from app.features.notifications.infrastructure.fcm import PushResult
from app.features.notifications.infrastructure.repository import NotificationRepository
from app.infrastructure.db.models import schema


class _CapturingSender:
    def __init__(self) -> None:
        self.sent: list[tuple[str, str, dict]] = []

    def send(self, token, title, body, data) -> PushResult:
        self.sent.append((title, body, data))
        return PushResult(success=True)


def _notifications(runtime, person):
    with runtime.manager.session_scope() as session:
        rows = session.scalars(
            select(schema.Notification)
            .where(schema.Notification.recipient_id == person.id)
            .order_by(schema.Notification.created_at)
        ).all()
        return [(row.kind, row.target_kind, str(row.target_id), row.comment_id) for row in rows]


def test_reply_rules_match_comments(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    third = make_user(forum_runtime, "Third")
    topic_id = make_topic(forum_client, author)

    # Top-level reply -> topic author.
    answer = reply(forum_client, helper, topic_id, "Answer").json()["data"]["id"]
    assert [n[:3] for n in _notifications(forum_runtime, author)] == [
        ("comment", "forum_topic", topic_id)
    ]
    # Reply to a reply -> the parent-comment author only.
    reply(forum_client, third, topic_id, "Me too", parent=answer)
    assert [n[:3] for n in _notifications(forum_runtime, helper)] == [
        ("reply", "forum_topic", topic_id)
    ]
    assert len(_notifications(forum_runtime, author)) == 1
    # No self-notifications: the author answering in their own topic, or under their own comment.
    reply(forum_client, author, topic_id, "Thanks all")
    own = reply(forum_client, helper, topic_id, "Note").json()["data"]["id"]
    reply(forum_client, helper, topic_id, "Addendum", parent=own)
    assert len(_notifications(forum_runtime, author)) == 2
    assert len(_notifications(forum_runtime, helper)) == 1

    inbox = forum_client.get(f"{API}/notifications", headers=helper.h).json()["data"]
    item = inbox["items"][0]
    assert (item["kind"], item["target_kind"], item["target_id"]) == (
        "reply",
        "forum_topic",
        topic_id,
    )
    assert item["comment_id"] is not None


def test_no_notification_between_blocked_users(forum_client, forum_runtime) -> None:
    author, troll = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Troll")
    topic_id = make_topic(forum_client, author)
    first = reply(forum_client, troll, topic_id, "Hi").json()["data"]["id"]
    assert len(_notifications(forum_runtime, author)) == 1
    block(forum_client, author, troll)
    assert forum_client.get(f"{API}/notifications", headers=author.h).json()["data"]["items"] == []
    # The troll's existing comment is hidden from the author; replying under it is not possible.
    assert reply(forum_client, author, topic_id, "x", parent=first).status_code == 404


def test_push_uses_forum_wording_and_reply_settings(forum_client, forum_runtime) -> None:
    key = Fernet.generate_key().decode()
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    with forum_runtime.manager.session_scope() as session:
        session.get(schema.User, author.id).preferred_language = "ru"
        session.get(schema.User, helper.id).preferred_language = "uz"
        repository = NotificationRepository(session)
        repository.upsert_device(author.id, "forum-author-device-token", key)
        repository.upsert_device(helper.id, "forum-helper-device-token", key)
    topic_id = make_topic(forum_client, author)
    answer = reply(forum_client, helper, topic_id, "Answer").json()["data"]["id"]
    reply(forum_client, author, topic_id, "Thanks", parent=answer)

    sender = _CapturingSender()
    worker = NotificationWorker(
        forum_runtime.manager, Settings(PUSH_TOKEN_ENCRYPTION_KEY=key), sender
    )
    assert worker.deliver(datetime.now(UTC)) == 2
    by_kind = {data["kind"]: (title, body, data) for title, body, data in sender.sent}
    with forum_runtime.manager.session_scope() as session:
        topic_title = session.get(schema.ForumTopic, UUID(topic_id)).title
    # PLAN_BATCH3B 0.1: the body names the topic, in the recipient's language.
    assert by_kind["comment"][:2] == ("Новый ответ в вашей теме", f"В теме «{topic_title}»")
    assert by_kind["reply"][:2] == ("Yangi javob", f"«{topic_title}» mavzusida")
    assert by_kind["comment"][2]["target_kind"] == "forum_topic"
    assert by_kind["comment"][2]["target_id"] == topic_id
    for _title, body, _data in sender.sent:
        assert "Answer" not in body and "Thanks" not in body

    # The existing comment switch also covers forum replies: off means inbox only, no push.
    with forum_runtime.manager.session_scope() as session:
        NotificationRepository(session).preferences(author.id).push_comments = False
    reply(forum_client, helper, topic_id, "Another answer")
    assert len(_notifications(forum_runtime, author)) == 2
    sender.sent.clear()
    assert worker.deliver(datetime.now(UTC)) == 0


def test_push_for_a_deleted_topic_is_cancelled(forum_client, forum_runtime) -> None:
    key = Fernet.generate_key().decode()
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    with forum_runtime.manager.session_scope() as session:
        NotificationRepository(session).upsert_device(author.id, "forum-deleted-device", key)
    topic_id = make_topic(forum_client, author)
    reply(forum_client, helper, topic_id, "Answer")
    forum_client.delete(f"{API}/forum/topics/{topic_id}", headers=author.h)

    sender = _CapturingSender()
    worker = NotificationWorker(
        forum_runtime.manager, Settings(PUSH_TOKEN_ENCRYPTION_KEY=key), sender
    )
    assert worker.deliver(datetime.now(UTC)) == 0
    assert sender.sent == []


def test_forum_push_body_names_a_long_topic_shortly_and_never_the_answer(
    forum_client, forum_runtime
) -> None:
    key = Fernet.generate_key().decode()
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    with forum_runtime.manager.session_scope() as session:
        NotificationRepository(session).upsert_device(author.id, "forum-long-title-device", key)
    topic_id = make_topic(forum_client, author)
    long_title = "Где купить корм для котёнка " + "очень " * 10  # 88 characters, within the limit
    with forum_runtime.manager.session_scope() as session:
        session.get(schema.ForumTopic, UUID(topic_id)).title = long_title
    reply(forum_client, helper, topic_id, "Secret answer text")

    sender = _CapturingSender()
    worker = NotificationWorker(
        forum_runtime.manager, Settings(PUSH_TOKEN_ENCRYPTION_KEY=key), sender
    )
    assert worker.deliver(datetime.now(UTC)) == 1
    title, body, data = sender.sent[0]
    assert title == "New answer in your topic"
    assert body.startswith("In «Где купить корм") and body.endswith("…»")
    assert len(body) <= len("In «»") + 60
    assert all("Secret answer" not in str(value) for value in (title, body, *data.values()))


def test_forum_topic_body_in_each_language() -> None:
    assert forum_topic_body("ru", "Кот  ищет\nдом") == "В теме «Кот ищет дом»"
    assert forum_topic_body("uz", "Mushuk") == "«Mushuk» mavzusida"
    assert forum_topic_body("en", "Cat") == "In «Cat»"
    assert forum_topic_body("de", "Cat") == "In «Cat»"
    assert forum_topic_body("en", "x" * 61) == "In «" + "x" * 59 + "…»"
