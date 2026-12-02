# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Account deletion handles forum topics and replies like posts (ADR-0026)."""

from __future__ import annotations

from uuid import UUID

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


def test_deleting_an_account_hides_its_topics_queues_media_and_fixes_counts(
    forum_client, forum_runtime
) -> None:
    leaving, staying = make_user(forum_runtime, "Leaving"), make_user(forum_runtime, "Staying")
    moderator = make_user(forum_runtime, "Moderator", moderator=True)
    own_topic = make_topic(forum_client, leaving, title="My question", photos=2)
    forum_client.post(f"{API}/forum/topics/{own_topic}/pin", headers=moderator.h)
    other_topic = make_topic(forum_client, staying, title="Their question")
    reply(forum_client, staying, own_topic, "Reply on the leaving user's topic")
    reply(forum_client, leaving, other_topic, "Reply by the leaving user")
    reply(forum_client, staying, other_topic, "Reply that stays")
    media_keys = set(forum_runtime.fake_storage.objects)
    assert len(media_keys) == 4

    assert forum_client.delete(f"{API}/users/me", headers=leaving.h).status_code == 204

    assert topic_ids(forum_client) == [other_topic]
    assert forum_client.get(f"{API}/forum/topics/{own_topic}").status_code == 404
    other = forum_client.get(f"{API}/forum/topics/{other_topic}").json()["data"]
    assert other["reply_count"] == 1
    replies = forum_client.get(f"{API}/forum/topics/{other_topic}/comments").json()["data"]
    assert [item["content"] for item in replies["items"]] == ["Reply that stays"]

    with forum_runtime.manager.session_scope() as session:
        topic = session.get(schema.ForumTopic, UUID(own_topic))
        assert topic.user_id is None
        assert (topic.title, topic.body) == ("[deleted]", "[deleted]")
        assert topic.deleted_at is not None
        assert topic.is_pinned is False
        assert all(
            photo.photo_url.startswith("deleted://") and photo.thumb_url is None
            for photo in topic.photos
        )
        assert session.get(schema.ForumTopic, UUID(other_topic)).reply_count == 1
        queued = set(session.scalars(select(schema.MediaDeletionJob.object_key)).all())
        assert media_keys <= queued
