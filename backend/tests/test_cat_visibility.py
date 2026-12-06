"""AZ-02: a cat is public only while it has a post the viewer may see. A cat whose posts are all
private, deleted, removed or by a suspended or blocked author is hidden from the cat list and
detail, except for the cat's creator and moderators. Totals count public posts only."""

from __future__ import annotations

import sys
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

import pytest

from app.infrastructure.db.models import schema

sys.path.insert(0, str(Path(__file__).parent))
from test_blocking import (  # noqa: E402,F401  (pytest fixtures)
    API,
    Person,
    block,
    client,
    make_cat,
    make_post,
    make_user,
    runtime,
)


def listed(client, viewer: Person | None, filter_by: str) -> set[str]:
    response = client.get(
        f"{API}/cats",
        params={"filter_by": filter_by, "limit": 100},
        headers=viewer.h if viewer else {},
    )
    assert response.status_code == 200, response.text
    return {item["id"] for item in response.json()["data"]["items"]}


def detail_status(client, viewer: Person | None, cat_id: UUID) -> int:
    return client.get(f"{API}/cats/{cat_id}", headers=viewer.h if viewer else {}).status_code


def set_post(runtime, post_id: UUID, **values) -> None:
    with runtime.manager.session_scope() as session:
        post = session.get(schema.Post, post_id)
        for name, value in values.items():
            setattr(post, name, value)


@pytest.mark.parametrize("filter_by", ["recently_added", "recently_seen"])
@pytest.mark.parametrize(
    "hide",
    [
        {"is_public": False},
        {"deleted_at": datetime.now(UTC)},  # deleted by the author or removed by a moderator
    ],
    ids=["private", "deleted"],
)
def test_a_cat_without_a_visible_post_is_hidden_except_from_its_creator_and_moderators(
    client, runtime, filter_by, hide
):
    creator, stranger = make_user(runtime, "Creator"), make_user(runtime, "Stranger")
    moderator = make_user(runtime, "Mod", moderator=True)
    cat = make_cat(runtime, creator)
    post = make_post(runtime, creator, cat_id=cat)
    for viewer in (None, stranger, creator, moderator):
        assert str(cat) in listed(client, viewer, filter_by)
        assert detail_status(client, viewer, cat) == 200

    set_post(runtime, post, **hide)

    for viewer in (None, stranger):
        assert str(cat) not in listed(client, viewer, filter_by)
        assert detail_status(client, viewer, cat) == 404
    for viewer in (creator, moderator):
        assert str(cat) in listed(client, viewer, filter_by)
        assert detail_status(client, viewer, cat) == 200


def test_one_visible_post_keeps_the_cat_public(client, runtime):
    creator, other = make_user(runtime, "Creator"), make_user(runtime, "Other")
    cat = make_cat(runtime, creator)
    hidden = make_post(runtime, creator, cat_id=cat)
    make_post(runtime, other, cat_id=cat)
    set_post(runtime, hidden, is_public=False)
    assert str(cat) in listed(client, None, "recently_added")
    assert detail_status(client, None, cat) == 200


def test_a_cat_whose_only_poster_is_blocked_is_hidden_from_the_blocker(client, runtime):
    poster, viewer = make_user(runtime, "Poster"), make_user(runtime, "Viewer")
    cat = make_cat(runtime, poster)
    make_post(runtime, poster, cat_id=cat)
    assert block(client, viewer, poster).status_code == 204
    assert str(cat) not in listed(client, viewer, "recently_added")
    assert detail_status(client, viewer, cat) == 404
    assert detail_status(client, None, cat) == 200  # others are unaffected


def test_totals_count_public_posts_only(client, runtime):
    creator, other = make_user(runtime, "Creator"), make_user(runtime, "Other")
    cat = make_cat(runtime, creator)
    make_post(runtime, creator, cat_id=cat)
    private = make_post(runtime, other, cat_id=cat)
    set_post(runtime, private, is_public=False)

    data = client.get(f"{API}/cats/{cat}").json()["data"]
    assert data["total_observations"] == 1
    assert data["total_contributors"] == 1
