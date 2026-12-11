# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Forum "Unanswered" filter (UX-07, PLAN_BATCH3B 7)."""

from __future__ import annotations

from forum_support import (  # noqa: F401
    API,
    block,
    forum_client,
    forum_runtime,
    list_topics,
    make_topic,
    make_user,
    reply,
    topic_ids,
)


def _unanswered(client, person=None, **params) -> list[str]:
    return topic_ids(client, person, unanswered="true", **params)


def test_a_reply_from_someone_else_answers_a_topic(forum_client, forum_runtime) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    first = make_topic(forum_client, author, title="First")
    second = make_topic(forum_client, author, title="Second")
    # Newest first by creation.
    assert _unanswered(forum_client) == [second, first]

    # The author's own follow-up is not an answer.
    assert reply(forum_client, author, first, "Any ideas?").status_code == 201
    assert _unanswered(forum_client) == [second, first]

    answer = reply(forum_client, helper, first, "Take her to the vet.")
    assert answer.status_code == 201
    assert _unanswered(forum_client) == [second]

    # A deleted answer puts the topic back.
    answer_id = answer.json()["data"]["id"]
    assert forum_client.delete(f"{API}/comments/{answer_id}", headers=helper.h).status_code == 204
    assert _unanswered(forum_client) == [second, first]


def test_pinned_excluded_category_combines_and_blocks_apply(forum_client, forum_runtime) -> None:
    author, reader = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Reader")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    health = make_topic(forum_client, author, category="health")
    behavior = make_topic(forum_client, author, category="behavior")
    pinned = make_topic(forum_client, moderator, category="health")
    forum_client.post(f"{API}/forum/topics/{pinned}/pin", headers=moderator.h)

    assert _unanswered(forum_client) == [behavior, health]
    assert _unanswered(forum_client, category="health") == [health]
    # The default list still has everything.
    assert set(topic_ids(forum_client)) == {pinned, behavior, health}

    assert block(forum_client, reader, author).status_code in (200, 201, 204)
    assert _unanswered(forum_client, reader) == []


def test_unanswered_pagination_has_its_own_cursor(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    ids = [make_topic(forum_client, author, title=f"T{index}") for index in range(5)]

    seen, cursor = [], None
    while True:
        params = {"unanswered": "true", "limit": 2}
        if cursor:
            params["cursor"] = cursor
        page = list_topics(forum_client, **params)
        seen.extend(item["id"] for item in page["items"])
        cursor = page["next_cursor"]
        if cursor is None:
            break
    assert seen == list(reversed(ids))

    # Cursors of one order are rejected by the other.
    default_cursor = list_topics(forum_client, limit=2)["next_cursor"]
    unanswered_cursor = list_topics(forum_client, unanswered="true", limit=2)["next_cursor"]
    assert (
        forum_client.get(
            f"{API}/forum/topics", params={"unanswered": "true", "cursor": default_cursor}
        ).status_code
        == 422
    )
    assert (
        forum_client.get(f"{API}/forum/topics", params={"cursor": unanswered_cursor}).status_code
        == 422
    )
