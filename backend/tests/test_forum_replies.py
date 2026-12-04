# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Forum replies are comments with ``forum_topic_id`` (ADR-0026)."""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
from uuid import UUID

from forum_support import (  # noqa: F401
    API,
    block,
    forum_client,
    forum_runtime,
    list_topics,
    make_topic,
    make_user,
    reply,
    set_last_activity,
    topic_ids,
)

from app.infrastructure.db.models import schema


def _replies(client, topic_id, person=None, **params):
    response = client.get(
        f"{API}/forum/topics/{topic_id}/comments",
        headers=person.h if person else None,
        params=params,
    )
    assert response.status_code == 200, response.text
    return response.json()["data"]


def _topic(client, topic_id, person=None):
    response = client.get(f"{API}/forum/topics/{topic_id}", headers=person.h if person else None)
    assert response.status_code == 200, response.text
    return response.json()["data"]


def _stored(runtime, topic_id):
    with runtime.manager.session_scope() as session:
        topic = session.get(schema.ForumTopic, UUID(topic_id))
        return topic.reply_count, topic.last_activity_at


def test_reply_counts_and_moves_topic_up(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    older = make_topic(forum_client, author, title="Older question")
    newer = make_topic(forum_client, author, title="Newer question")
    set_last_activity(forum_runtime, older, datetime.now(UTC) - timedelta(days=2))
    assert topic_ids(forum_client) == [newer, older]

    response = reply(forum_client, helper, older, "Take her to the vet once a year.")
    assert response.status_code == 201, response.text
    created = response.json()["data"]
    assert created["forum_topic_id"] == older
    assert created["post_id"] is None

    assert topic_ids(forum_client) == [older, newer]
    assert _topic(forum_client, older)["reply_count"] == 1
    assert list_topics(forum_client)["items"][0]["reply_count"] == 1
    count, _ = _stored(forum_runtime, older)
    assert count == 1


def test_threaded_replies_and_pagination(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    topic_id = make_topic(forum_client, author)
    other_topic = make_topic(forum_client, author, title="Other")
    first = reply(forum_client, helper, topic_id, "First").json()["data"]["id"]
    nested = reply(forum_client, author, topic_id, "Thanks!", parent=first)
    assert nested.status_code == 201
    assert nested.json()["data"]["parent_comment_id"] == first
    for index in range(3):
        assert reply(forum_client, helper, topic_id, f"More {index}").status_code == 201

    # A reply cannot hang under a comment of another topic.
    wrong = reply(forum_client, helper, other_topic, "Wrong", parent=first)
    assert wrong.status_code == 400
    assert wrong.json()["error"]["code"] == "INVALID_PARENT_COMMENT"

    seen, cursor = [], None
    while True:
        page = _replies(forum_client, topic_id, limit=2, **({"cursor": cursor} if cursor else {}))
        seen.extend(item["content"] for item in page["items"])
        cursor = page["next_cursor"]
        if cursor is None:
            break
    assert seen == ["First", "Thanks!", "More 0", "More 1", "More 2"]
    assert _topic(forum_client, topic_id)["reply_count"] == 5


def test_reply_needs_sign_in_and_a_visible_topic(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    topic_id = make_topic(forum_client, author)
    anonymous = forum_client.post(f"{API}/forum/topics/{topic_id}/comments", json={"content": "Hi"})
    assert anonymous.status_code == 401
    assert reply(forum_client, helper, topic_id, "  ").status_code == 422
    missing = reply(forum_client, helper, "00000000-0000-4000-8000-000000000000")
    assert missing.status_code == 404
    assert missing.json()["error"]["code"] == "FORUM_TOPIC_NOT_FOUND"

    assert (
        forum_client.delete(f"{API}/forum/topics/{topic_id}", headers=author.h).status_code == 204
    )
    assert reply(forum_client, helper, topic_id).status_code == 404
    assert forum_client.get(f"{API}/forum/topics/{topic_id}/comments").status_code == 404


def test_edit_and_delete_reply_keep_counts_right(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    topic_id = make_topic(forum_client, author)
    mine = reply(forum_client, helper, topic_id, "Typo").json()["data"]["id"]
    spam = reply(forum_client, helper, topic_id, "Spam").json()["data"]["id"]
    _, active_at = _stored(forum_runtime, topic_id)

    edited = forum_client.patch(
        f"{API}/comments/{mine}", headers=helper.h, json={"content": "Fixed"}
    )
    assert edited.status_code == 200
    assert edited.json()["data"]["content"] == "Fixed"

    assert forum_client.delete(f"{API}/comments/{spam}", headers=moderator.h).status_code == 204
    assert forum_client.delete(f"{API}/comments/{mine}", headers=helper.h).status_code == 204
    assert forum_client.delete(f"{API}/comments/{mine}", headers=helper.h).status_code == 204
    assert _topic(forum_client, topic_id)["reply_count"] == 0
    count, last_activity = _stored(forum_runtime, topic_id)
    # The stored counter goes back to zero; the activity time is not lowered (ADR-0026).
    assert count == 0
    assert last_activity == active_at
    assert _replies(forum_client, topic_id)["items"] == []


def test_blocking_hides_replies_and_rejects_interaction(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    troll, third = make_user(forum_runtime, "Troll"), make_user(forum_runtime, "Third")
    topic_id = make_topic(forum_client, author)
    helpful = reply(forum_client, helper, topic_id, "Helpful").json()["data"]["id"]
    reply(forum_client, troll, topic_id, "Rude")

    assert block(forum_client, author, troll).status_code in (200, 201, 204)
    # The viewer's count equals the list they get (docs/COMMENT_COUNTS.md).
    assert [c["content"] for c in _replies(forum_client, topic_id, author)["items"]] == ["Helpful"]
    assert _topic(forum_client, topic_id, author)["reply_count"] == 1
    assert list_topics(forum_client, author)["items"][0]["reply_count"] == 1
    # Third parties and guests still see both.
    assert _topic(forum_client, topic_id, third)["reply_count"] == 2
    assert _topic(forum_client, topic_id)["reply_count"] == 2

    # The blocked user cannot reply to the topic or to the author's comments: "not found".
    assert reply(forum_client, troll, topic_id, "Again").status_code == 404
    assert (
        forum_client.get(f"{API}/forum/topics/{topic_id}/comments", headers=troll.h).status_code
        == 404
    )
    author_comment = reply(forum_client, author, topic_id, "Thanks", parent=helpful)
    assert author_comment.status_code == 201
    under_author = reply(
        forum_client, troll, topic_id, "x", parent=author_comment.json()["data"]["id"]
    )
    assert under_author.status_code == 404


def test_user_comment_list_includes_forum_replies(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    topic_id = make_topic(forum_client, author)
    reply(forum_client, helper, topic_id, "Answer")
    response = forum_client.get(f"{API}/users/{helper.id}/comments", headers=helper.h)
    assert response.status_code == 200
    items = response.json()["data"]["items"]
    assert [(c["content"], c["forum_topic_id"]) for c in items] == [("Answer", topic_id)]

    forum_client.delete(f"{API}/forum/topics/{topic_id}", headers=author.h)
    response = forum_client.get(f"{API}/users/{helper.id}/comments", headers=helper.h)
    assert response.json()["data"]["items"] == []
