# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""UX-02: inbox rows name the topic or pet and quote the start of the reply.

Computed when the inbox is read (no migration). A deleted comment gives no snippet and a deleted
target no title, except a removal notice, which names its owner's own removed item.
"""

from __future__ import annotations

from datetime import UTC, datetime
from uuid import UUID

from forum_support import (  # noqa: F401
    API,
    forum_client,
    forum_runtime,
    make_topic,
    make_user,
    reply,
)
from sqlalchemy import update
from test_blocking import make_post

from app.infrastructure.db.models import schema


def inbox(client, person) -> list[dict]:
    response = client.get(f"{API}/notifications", headers=person.h)
    assert response.status_code == 200, response.text
    return response.json()["data"]["items"]


def test_forum_reply_row_has_topic_title_and_snippet(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    helper = make_user(forum_runtime, "Helper")
    topic = make_topic(forum_client, author, title="My cat sneezes")
    long_answer = "Try a humidifier and keep her warm. " * 10
    assert reply(forum_client, helper, topic, long_answer).status_code == 201

    [row] = inbox(forum_client, author)
    assert row["kind"] == "comment"
    assert row["target_title"] == "My cat sneezes"
    assert row["snippet"].startswith("Try a humidifier and keep her warm.")
    assert len(row["snippet"]) == 120 and row["snippet"].endswith("…")


def test_deleted_topic_drops_snippet_and_title(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    helper = make_user(forum_runtime, "Helper")
    topic = make_topic(forum_client, author, title="Gone soon")
    assert reply(forum_client, helper, topic, "Short answer").status_code == 201
    [row] = inbox(forum_client, author)
    assert (row["target_title"], row["snippet"]) == ("Gone soon", "Short answer")

    # The row stays (it opens "content unavailable"), without the title or the reply's words.
    with forum_runtime.manager.session_scope() as session:
        session.execute(
            update(schema.ForumTopic)
            .where(schema.ForumTopic.id == UUID(topic))
            .values(deleted_at=datetime.now(UTC))
        )
    [row] = inbox(forum_client, author)
    assert (row["target_title"], row["snippet"]) == (None, None)


def test_post_comment_row_names_the_cat(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    commenter = make_user(forum_runtime, "Commenter")
    post_id = make_post(forum_runtime, author)
    response = forum_client.post(
        f"{API}/posts/{post_id}/comments", json={"content": "Lovely cat!"}, headers=commenter.h
    )
    assert response.status_code in (200, 201), response.text
    [row] = inbox(forum_client, author)
    assert row["target_title"] == "Cat"  # make_cat names every test cat "Cat"
    assert row["snippet"] == "Lovely cat!"
