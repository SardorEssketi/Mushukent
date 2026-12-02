# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Forum analytics (ADR-0026): event names and properties only, never text or personal data."""

from __future__ import annotations

import pytest
from forum_support import (  # noqa: F401
    create_topic,
    forum_client,
    forum_runtime,
    make_topic,
    make_user,
    new_key,
    reply,
)

from app.main import app

TITLE = "Private title about my neighbour"
BODY = "Private body text with +998901234567"


class RecordingClient:
    def __init__(self) -> None:
        self.calls: list[tuple[tuple, dict]] = []

    def capture(self, *args, **kwargs):
        self.calls.append((args, kwargs))

    def events(self) -> list[tuple[str, dict]]:
        return [(args[0], kwargs.get("properties", {})) for args, kwargs in self.calls]


@pytest.fixture()
def recorder(forum_client):
    previous = getattr(app.state, "posthog_client", None)
    client = RecordingClient()
    app.state.posthog_client = client
    try:
        yield client
    finally:
        app.state.posthog_client = previous


def test_forum_events_carry_only_categories_counts_and_flags(
    forum_client, forum_runtime, recorder
) -> None:
    author, helper = make_user(forum_runtime, "Author"), make_user(forum_runtime, "Helper")
    key = new_key()
    created = create_topic(
        forum_client, author, category="behavior", title=TITLE, body=BODY, photos=2, key=key
    )
    assert created.status_code == 201
    # A replayed publication is not counted twice.
    assert (
        create_topic(
            forum_client, author, category="behavior", title=TITLE, body=BODY, photos=2, key=key
        ).status_code
        == 201
    )
    topic_id = created.json()["data"]["id"]
    first = reply(forum_client, helper, topic_id, "Private reply text").json()["data"]["id"]
    reply(forum_client, author, topic_id, "Private nested text", parent=first)

    assert recorder.events() == [
        ("forum_topic_created", {"category": "behavior", "photo_count": 2}),
        ("comment_created", {"comment_target": "forum_topic"}),
        ("forum_reply_created", {"category": "behavior", "is_reply_to_reply": False}),
        ("comment_created", {"comment_target": "forum_topic"}),
        ("forum_reply_created", {"category": "behavior", "is_reply_to_reply": True}),
    ]
    sent = repr(recorder.calls)
    for secret in (TITLE, BODY, "Private reply", "Private nested", "Author", "Helper", "+998"):
        assert secret not in sent


def test_meta_and_reads_send_no_events(forum_client, forum_runtime, recorder) -> None:
    author = make_user(forum_runtime, "Author")
    topic_id = make_topic(forum_client, author)
    recorder.calls.clear()
    forum_client.get("/api/v1/forum/meta")
    forum_client.get("/api/v1/forum/topics")
    forum_client.get(f"/api/v1/forum/topics/{topic_id}")
    assert recorder.calls == []
