"""Likes on lost-pet posts, adoption posts, Forum topics and comments (migration 0042).

Same contract as cat-post likes (docs/API.md, Feature: Likes): POST returns
``{liked, like_count}``, a repeated POST is 409 ``ALREADY_LIKED``, DELETE is idempotent (204).
Liking follows the target's read path, blocks and suspensions included (docs/BLOCKING.md);
retracting a like ignores blocks. Runs against the disposable integration database.
"""

from __future__ import annotations

from datetime import UTC, datetime
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from geoalchemy2.elements import WKTElement
from sqlalchemy import func, select, update

from app.core.auth import AuthenticatedPrincipal, Role
from app.core.config import Settings
from app.core.container import AppContainer
from app.features.auth.infrastructure.passwords import PasslibPasswordHasher
from app.features.auth.infrastructure.tokens import JoseAccessTokenService
from app.features.cats.domain.models import CatStatus
from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager
from app.main import app

API = "/api/v1"

pytestmark = pytest.mark.integration


class RecordingPosthog:
    def __init__(self) -> None:
        self.calls: list[tuple[str, dict | None]] = []

    def capture(self, event: str, properties: dict | None = None, **_kwargs) -> None:
        self.calls.append((event, properties))


@pytest.fixture()
def runtime(monkeypatch: pytest.MonkeyPatch, db_session_manager: DatabaseSessionManager):
    monkeypatch.setenv("JWT_SECRET_KEY", "test-secret-key")
    monkeypatch.setenv("JWT_ISSUER", "mushukistan-api")
    monkeypatch.setenv("JWT_AUDIENCE", "mushukistan-mobile")
    monkeypatch.setenv("GOOGLE_OAUTH_CLIENT_ID", "google-client-id")
    settings = Settings()
    app.state.container = AppContainer(settings=settings, db_session_manager=db_session_manager)
    app.dependency_overrides.clear()
    try:
        yield SimpleNamespace(
            token_service=JoseAccessTokenService(settings), manager=db_session_manager
        )
    finally:
        app.dependency_overrides.clear()


@pytest.fixture()
def client(runtime):
    with TestClient(app, raise_server_exceptions=False) as test_client:
        yield test_client


class Person:
    def __init__(self, user_id: UUID, token: str) -> None:
        self.id = user_id
        self.h = {"Authorization": f"Bearer {token}"}


def make_user(runtime, *, moderator: bool = False) -> Person:
    with runtime.manager.session_scope() as session:
        user = schema.User(
            email=f"liker-{uuid4().hex}@example.com",
            name="Liker",
            password_hash=PasslibPasswordHasher().hash_password("StrongPass123"),
            is_moderator=moderator,
        )
        session.add(user)
        session.flush()
        token = runtime.token_service.issue_access_token(
            AuthenticatedPrincipal(user_id=user.id, role=Role.MODERATOR if moderator else Role.USER)
        )
        return Person(user.id, token)


def make_post(runtime, author: Person) -> UUID:
    with runtime.manager.session_scope() as session:
        cat = schema.Cat(name="Cat", status=CatStatus.UNKNOWN, created_by=author.id)
        session.add(cat)
        session.flush()
        post = schema.Post(
            cat_id=cat.id,
            user_id=author.id,
            photo_url="https://example.com/p.jpg",
            description="obs",
            location=WKTElement("POINT(69.25 41.3)", srid=4326),
            status=CatStatus.UNKNOWN,
            is_public=True,
        )
        session.add(post)
        session.flush()
        return post.id


def make_lost_pet(runtime, owner: Person, *, is_resolved: bool = False) -> UUID:
    with runtime.manager.session_scope() as session:
        pet = schema.LostPet(
            user_id=owner.id,
            pet_name="Rex",
            owner_phone_number="+998901234567",
            owner_phone_publication_consent=True,
            last_seen_location=WKTElement("POINT(69.25 41.3)", srid=4326),
            is_resolved=is_resolved,
        )
        session.add(pet)
        session.flush()
        session.add(
            schema.LostPetPhoto(
                lost_pet_id=pet.id, photo_url="https://example.com/l.jpg", position=0
            )
        )
        return pet.id


def make_adoption(runtime, owner: Person, *, is_resolved: bool = False) -> UUID:
    with runtime.manager.session_scope() as session:
        post = schema.AdoptionPost(
            user_id=owner.id,
            pet_name="Murka",
            owner_phone_number="+998901234567",
            owner_phone_publication_consent=True,
            is_resolved=is_resolved,
        )
        session.add(post)
        session.flush()
        session.add(
            schema.AdoptionPostPhoto(
                adoption_post_id=post.id, photo_url="https://example.com/a.jpg", position=0
            )
        )
        return post.id


def make_topic(runtime, author: Person) -> UUID:
    with runtime.manager.session_scope() as session:
        topic = schema.ForumTopic(user_id=author.id, category="health", title="Help", body="Hi")
        session.add(topic)
        session.flush()
        return topic.id


def make_publication(runtime, kind: str, author: Person) -> UUID:
    return {
        "post": make_post,
        "lost_pet": make_lost_pet,
        "adoption_post": make_adoption,
        "forum_topic": make_topic,
    }[kind](runtime, author)


COMMENT_FK = {
    "post": "post_id",
    "lost_pet": "lost_pet_id",
    "adoption_post": "adoption_post_id",
    "forum_topic": "forum_topic_id",
}


def make_comment(runtime, author: Person, kind: str, publication_id: UUID) -> UUID:
    with runtime.manager.session_scope() as session:
        comment = schema.Comment(
            user_id=author.id, content="hello", **{COMMENT_FK[kind]: publication_id}
        )
        session.add(comment)
        session.flush()
        return comment.id


LIKE_PATH = {
    "lost_pet": "/lost-pets/{}/likes",
    "adoption_post": "/adoption-posts/{}/likes",
    "forum_topic": "/forum/topics/{}/likes",
    "comment": "/comments/{}/likes",
}
DETAIL_PATH = {
    "lost_pet": "/lost-pets/{}",
    "adoption_post": "/adoption-posts/{}",
    "forum_topic": "/forum/topics/{}",
}
COMMENTS_PATH = {
    "post": "/posts/{}/comments",
    "lost_pet": "/lost-pets/{}/comments",
    "adoption_post": "/adoption-posts/{}/comments",
    "forum_topic": "/forum/topics/{}/comments",
}
NOT_FOUND = {
    "lost_pet": "LOST_PET_NOT_FOUND",
    "adoption_post": "ADOPTION_POST_NOT_FOUND",
    "forum_topic": "FORUM_TOPIC_NOT_FOUND",
    "comment": "COMMENT_NOT_FOUND",
}
LIKE_MODEL = {
    "lost_pet": (schema.LostPetLike, "lost_pet_id", schema.LostPet),
    "adoption_post": (schema.AdoptionPostLike, "adoption_post_id", schema.AdoptionPost),
    "forum_topic": (schema.ForumTopicLike, "forum_topic_id", schema.ForumTopic),
    "comment": (schema.CommentLike, "comment_id", schema.Comment),
}
PUBLICATIONS = ["lost_pet", "adoption_post", "forum_topic"]


def like(client, target: str, target_id: UUID, person: Person | None):
    return client.post(
        API + LIKE_PATH[target].format(target_id), headers=person.h if person else {}
    )


def unlike(client, target: str, target_id: UUID, person: Person):
    return client.delete(API + LIKE_PATH[target].format(target_id), headers=person.h)


def stored(runtime, target: str, target_id: UUID) -> tuple[int, int]:
    """(stored like_count, like rows) of a target."""
    like_model, fk, model = LIKE_MODEL[target]
    with runtime.manager.session_scope() as session:
        count = session.scalar(select(model.like_count).where(model.id == target_id))
        rows = session.scalar(
            select(func.count()).select_from(like_model).where(getattr(like_model, fk) == target_id)
        )
        return int(count), int(rows)


def detail(client, target: str, target_id: UUID, person: Person | None) -> dict:
    response = client.get(
        API + DETAIL_PATH[target].format(target_id), headers=person.h if person else {}
    )
    assert response.status_code == 200, response.text
    return response.json()["data"]


def comment_item(client, kind: str, publication_id: UUID, comment_id: UUID, person) -> dict:
    response = client.get(
        API + COMMENTS_PATH[kind].format(publication_id), headers=person.h if person else {}
    )
    assert response.status_code == 200, response.text
    (item,) = [i for i in response.json()["data"]["items"] if i["id"] == str(comment_id)]
    return item


def block(runtime, blocker: Person, blocked: Person) -> None:
    with runtime.manager.session_scope() as session:
        session.add(schema.UserBlock(blocker_id=blocker.id, blocked_id=blocked.id))


def suspend(runtime, person: Person) -> None:
    with runtime.manager.session_scope() as session:
        session.execute(
            update(schema.User)
            .where(schema.User.id == person.id)
            .values(suspended_at=datetime.now(UTC), is_active=False)
        )


# ------------------------------------------------------------------------------- contract


@pytest.mark.parametrize("target", PUBLICATIONS)
def test_like_contract_and_detail_fields(client, runtime, target) -> None:
    author, alice, bob = make_user(runtime), make_user(runtime), make_user(runtime)
    target_id = make_publication(runtime, target, author)

    first = like(client, target, target_id, alice)
    assert first.status_code == 200, first.text
    assert first.json()["data"] == {"liked": True, "like_count": 1}

    duplicate = like(client, target, target_id, alice)
    assert duplicate.status_code == 409
    assert duplicate.json()["error"]["code"] == "ALREADY_LIKED"

    assert like(client, target, target_id, bob).json()["data"] == {"liked": True, "like_count": 2}
    assert stored(runtime, target, target_id) == (2, 2)

    assert detail(client, target, target_id, alice)["like_count"] == 2
    assert detail(client, target, target_id, alice)["is_liked_by_me"] is True
    assert detail(client, target, target_id, author)["is_liked_by_me"] is False
    anonymous = detail(client, target, target_id, None)
    assert (anonymous["like_count"], anonymous["is_liked_by_me"]) == (2, False)

    assert unlike(client, target, target_id, alice).status_code == 204
    assert unlike(client, target, target_id, alice).status_code == 204  # idempotent
    assert stored(runtime, target, target_id) == (1, 1)
    assert detail(client, target, target_id, alice)["is_liked_by_me"] is False

    # The author may like their own publication, as with cat posts.
    assert like(client, target, target_id, author).json()["data"]["like_count"] == 2


@pytest.mark.parametrize("target", [*PUBLICATIONS, "comment"])
def test_anonymous_and_unknown_targets(client, runtime, target) -> None:
    person = make_user(runtime)
    missing = uuid4()
    assert like(client, target, missing, None).status_code == 401
    assert client.delete(API + LIKE_PATH[target].format(missing)).status_code == 401
    response = like(client, target, missing, person)
    assert response.status_code == 404
    assert response.json()["error"]["code"] == NOT_FOUND[target]
    assert unlike(client, target, missing, person).status_code == 404


@pytest.mark.parametrize("kind", ["post", "lost_pet", "adoption_post", "forum_topic"])
def test_comment_and_reply_likes_on_every_publication(client, runtime, kind) -> None:
    author, commenter, alice = make_user(runtime), make_user(runtime), make_user(runtime)
    publication_id = make_publication(runtime, kind, author)
    comment_id = make_comment(runtime, commenter, kind, publication_id)

    response = like(client, "comment", comment_id, alice)
    assert response.status_code == 200, response.text
    assert response.json()["data"] == {"liked": True, "like_count": 1}
    assert like(client, "comment", comment_id, alice).json()["error"]["code"] == "ALREADY_LIKED"

    item = comment_item(client, kind, publication_id, comment_id, alice)
    assert (item["like_count"], item["is_liked_by_me"]) == (1, True)
    item = comment_item(client, kind, publication_id, comment_id, None)
    assert (item["like_count"], item["is_liked_by_me"]) == (1, False)

    assert unlike(client, "comment", comment_id, alice).status_code == 204
    assert unlike(client, "comment", comment_id, alice).status_code == 204
    assert stored(runtime, "comment", comment_id) == (0, 0)


def test_lists_and_feed_carry_like_fields(client, runtime) -> None:
    author, alice = make_user(runtime), make_user(runtime)
    pet = make_lost_pet(runtime, author)
    adoption = make_adoption(runtime, author)
    topic = make_topic(runtime, author)
    comment = make_comment(runtime, author, "forum_topic", topic)
    for target, target_id in (
        ("lost_pet", pet),
        ("adoption_post", adoption),
        ("forum_topic", topic),
        ("comment", comment),
    ):
        assert like(client, target, target_id, alice).status_code == 200

    def item(path: str, item_id: UUID, person: Person | None) -> dict:
        response = client.get(API + path, headers=person.h if person else {})
        assert response.status_code == 200, response.text
        (found,) = [i for i in response.json()["data"]["items"] if i["id"] == str(item_id)]
        return found

    for path, item_id in (
        ("/lost-pets", pet),
        ("/adoption-posts", adoption),
        ("/feed", pet),
        ("/feed", adoption),
        ("/feed?filter=adoption", adoption),
        ("/forum/topics", topic),
        ("/forum/topics?category=health", topic),
        (f"/users/{author.id}/comments", comment),
    ):
        mine = item(path, item_id, alice)
        assert (mine["like_count"], mine["is_liked_by_me"]) == (1, True), path
        assert item(path, item_id, None)["is_liked_by_me"] is False, path
        assert item(path, item_id, author)["is_liked_by_me"] is False, path


def test_own_lists_and_comment_writes_carry_like_fields(client, runtime) -> None:
    author = make_user(runtime)
    pet = make_lost_pet(runtime, author)
    adoption = make_adoption(runtime, author)
    assert like(client, "lost_pet", pet, author).status_code == 200
    assert like(client, "adoption_post", adoption, author).status_code == 200
    for path, item_id in (("/lost-pets/mine", pet), ("/adoption-posts/mine", adoption)):
        response = client.get(API + path, headers=author.h)
        assert response.status_code == 200, response.text
        (found,) = [i for i in response.json()["data"]["items"] if i["id"] == str(item_id)]
        assert (found["like_count"], found["is_liked_by_me"]) == (1, True), path

    created = client.post(
        f"{API}/lost-pets/{pet}/comments", headers=author.h, json={"content": "Still looking"}
    )
    assert created.status_code == 201, created.text
    comment = created.json()["data"]
    assert (comment["like_count"], comment["is_liked_by_me"]) == (0, False)

    assert like(client, "comment", UUID(comment["id"]), author).status_code == 200
    edited = client.patch(
        f"{API}/comments/{comment['id']}", headers=author.h, json={"content": "Found him"}
    )
    assert edited.status_code == 200, edited.text
    assert (edited.json()["data"]["like_count"], edited.json()["data"]["is_liked_by_me"]) == (
        1,
        True,
    )


def test_cat_post_likes_are_unchanged(client, runtime) -> None:
    """Cat posts keep the ``likes`` table and their own path; the other tables stay empty."""
    author, alice = make_user(runtime), make_user(runtime)
    post = make_post(runtime, author)
    response = client.post(f"{API}/posts/{post}/likes", headers=alice.h)
    assert response.status_code == 200, response.text
    assert response.json()["data"] == {"liked": True, "like_count": 1}
    assert client.post(f"{API}/posts/{post}/likes", headers=alice.h).status_code == 409
    feed = client.get(f"{API}/feed", headers=alice.h).json()["data"]["items"]
    (item,) = [i for i in feed if i["id"] == str(post)]
    assert (item["like_count"], item["is_liked_by_me"]) == (1, True)
    with runtime.manager.session_scope() as session:
        assert session.scalar(select(func.count()).select_from(schema.Like)) == 1
        for like_model, _, _ in LIKE_MODEL.values():
            assert session.scalar(select(func.count()).select_from(like_model)) == 0
    assert client.delete(f"{API}/posts/{post}/likes", headers=alice.h).status_code == 204
    assert client.delete(f"{API}/posts/{post}/likes", headers=alice.h).status_code == 204


def test_resolved_lost_pet_and_rehomed_adoption_stay_likeable(client, runtime) -> None:
    """They stay readable by id (docs/API.md), so they can be liked like any readable item."""
    author, alice = make_user(runtime), make_user(runtime)
    pet = make_lost_pet(runtime, author, is_resolved=True)
    adoption = make_adoption(runtime, author, is_resolved=True)
    assert like(client, "lost_pet", pet, alice).status_code == 200
    assert like(client, "adoption_post", adoption, alice).status_code == 200


# ---------------------------------------------------------------------- visibility rules


@pytest.mark.parametrize("target", PUBLICATIONS)
def test_deleted_or_private_publications_answer_not_found(client, runtime, target) -> None:
    author, alice = make_user(runtime), make_user(runtime)
    target_id = make_publication(runtime, target, author)
    assert like(client, target, target_id, alice).status_code == 200
    _, _, model = LIKE_MODEL[target]
    with runtime.manager.session_scope() as session:
        session.execute(
            update(model).where(model.id == target_id).values(deleted_at=datetime.now(UTC))
        )
    response = like(client, target, target_id, make_user(runtime))
    assert response.status_code == 404
    assert response.json()["error"]["code"] == NOT_FOUND[target]
    assert unlike(client, target, target_id, alice).status_code == 404


@pytest.mark.parametrize("target", PUBLICATIONS)
def test_blocked_or_suspended_author_answers_not_found(client, runtime, target) -> None:
    author, alice, carol = make_user(runtime), make_user(runtime), make_user(runtime)
    target_id = make_publication(runtime, target, author)
    assert like(client, target, target_id, alice).status_code == 200

    block(runtime, author, alice)  # the author blocks the liker: either direction hides it
    response = like(client, target, target_id, alice)
    assert response.status_code == 404
    assert response.json()["error"]["code"] == NOT_FOUND[target]
    # The global count still includes the blocked user's like ...
    assert like(client, target, target_id, carol).json()["data"]["like_count"] == 2
    # ... and the like can still be retracted (docs/BLOCKING.md).
    assert unlike(client, target, target_id, alice).status_code == 204
    assert stored(runtime, target, target_id) == (1, 1)

    suspend(runtime, author)
    response = like(client, target, target_id, make_user(runtime))
    assert response.status_code == 404
    assert response.json()["error"]["code"] == NOT_FOUND[target]


def test_comment_visibility_rules(client, runtime) -> None:
    author, commenter, alice = make_user(runtime), make_user(runtime), make_user(runtime)
    topic = make_topic(runtime, author)
    comment = make_comment(runtime, commenter, "forum_topic", topic)
    assert like(client, "comment", comment, alice).status_code == 200

    # A block with the comment author hides the comment; retracting still works.
    block(runtime, alice, commenter)
    response = like(client, "comment", comment, alice)
    assert (response.status_code, response.json()["error"]["code"]) == (404, "COMMENT_NOT_FOUND")
    assert unlike(client, "comment", comment, alice).status_code == 204
    assert stored(runtime, "comment", comment) == (0, 0)

    # A block with the publication's author hides the comment too.
    bob = make_user(runtime)
    block(runtime, author, bob)
    assert like(client, "comment", comment, bob).status_code == 404

    # A suspended publication author hides it for everyone.
    pet_owner = make_user(runtime)
    pet = make_lost_pet(runtime, pet_owner)
    pet_comment = make_comment(runtime, commenter, "lost_pet", pet)
    suspend(runtime, pet_owner)
    assert like(client, "comment", pet_comment, make_user(runtime)).status_code == 404

    # So does a suspended comment author.
    other_topic = make_topic(runtime, make_user(runtime))
    other_commenter = make_user(runtime)
    other_comment = make_comment(runtime, other_commenter, "forum_topic", other_topic)
    suspend(runtime, other_commenter)
    assert like(client, "comment", other_comment, make_user(runtime)).status_code == 404


def test_deleted_comment_or_hidden_publication_answers_not_found(client, runtime) -> None:
    author, commenter, alice = make_user(runtime), make_user(runtime), make_user(runtime)
    post = make_post(runtime, author)
    deleted = make_comment(runtime, commenter, "post", post)
    on_private_post = make_comment(runtime, commenter, "post", make_post(runtime, author))
    adoption = make_adoption(runtime, author)
    on_deleted_adoption = make_comment(runtime, commenter, "adoption_post", adoption)
    now = datetime.now(UTC)
    with runtime.manager.session_scope() as session:
        session.execute(
            update(schema.Comment).where(schema.Comment.id == deleted).values(deleted_at=now)
        )
        session.execute(
            update(schema.Post)
            .where(
                schema.Post.id
                == select(schema.Comment.post_id)
                .where(schema.Comment.id == on_private_post)
                .scalar_subquery()
            )
            .values(is_public=False)
        )
        session.execute(
            update(schema.AdoptionPost)
            .where(schema.AdoptionPost.id == adoption)
            .values(deleted_at=now)
        )

    for comment_id in (deleted, on_private_post, on_deleted_adoption):
        response = like(client, "comment", comment_id, alice)
        assert response.status_code == 404
        assert response.json()["error"]["code"] == "COMMENT_NOT_FOUND"

    # The author of a private post still sees its comments (read path), so can like them.
    assert like(client, "comment", on_private_post, author).status_code == 200


# ------------------------------------------------------------------- account deletion


def test_account_deletion_removes_likes_and_lowers_counts(client, runtime) -> None:
    author, leaver, stayer = make_user(runtime), make_user(runtime), make_user(runtime)
    targets = {
        "lost_pet": make_lost_pet(runtime, author),
        "adoption_post": make_adoption(runtime, author),
        "forum_topic": make_topic(runtime, author),
    }
    targets["comment"] = make_comment(runtime, author, "forum_topic", targets["forum_topic"])
    leaver_comment = make_comment(runtime, leaver, "forum_topic", targets["forum_topic"])
    for target, target_id in targets.items():
        assert like(client, target, target_id, leaver).status_code == 200
        assert like(client, target, target_id, stayer).status_code == 200
    assert like(client, "comment", leaver_comment, stayer).status_code == 200

    assert client.delete(f"{API}/users/me", headers=leaver.h).status_code == 204

    for target, target_id in targets.items():
        assert stored(runtime, target, target_id) == (1, 1), target
    with runtime.manager.session_scope() as session:
        for like_model, _, _ in LIKE_MODEL.values():
            assert (
                session.scalar(
                    select(func.count())
                    .select_from(like_model)
                    .where(like_model.user_id == leaver.id)
                )
                == 0
            )
    # Likes others gave the deleted account's (now soft-deleted) comment are kept.
    assert stored(runtime, "comment", leaver_comment) == (1, 1)


# -------------------------------------------------------------------------- analytics


@pytest.fixture()
def recorder(client):
    previous = getattr(client.app.state, "posthog_client", None)
    client.app.state.posthog_client = RecordingPosthog()
    try:
        yield client.app.state.posthog_client
    finally:
        client.app.state.posthog_client = previous


def test_analytics_events_carry_the_target(client, runtime, recorder) -> None:
    author, alice = make_user(runtime), make_user(runtime)
    post = make_post(runtime, author)
    pet = make_lost_pet(runtime, author)
    adoption = make_adoption(runtime, author)
    topic = make_topic(runtime, author)
    reply = make_comment(runtime, author, "forum_topic", topic)
    pet_comment = make_comment(runtime, author, "lost_pet", pet)

    assert client.post(f"{API}/posts/{post}/likes", headers=alice.h).status_code == 200
    for target, target_id in (
        ("lost_pet", pet),
        ("adoption_post", adoption),
        ("forum_topic", topic),
        ("comment", reply),
        ("comment", pet_comment),
    ):
        assert like(client, target, target_id, alice).status_code == 200
    # Failed likes and unlikes send nothing.
    assert like(client, "lost_pet", pet, alice).status_code == 409
    assert unlike(client, "lost_pet", pet, alice).status_code == 204

    assert recorder.calls == [
        ("post_liked", {"like_target": "post"}),
        ("post_liked", {"like_target": "lost_pet"}),
        ("post_liked", {"like_target": "adoption_post"}),
        ("post_liked", {"like_target": "forum_topic"}),
        ("comment_liked", {"comment_target": "forum_topic"}),
        ("comment_liked", {"comment_target": "lost_pet"}),
    ]
