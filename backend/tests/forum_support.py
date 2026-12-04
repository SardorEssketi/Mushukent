"""Shared fixtures and helpers for the Forum tests (ADR-0026)."""

from __future__ import annotations

import sys
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import update

sys.path.insert(0, str(Path(__file__).parent))
from test_blocking import API, Person, block, make_user  # noqa: E402,F401
from test_posts import FakeObjectStorage, _jpeg_bytes, _test_settings  # noqa: E402

from app.core.config import Settings  # noqa: E402
from app.core.container import AppContainer  # noqa: E402
from app.features.auth.infrastructure.tokens import JoseAccessTokenService  # noqa: E402
from app.infrastructure.db.models import schema  # noqa: E402
from app.infrastructure.db.session import DatabaseSessionManager  # noqa: E402
from app.main import app  # noqa: E402


@pytest.fixture()
def forum_runtime(monkeypatch: pytest.MonkeyPatch, db_session_manager: DatabaseSessionManager):
    settings = _test_settings(monkeypatch)
    storage = FakeObjectStorage()
    app.state.container = AppContainer(
        settings=settings, db_session_manager=db_session_manager, object_storage=storage
    )
    app.dependency_overrides.clear()
    try:
        yield SimpleNamespace(
            settings=settings,
            token_service=JoseAccessTokenService(settings),
            manager=db_session_manager,
            fake_storage=storage,
        )
    finally:
        app.dependency_overrides.clear()


@pytest.fixture()
def forum_client(forum_runtime):
    with TestClient(app, raise_server_exceptions=False) as test_client:
        yield test_client


def use_settings(forum_runtime, **values: object) -> Settings:
    """Replace the running app's settings (for example FORUM_CHAT_URL)."""
    settings = forum_runtime.settings.model_copy(update=values)
    app.state.container.settings = settings
    return settings


def create_topic(
    client: TestClient,
    person: Person,
    *,
    category: str = "health",
    title: str = "How often should I take my cat to the vet?",
    body: str = "She is two years old.",
    photos: int = 0,
    key: str | None = None,
):
    headers = dict(person.h)
    if key is not None:
        headers["Idempotency-Key"] = key
    files = [("photos", (f"p{index}.jpg", _jpeg_bytes(), "image/jpeg")) for index in range(photos)]
    return client.post(
        f"{API}/forum/topics",
        headers=headers,
        data={"category": category, "title": title, "body": body},
        files=files or None,
    )


def make_topic(client: TestClient, person: Person, **kwargs) -> str:
    response = create_topic(client, person, **kwargs)
    assert response.status_code == 201, response.text
    return response.json()["data"]["id"]


def list_topics(client: TestClient, person: Person | None = None, **params) -> dict:
    response = client.get(
        f"{API}/forum/topics", headers=person.h if person else None, params=params
    )
    assert response.status_code == 200, response.text
    return response.json()["data"]


def topic_ids(client: TestClient, person: Person | None = None, **params) -> list[str]:
    return [item["id"] for item in list_topics(client, person, **params)["items"]]


def set_last_activity(runtime, topic_id: str, when: datetime) -> None:
    with runtime.manager.session_scope() as session:
        session.execute(
            update(schema.ForumTopic)
            .where(schema.ForumTopic.id == UUID(topic_id))
            .values(last_activity_at=when)
        )


def reply(client: TestClient, person: Person, topic_id: str, content="Answer", parent=None):
    payload: dict[str, object] = {"content": content}
    if parent is not None:
        payload["parent_comment_id"] = parent
    return client.post(f"{API}/forum/topics/{topic_id}/comments", headers=person.h, json=payload)


def new_key() -> str:
    return str(uuid4())
