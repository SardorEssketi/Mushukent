"""Map pin pictures: ``preview_thumb_url`` on cats and ``thumb_url`` on lost-pet map items.

The picture must follow the visibility of the post or announcement it comes from: a deleted,
private, blocked or suspended author's photo never reaches a pin.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import update

from app.infrastructure.db.models import schema
from tests.test_feed_map import (  # noqa: F401 (fixtures)
    _create_cat,
    _create_lost_pet,
    _create_post,
    _create_user_with_token,
    client,
    feed_runtime,
)

BBOX = "69.0,41.0,69.5,41.5"


def _set_thumb(feed_runtime, post_id, thumb_url: str | None) -> None:
    with feed_runtime.db_session_manager.session_scope() as session:
        session.execute(
            update(schema.Post).where(schema.Post.id == post_id).values(thumb_url=thumb_url)
        )


def _cat_pins(client: TestClient, token: str | None = None) -> dict[str, str | None]:
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    response = client.get("/api/v1/cats", params={"bbox": BBOX, "limit": 50}, headers=headers)
    assert response.status_code == 200
    return {item["id"]: item.get("preview_thumb_url") for item in response.json()["data"]["items"]}


@pytest.mark.integration
def test_cat_pin_uses_the_latest_visible_post_thumbnail(client: TestClient, feed_runtime) -> None:
    user, _ = _create_user_with_token(
        feed_runtime.db_session_manager, feed_runtime.token_service, email="pins-a@example.com"
    )
    cat = _create_cat(
        feed_runtime.db_session_manager, creator_id=user.id, canonical_location=(41.3, 69.25)
    )
    older = _create_post(
        feed_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=user.id,
        created_at=datetime.now(UTC) - timedelta(hours=3),
    )
    newer = _create_post(
        feed_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=user.id,
        created_at=datetime.now(UTC) - timedelta(hours=1),
    )
    _set_thumb(feed_runtime, older, "https://example.com/older-thumb.jpg")
    _set_thumb(feed_runtime, newer, "https://example.com/newer-thumb.jpg")

    assert _cat_pins(client)[str(cat.id)] == "https://example.com/newer-thumb.jpg"

    # Deleted, then private: the pin falls back to the older visible post.
    with feed_runtime.db_session_manager.session_scope() as session:
        session.execute(
            update(schema.Post).where(schema.Post.id == newer).values(deleted_at=datetime.now(UTC))
        )
    assert _cat_pins(client)[str(cat.id)] == "https://example.com/older-thumb.jpg"

    with feed_runtime.db_session_manager.session_scope() as session:
        session.execute(
            update(schema.Post)
            .where(schema.Post.id == newer)
            .values(deleted_at=None, is_public=False)
        )
    assert _cat_pins(client)[str(cat.id)] == "https://example.com/older-thumb.jpg"

    # No thumbnail: null, never the full-size photo.
    _set_thumb(feed_runtime, older, None)
    pins = _cat_pins(client)
    assert pins[str(cat.id)] is None


@pytest.mark.integration
def test_cat_pin_hides_blocked_and_suspended_authors_photos(
    client: TestClient, feed_runtime
) -> None:
    author, _ = _create_user_with_token(
        feed_runtime.db_session_manager, feed_runtime.token_service, email="pins-author@example.com"
    )
    other, _ = _create_user_with_token(
        feed_runtime.db_session_manager, feed_runtime.token_service, email="pins-other@example.com"
    )
    viewer, viewer_token = _create_user_with_token(
        feed_runtime.db_session_manager, feed_runtime.token_service, email="pins-viewer@example.com"
    )
    cat = _create_cat(
        feed_runtime.db_session_manager, creator_id=other.id, canonical_location=(41.3, 69.25)
    )
    by_other = _create_post(
        feed_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=other.id,
        created_at=datetime.now(UTC) - timedelta(hours=3),
    )
    by_author = _create_post(
        feed_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=author.id,
        created_at=datetime.now(UTC) - timedelta(hours=1),
    )
    _set_thumb(feed_runtime, by_other, "https://example.com/other-thumb.jpg")
    _set_thumb(feed_runtime, by_author, "https://example.com/author-thumb.jpg")

    assert _cat_pins(client, viewer_token)[str(cat.id)] == "https://example.com/author-thumb.jpg"
    assert _cat_pins(client)[str(cat.id)] == "https://example.com/author-thumb.jpg"

    # The viewer blocks the author: only this viewer's pin changes.
    with feed_runtime.db_session_manager.session_scope() as session:
        session.add(schema.UserBlock(blocker_id=viewer.id, blocked_id=author.id))
    assert _cat_pins(client, viewer_token)[str(cat.id)] == "https://example.com/other-thumb.jpg"
    assert _cat_pins(client)[str(cat.id)] == "https://example.com/author-thumb.jpg"

    # The author is suspended: nobody, guests included, sees the author's photo.
    with feed_runtime.db_session_manager.session_scope() as session:
        session.execute(
            update(schema.User)
            .where(schema.User.id == author.id)
            .values(suspended_at=datetime.now(UTC))
        )
    assert _cat_pins(client)[str(cat.id)] == "https://example.com/other-thumb.jpg"


@pytest.mark.integration
def test_cat_without_visible_post_is_not_a_pin(client: TestClient, feed_runtime) -> None:
    user, _ = _create_user_with_token(
        feed_runtime.db_session_manager, feed_runtime.token_service, email="pins-none@example.com"
    )
    cat = _create_cat(
        feed_runtime.db_session_manager, creator_id=user.id, canonical_location=(41.3, 69.25)
    )
    post = _create_post(feed_runtime.db_session_manager, cat_id=cat.id, user_id=user.id)
    with feed_runtime.db_session_manager.session_scope() as session:
        session.execute(
            update(schema.Post).where(schema.Post.id == post).values(deleted_at=datetime.now(UTC))
        )
    assert str(cat.id) not in _cat_pins(client)


@pytest.mark.integration
def test_lost_pet_map_item_carries_the_first_photo_thumbnail(
    client: TestClient, feed_runtime
) -> None:
    owner, _ = _create_user_with_token(
        feed_runtime.db_session_manager, feed_runtime.token_service, email="pins-lost@example.com"
    )
    with_photo = _create_lost_pet(feed_runtime.db_session_manager, user_id=owner.id)
    without_thumb = _create_lost_pet(feed_runtime.db_session_manager, user_id=owner.id)
    with feed_runtime.db_session_manager.session_scope() as session:
        session.add(
            schema.LostPetPhoto(
                lost_pet_id=with_photo,
                photo_url="https://example.com/second.jpg",
                thumb_url="https://example.com/second-thumb.jpg",
                position=1,
            )
        )
        session.execute(
            update(schema.LostPetPhoto)
            .where(schema.LostPetPhoto.lost_pet_id == without_thumb)
            .values(thumb_url=None)
        )

    response = client.get("/api/v1/lost-pets/map", params={"bbox": BBOX})
    assert response.status_code == 200
    items = {item["id"]: item for item in response.json()["data"]["items"]}
    assert items[str(with_photo)]["thumb_url"] == "https://example.com/lost-pet-thumb.jpg"
    # No thumbnail: the field is left out (the endpoint drops nulls); never the full photo.
    assert "thumb_url" not in items[str(without_thumb)]
