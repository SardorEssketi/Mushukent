# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Reports and moderation for forum topics and replies (ADR-0026)."""

from __future__ import annotations

from forum_support import (  # noqa: F401
    API,
    forum_client,
    forum_runtime,
    make_topic,
    make_user,
    reply,
    topic_ids,
)
from sqlalchemy import select

from app.infrastructure.db.models import schema


def _report(client, person, target_type, target_id, reason="Selling kittens"):
    return client.post(
        f"{API}/reports",
        headers=person.h,
        json={"target_type": target_type, "target_id": target_id, "reason": reason},
    )


def _handle(client, moderator, report_id, action):
    return client.patch(
        f"{API}/moderation/reports/{report_id}",
        headers=moderator.h,
        json={"status": "resolved", "action": action},
    )


def test_topic_report_is_idempotent_and_removes_the_topic(forum_client, forum_runtime) -> None:
    author, reporter = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Reporter")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    topic_id = make_topic(forum_client, author, title="Kittens for sale")

    first = _report(forum_client, reporter, "forum_topic", topic_id)
    assert first.status_code == 201, first.text
    again = _report(forum_client, reporter, "forum_topic", topic_id)
    assert again.json()["data"]["id"] == first.json()["data"]["id"]
    report_id = first.json()["data"]["id"]

    listed = forum_client.get(
        f"{API}/moderation/reports", headers=moderator.h, params={"status": "open"}
    ).json()["data"]["items"]
    preview = next(item for item in listed if item["id"] == report_id)["target"]
    assert preview["title"] == "Kittens for sale"

    handled = _handle(forum_client, moderator, report_id, "soft_delete_post")
    assert handled.status_code == 200, handled.text
    assert topic_ids(forum_client) == []
    assert forum_client.get(f"{API}/forum/topics/{topic_id}").status_code == 404
    with forum_runtime.manager.session_scope() as session:
        notice = session.scalars(
            select(schema.Notification).where(schema.Notification.recipient_id == author.id)
        ).one()
        assert (notice.kind, notice.target_kind) == ("publication_removed", "forum_topic")
    # A report on a removed topic is rejected as not found.
    assert _report(forum_client, author, "forum_topic", topic_id).status_code == 404


def test_reported_reply_removal_lowers_the_reply_count(forum_client, forum_runtime) -> None:
    author, troll = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Troll")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    topic_id = make_topic(forum_client, author)
    comment_id = reply(forum_client, troll, topic_id, "Spam link").json()["data"]["id"]

    report = _report(forum_client, author, "comment", comment_id)
    assert report.status_code == 201, report.text
    assert report.json()["data"]["target"]["subtitle"] == f"forum_topic:{topic_id}"
    assert (
        _handle(
            forum_client, moderator, report.json()["data"]["id"], "soft_delete_comment"
        ).status_code
        == 200
    )

    topic = forum_client.get(f"{API}/forum/topics/{topic_id}").json()["data"]
    assert topic["reply_count"] == 0
    with forum_runtime.manager.session_scope() as session:
        assert session.get(schema.ForumTopic, topic["id"]).reply_count == 0


def test_mismatched_action_is_rejected(forum_client, forum_runtime) -> None:
    author, reporter = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Reporter")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    topic_id = make_topic(forum_client, author)
    report_id = _report(forum_client, reporter, "forum_topic", topic_id).json()["data"]["id"]
    assert _handle(forum_client, moderator, report_id, "soft_delete_comment").status_code == 400
    assert topic_ids(forum_client) == [topic_id]
