# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Forum topics (ADR-0026): CRUD, permissions, validation, ordering, pinning, limits, blocking."""

from __future__ import annotations

from datetime import UTC, datetime, timedelta

from forum_support import (  # noqa: F401
    API,
    block,
    create_topic,
    forum_client,
    forum_runtime,
    list_topics,
    make_topic,
    make_user,
    new_key,
    set_last_activity,
    topic_ids,
    use_settings,
)
from sqlalchemy import func, select

from app.infrastructure.db.models import schema


def test_meta_lists_categories_and_chat_url(forum_client, forum_runtime) -> None:
    data = forum_client.get(f"{API}/forum/meta").json()["data"]
    assert data == {
        "categories": ["health", "food_care", "behavior", "street_cats", "about_app"],
        "chat_url": "https://t.me/mushukistan_chat",
    }
    use_settings(forum_runtime, forum_chat_url="https://t.me/another_chat")
    assert forum_client.get(f"{API}/forum/meta").json()["data"]["chat_url"] == (
        "https://t.me/another_chat"
    )
    use_settings(forum_runtime, forum_chat_url="")
    assert forum_client.get(f"{API}/forum/meta").json()["data"]["chat_url"] is None


def test_create_and_read_topic(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    response = create_topic(
        forum_client, author, category="street_cats", title="  Feeding spot  ", body="x" * 300
    )
    assert response.status_code == 201, response.text
    created = response.json()["data"]
    assert created["category"] == "street_cats"
    assert created["title"] == "Feeding spot"
    assert created["body"] == "x" * 300
    assert len(created["preview"]) == 200
    assert created["author"]["name"] == "Author"
    assert created["reply_count"] == 0
    assert created["is_pinned"] is False
    assert created["photos"] == []
    assert created["last_activity_at"] == created["created_at"]

    # Guests can read the topic and the list.
    detail = forum_client.get(f"{API}/forum/topics/{created['id']}").json()["data"]
    assert detail["id"] == created["id"]
    assert topic_ids(forum_client) == [created["id"]]
    item = list_topics(forum_client)["items"][0]
    assert "body" not in item


def test_topic_with_photos_uses_forum_storage_prefix(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    response = create_topic(forum_client, author, photos=3)
    assert response.status_code == 201, response.text
    data = response.json()["data"]
    assert len(data["photos"]) == 3
    assert data["photo_count"] == 3
    assert data["thumb_url"] == data["photos"][0]["thumb_url"]
    keys = list(forum_runtime.fake_storage.objects)
    assert len(keys) == 6
    assert all(key.startswith(("forum/original/", "forum/thumbs/")) for key in keys)


def test_create_requires_sign_in_and_valid_fields(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    anonymous = forum_client.post(
        f"{API}/forum/topics", data={"category": "health", "title": "T", "body": "B"}
    )
    assert anonymous.status_code == 401

    for fields in (
        {"category": "selling"},
        {"title": "x" * 121},
        {"title": "   "},
        {"body": "x" * 5001},
        {"body": ""},
    ):
        response = create_topic(forum_client, author, **fields)
        assert response.status_code == 422, (fields, response.text)
        assert response.json()["error"]["code"] == "VALIDATION_ERROR"
    assert create_topic(forum_client, author, title="x" * 120, body="y" * 5000).status_code == 201

    too_many = create_topic(forum_client, author, photos=4)
    assert too_many.status_code == 400
    assert too_many.json()["error"]["code"] == "INVALID_PAYLOAD"
    with forum_runtime.manager.session_scope() as session:
        assert session.scalar(select(func.count()).select_from(schema.ForumTopic)) == 1


def test_replayed_create_returns_the_same_topic(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    key = new_key()
    first = create_topic(forum_client, author, photos=1, key=key)
    second = create_topic(forum_client, author, photos=1, key=key)
    assert first.status_code == second.status_code == 201
    assert first.json()["data"]["id"] == second.json()["data"]["id"]
    assert len(forum_runtime.fake_storage.objects) == 2
    status = forum_client.get(f"{API}/publication-operations/{key}", headers=author.h).json()
    assert status["data"]["target_kind"] == "forum_topic"
    assert status["data"]["state"] == "completed"
    # The same key with other content is a conflict, not a second topic.
    conflict = create_topic(forum_client, author, title="Other", photos=1, key=key)
    assert conflict.status_code == 409


def test_list_orders_pinned_first_then_last_activity(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    now = datetime.now(UTC)
    old = make_topic(forum_client, author, title="Old")
    recent = make_topic(forum_client, author, title="Recent")
    pinned_old = make_topic(forum_client, author, title="Pinned old")
    set_last_activity(forum_runtime, old, now - timedelta(days=3))
    set_last_activity(forum_runtime, recent, now - timedelta(hours=1))
    set_last_activity(forum_runtime, pinned_old, now - timedelta(days=30))

    assert topic_ids(forum_client) == [recent, old, pinned_old]
    response = forum_client.post(f"{API}/forum/topics/{pinned_old}/pin", headers=moderator.h)
    assert response.status_code == 200
    assert response.json()["data"]["is_pinned"] is True
    assert topic_ids(forum_client) == [pinned_old, recent, old]

    # Activity on an older topic moves it up among the unpinned ones.
    set_last_activity(forum_runtime, old, now)
    assert topic_ids(forum_client) == [pinned_old, old, recent]

    # Pinning twice is harmless; unpinning restores activity order.
    assert (
        forum_client.post(f"{API}/forum/topics/{pinned_old}/pin", headers=moderator.h).status_code
        == 200
    )
    assert (
        forum_client.delete(f"{API}/forum/topics/{pinned_old}/pin", headers=moderator.h).status_code
        == 200
    )
    assert topic_ids(forum_client) == [old, recent, pinned_old]


def test_pagination_and_category_filter(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    now = datetime.now(UTC)
    ids = []
    for index in range(5):
        topic_id = make_topic(
            forum_client, author, category="health" if index % 2 else "behavior", title=f"T{index}"
        )
        set_last_activity(forum_runtime, topic_id, now - timedelta(minutes=index))
        ids.append(topic_id)
    forum_client.post(f"{API}/forum/topics/{ids[4]}/pin", headers=moderator.h)
    expected = [ids[4], ids[0], ids[1], ids[2], ids[3]]

    seen, cursor = [], None
    while True:
        page = list_topics(forum_client, limit=2, **({"cursor": cursor} if cursor else {}))
        seen.extend(item["id"] for item in page["items"])
        cursor = page["next_cursor"]
        if cursor is None:
            break
    assert seen == expected

    assert topic_ids(forum_client, category="health") == [ids[1], ids[3]]
    assert topic_ids(forum_client, category="about_app") == []
    assert forum_client.get(f"{API}/forum/topics", params={"category": "x"}).status_code == 422
    assert forum_client.get(f"{API}/forum/topics", params={"cursor": "bad"}).status_code == 422


def test_author_edits_and_others_cannot(forum_client, forum_runtime) -> None:
    author, other = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Other")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    topic_id = make_topic(forum_client, author)

    response = forum_client.patch(
        f"{API}/forum/topics/{topic_id}",
        headers=author.h,
        json={"title": "New title", "category": "about_app", "body": "New text"},
    )
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert (data["title"], data["category"], data["body"]) == ("New title", "about_app", "New text")
    assert data["edited_at"] is not None

    for person in (other, moderator):
        denied = forum_client.patch(
            f"{API}/forum/topics/{topic_id}", headers=person.h, json={"title": "Hijack"}
        )
        assert denied.status_code == 403
    for payload in ({}, {"title": ""}, {"title": None}, {"category": "x"}, {"photos": []}):
        invalid = forum_client.patch(
            f"{API}/forum/topics/{topic_id}", headers=author.h, json=payload
        )
        assert invalid.status_code == 422, payload
    assert (
        forum_client.patch(f"{API}/forum/topics/{topic_id}", json={"title": "x"}).status_code == 401
    )


def test_delete_permissions(forum_client, forum_runtime) -> None:
    author, other = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Other")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    own = make_topic(forum_client, author)
    removed = make_topic(forum_client, author)

    assert forum_client.delete(f"{API}/forum/topics/{own}", headers=other.h).status_code == 403
    assert forum_client.delete(f"{API}/forum/topics/{own}", headers=author.h).status_code == 204
    assert forum_client.delete(f"{API}/forum/topics/{own}", headers=author.h).status_code == 204
    assert forum_client.get(f"{API}/forum/topics/{own}").status_code == 404
    assert (
        forum_client.patch(
            f"{API}/forum/topics/{own}", headers=author.h, json={"title": "x"}
        ).status_code
        == 404
    )

    assert (
        forum_client.delete(f"{API}/forum/topics/{removed}", headers=moderator.h).status_code == 204
    )
    assert topic_ids(forum_client) == []
    with forum_runtime.manager.session_scope() as session:
        notice = session.scalars(
            select(schema.Notification).where(schema.Notification.recipient_id == author.id)
        ).one()
        assert (notice.kind, notice.target_kind) == ("publication_removed", "forum_topic")


def test_only_moderators_pin(forum_client, forum_runtime) -> None:
    author = make_user(forum_runtime, "Author")
    topic_id = make_topic(forum_client, author)
    assert (
        forum_client.post(f"{API}/forum/topics/{topic_id}/pin", headers=author.h).status_code == 403
    )
    assert forum_client.post(f"{API}/forum/topics/{topic_id}/pin").status_code == 401
    assert list_topics(forum_client)["items"][0]["is_pinned"] is False


def test_hourly_creation_cap_and_moderator_seeding(forum_client, forum_runtime) -> None:
    use_settings(forum_runtime, forum_topic_create_limit_per_hour=2)
    author = make_user(forum_runtime, "Author")
    make_topic(forum_client, author)
    make_topic(forum_client, author)
    limited = create_topic(forum_client, author, photos=1)
    assert limited.status_code == 429
    assert limited.json()["error"]["code"] == "FORUM_TOPIC_RATE_LIMITED"
    assert int(limited.headers["Retry-After"]) > 0
    assert forum_runtime.fake_storage.objects == {}

    # A moderator seeds several starter topics in a row and pins them.
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    seeded = [make_topic(forum_client, moderator, title=f"Starter {i}") for i in range(4)]
    for topic_id in seeded[:2]:
        assert (
            forum_client.post(f"{API}/forum/topics/{topic_id}/pin", headers=moderator.h).status_code
            == 200
        )
    assert topic_ids(forum_client)[:2] == [seeded[1], seeded[0]]


def test_blocked_authors_are_hidden_both_ways(forum_client, forum_runtime) -> None:
    author, reader = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Reader")
    third = make_user(forum_runtime, "Third")
    topic_id = make_topic(forum_client, author)
    reader_topic = make_topic(forum_client, reader)

    assert block(forum_client, reader, author).status_code in (200, 201, 204)
    assert topic_ids(forum_client, reader) == [reader_topic]
    assert topic_ids(forum_client, author) == [topic_id]
    assert topic_id not in topic_ids(forum_client, reader)
    assert reader_topic not in topic_ids(forum_client, author)
    assert forum_client.get(f"{API}/forum/topics/{topic_id}", headers=reader.h).status_code == 404
    assert (
        forum_client.get(f"{API}/forum/topics/{reader_topic}", headers=author.h).status_code == 404
    )
    # Third parties and guests are not affected.
    assert set(topic_ids(forum_client, third)) == {topic_id, reader_topic}
    assert set(topic_ids(forum_client)) == {topic_id, reader_topic}
