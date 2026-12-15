# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""E2E-09 / UX-01: the profile's comment counter equals what "My comments" lists.

The report: the counter said 2 while the list was empty. The counter counted every comment the
user ever left that was not deleted, including those on deleted publications, deleted topics or
content of blocked accounts, which the list leaves out. Forum replies are listed (with the topic
title, so they can be found). Runs against the disposable integration database (conftest.py).
"""

from __future__ import annotations

import sys
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

from sqlalchemy import update

sys.path.insert(0, str(Path(__file__).parent))
from forum_support import (  # noqa: E402,F401  (pytest fixtures)
    forum_client,
    forum_runtime,
    make_topic,
    reply,
)
from test_blocking import API, block, make_comment, make_post, make_user  # noqa: E402

from app.infrastructure.db.models import schema  # noqa: E402


def listed(client, user_id: UUID, viewer) -> list[dict]:
    response = client.get(
        f"{API}/users/{user_id}/comments",
        headers=viewer.h if viewer else None,
        params={"limit": 50},
    )
    assert response.status_code == 200, response.text
    return response.json()["data"]["items"]


def own_count(client, person) -> int:
    response = client.get(f"{API}/users/me", headers=person.h)
    assert response.status_code == 200, response.text
    return response.json()["data"]["comment_count"]


def public_count(client, user_id: UUID, viewer) -> int:
    response = client.get(f"{API}/users/{user_id}", headers=viewer.h if viewer else None)
    assert response.status_code == 200, response.text
    return response.json()["data"]["comment_count"]


def soft_delete(runtime, model, row_id) -> None:
    with runtime.manager.session_scope() as session:
        session.execute(
            update(model).where(model.id == UUID(str(row_id))).values(deleted_at=datetime.now(UTC))
        )


def test_counter_matches_the_list_and_forum_replies_are_listed(forum_client, forum_runtime):
    runtime = forum_runtime
    author = make_user(runtime, "Author")
    commenter = make_user(runtime, "Commenter")
    stranger = make_user(runtime, "Stranger")
    kept_post = make_post(runtime, author)
    gone_post = make_post(runtime, author)
    make_comment(runtime, commenter, post_id=kept_post, content="on a live post")
    make_comment(runtime, commenter, post_id=gone_post, content="on a deleted post")
    live_topic = make_topic(forum_client, author, title="Live topic about cats")
    gone_topic = make_topic(forum_client, author, title="Removed topic")
    assert reply(forum_client, commenter, live_topic, "forum answer").status_code == 201
    assert (
        reply(forum_client, commenter, gone_topic, "answer in a removed topic").status_code == 201
    )

    soft_delete(runtime, schema.Post, gone_post)
    soft_delete(runtime, schema.ForumTopic, gone_topic)

    mine = listed(forum_client, commenter.id, commenter)
    assert sorted(item["content"] for item in mine) == ["forum answer", "on a live post"]
    forum_item = next(item for item in mine if item["content"] == "forum answer")
    assert forum_item["forum_topic_id"] == live_topic
    assert forum_item["forum_topic_title"] == "Live topic about cats"
    assert own_count(forum_client, commenter) == len(mine) == 2

    # Another signed-in user and a guest see the same public list and the same number.
    assert len(listed(forum_client, commenter.id, stranger)) == 2
    assert public_count(forum_client, commenter.id, stranger) == 2
    assert public_count(forum_client, commenter.id, None) == 2

    # A viewer who blocked the post's author sees neither the comment nor it in the number.
    block(forum_client, stranger, author)
    assert len(listed(forum_client, commenter.id, stranger)) == 0
    assert public_count(forum_client, commenter.id, stranger) == 0


def test_mine_lists_only_own_topics_in_every_category(forum_client, forum_runtime):
    runtime = forum_runtime
    author = make_user(runtime, "Author")
    other = make_user(runtime, "Other")
    health = make_topic(forum_client, author, category="health", title="My health topic")
    other_category = make_topic(
        forum_client, author, category="behavior", title="My behaviour topic"
    )
    make_topic(forum_client, other, title="Someone else's topic")

    def mine(person, **params) -> list[str]:
        response = forum_client.get(
            f"{API}/forum/topics", headers=person.h, params={"mine": "true", **params}
        )
        assert response.status_code == 200, response.text
        return [item["id"] for item in response.json()["data"]["items"]]

    assert set(mine(author)) == {health, other_category}
    assert mine(author, category="health") == [health]
    # Own topics stay listed for their author even when the author blocked someone.
    block(forum_client, author, other)
    assert set(mine(author)) == {health, other_category}
    # Pagination with the same cursor rules.
    first = forum_client.get(
        f"{API}/forum/topics", headers=author.h, params={"mine": "true", "limit": 1}
    ).json()["data"]
    assert len(first["items"]) == 1 and first["next_cursor"]
    second = forum_client.get(
        f"{API}/forum/topics",
        headers=author.h,
        params={"mine": "true", "limit": 1, "cursor": first["next_cursor"]},
    ).json()["data"]
    assert {first["items"][0]["id"], second["items"][0]["id"]} == {health, other_category}

    assert forum_client.get(f"{API}/forum/topics", params={"mine": "true"}).status_code == 401
