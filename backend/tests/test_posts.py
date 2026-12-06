from __future__ import annotations

import io
import json
from dataclasses import dataclass, field
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from geoalchemy2.elements import WKTElement
from PIL import Image
from sqlalchemy import func, select

from app.core.auth import AuthenticatedPrincipal, Role
from app.core.config import Settings
from app.core.container import AppContainer
from app.core.storage import ObjectStorage, StoredObject
from app.features.auth.infrastructure.passwords import PasslibPasswordHasher
from app.features.auth.infrastructure.tokens import JoseAccessTokenService
from app.features.cats.domain.models import CatStatus
from app.features.posts.infrastructure.repositories import SqlAlchemyPostRepository
from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager
from app.main import app


def _test_settings(monkeypatch: pytest.MonkeyPatch) -> Settings:
    monkeypatch.setenv("JWT_SECRET_KEY", "test-secret-key")
    monkeypatch.setenv("JWT_ISSUER", "mushukistan-api")
    monkeypatch.setenv("JWT_AUDIENCE", "mushukistan-mobile")
    monkeypatch.setenv("GOOGLE_OAUTH_CLIENT_ID", "google-client-id")
    monkeypatch.setenv(
        "DATABASE_URL",
        "postgresql+psycopg://mushukistan:change_me@localhost:5432/mushukistan_validation",
    )
    return Settings()


@dataclass(slots=True)
class FakeObjectStorage(ObjectStorage):
    bucket_name = "mushukistan-media"

    bucket_name: str = "fake-bucket"
    objects: dict[str, StoredObject] = field(default_factory=dict)
    deleted_keys: list[str] = field(default_factory=list)

    def upload(
        self,
        *,
        key: str,
        content: bytes,
        content_type: str,
        metadata: dict[str, str] | None = None,
        cache_control: str | None = None,
    ) -> StoredObject:
        stored = StoredObject(
            key=key,
            url=self.public_url(key),
            content_type=content_type,
            size_bytes=len(content),
            etag="fake-etag",
        )
        self.objects[key] = stored
        return stored

    def delete(self, key: str) -> None:
        self.deleted_keys.append(key)
        self.objects.pop(key, None)

    def exists(self, key: str) -> bool:
        return key in self.objects

    def public_url(self, key: str) -> str:
        return f"https://storage.example/{key}"


@pytest.fixture()
def posts_runtime(monkeypatch: pytest.MonkeyPatch, db_session_manager: DatabaseSessionManager):
    settings = _test_settings(monkeypatch)
    token_service = JoseAccessTokenService(settings)
    fake_storage = FakeObjectStorage()

    app.state.container = AppContainer(
        settings=settings,
        db_session_manager=db_session_manager,
        object_storage=fake_storage,
    )
    app.dependency_overrides.clear()

    context = SimpleNamespace(
        settings=settings,
        token_service=token_service,
        db_session_manager=db_session_manager,
        fake_storage=fake_storage,
    )

    try:
        yield context
    finally:
        app.dependency_overrides.clear()


@pytest.fixture()
def client(posts_runtime):
    with TestClient(app, raise_server_exceptions=False) as test_client:
        yield test_client


def _create_user_with_token(
    db_session_manager: DatabaseSessionManager,
    token_service: JoseAccessTokenService,
    *,
    email: str,
    name: str = "Post User",
    is_active: bool = True,
    is_moderator: bool = False,
):
    with db_session_manager.session_scope() as session:
        user = schema.User(
            email=email,
            name=name,
            password_hash=PasslibPasswordHasher().hash_password("StrongPass123"),
            is_active=is_active,
            is_moderator=is_moderator,
        )
        session.add(user)
        session.flush()
        token = token_service.issue_access_token(
            AuthenticatedPrincipal(
                user_id=user.id,
                role=Role.MODERATOR if is_moderator else Role.USER,
            )
        )
        return user, token


def _jpeg_bytes(
    color: tuple[int, int, int] = (255, 0, 0), size: tuple[int, int] = (512, 512)
) -> bytes:
    image = Image.new("RGB", size, color=color)
    buffer = io.BytesIO()
    image.save(buffer, format="JPEG", quality=90)
    return buffer.getvalue()


def _with_photo(body: dict[str, object]) -> dict[str, object]:
    """A post body sent the way the app sends it: multipart with one uploaded photo (AZ-01)."""

    def field(value: object) -> str:
        if isinstance(value, bool):
            return "true" if value else "false"
        if isinstance(value, dict):
            return json.dumps(value)
        return str(value)

    return {
        "data": {key: field(value) for key, value in body.items()},
        "files": {"photo": ("photo.jpg", _jpeg_bytes(), "image/jpeg")},
    }


def _create_cat(
    db_session_manager: DatabaseSessionManager,
    *,
    creator_id: UUID | None,
    name: str = "Mittens",
    status: CatStatus = CatStatus.UNKNOWN,
    is_active: bool = True,
    deleted_at: datetime | None = None,
    merged_into: UUID | None = None,
):
    with db_session_manager.session_scope() as session:
        cat = schema.Cat(
            name=name,
            status=status,
            created_by=creator_id,
            is_active=is_active,
            deleted_at=deleted_at,
            merged_into=merged_into,
        )
        session.add(cat)
        session.flush()
        return cat


def _create_post(
    db_session_manager: DatabaseSessionManager,
    *,
    cat_id: UUID,
    user_id: UUID,
    photo_url: str = "https://example.com/post.jpg",
    thumb_url: str | None = "https://example.com/thumb.jpg",
    description: str = "Observation",
    is_public: bool = True,
    like_count: int = 0,
    comment_count: int = 0,
    created_at: datetime | None = None,
) -> UUID:
    created_at = created_at or datetime.now(UTC)
    with db_session_manager.session_scope() as session:
        post = schema.Post(
            cat_id=cat_id,
            user_id=user_id,
            photo_url=photo_url,
            thumb_url=thumb_url,
            description=description,
            location=WKTElement("POINT(69.25 41.3)", srid=4326),
            status=CatStatus.UNKNOWN,
            is_public=is_public,
            like_count=like_count,
            comment_count=comment_count,
            created_at=created_at,
            updated_at=created_at,
        )
        session.add(post)
        session.flush()
        return post.id


def _create_seeded_post(
    db_session_manager: DatabaseSessionManager,
    *,
    cat_id: UUID,
    user_id: UUID,
    created_at: datetime,
    description: str,
    is_public: bool = True,
) -> UUID:
    with db_session_manager.session_scope() as session:
        post = schema.Post(
            cat_id=cat_id,
            user_id=user_id,
            photo_url=f"https://example.com/{uuid4().hex}.jpg",
            thumb_url=f"https://example.com/{uuid4().hex}.jpg",
            description=description,
            location=WKTElement("POINT(69.25 41.3)", srid=4326),
            status=CatStatus.UNKNOWN,
            is_public=is_public,
            like_count=0,
            comment_count=0,
            created_at=created_at,
            updated_at=created_at,
        )
        session.add(post)
        session.flush()
        return post.id


def test_authenticated_post_creation_with_existing_cat_and_image_upload(
    client: TestClient,
    posts_runtime,
) -> None:
    user, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="create-post@example.com",
    )
    cat = _create_cat(
        posts_runtime.db_session_manager,
        creator_id=user.id,
        name="Existing Cat",
    )

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        data={
            "cat_id": str(cat.id),
            "description": "Saw this kitty near the market",
            "status": "healthy",
            "latitude": "41.3",
            "longitude": "69.25",
            "is_public": "true",
        },
        files={
            "photo": ("observation.jpg", _jpeg_bytes(), "image/jpeg"),
        },
    )

    assert response.status_code == 201
    payload = response.json()["data"]
    assert payload["cat"]["id"] == str(cat.id)
    assert payload["author"]["id"] == str(user.id)
    assert payload["photo_url"].startswith("https://storage.example/posts/original/")
    assert payload["thumb_url"].startswith("https://storage.example/posts/thumbs/")
    assert payload["description"] == "Saw this kitty near the market"
    assert payload["location"]["latitude"] == pytest.approx(41.3)
    assert payload["location"]["longitude"] == pytest.approx(69.25)
    assert payload["like_count"] == 0
    assert payload["comment_count"] == 0
    assert payload["is_liked_by_me"] is False
    assert "user_id" not in payload
    assert "cat_id" not in payload
    assert "deleted_at" not in payload
    assert payload["is_public"] is True

    with posts_runtime.db_session_manager.session_scope() as session:
        stored_post = session.scalar(select(schema.Post).where(schema.Post.cat_id == cat.id))
        stored_cat = session.get(schema.Cat, cat.id)
        assert stored_post is not None
        assert stored_post.photo_url == payload["photo_url"]
        assert stored_cat is not None
        assert stored_cat.total_observations == 1
        assert stored_cat.total_contributors == 1
        assert stored_cat.first_seen_at is not None
        assert stored_cat.last_seen_at is not None

    assert len(posts_runtime.fake_storage.objects) == 2


def test_multiple_post_photos_are_uploaded_and_persisted(
    client: TestClient,
    posts_runtime,
) -> None:
    user, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="multiple-photo-post@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=user.id)

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        data={"cat_id": str(cat.id), "description": "Two photos"},
        files=[
            ("photos", ("first cat.jpg", _jpeg_bytes(), "image/jpeg")),
            ("photos", ("второй кот.jpg", _jpeg_bytes((0, 255, 0)), "image/jpeg")),
        ],
    )

    assert response.status_code == 201
    assert len(response.json()["data"]["photo_urls"]) == 2
    assert len(posts_runtime.fake_storage.objects) == 4


def test_more_than_five_post_photos_are_rejected_before_storage(
    client: TestClient,
    posts_runtime,
) -> None:
    user, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="too-many-photo-post@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=user.id)

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        data={"cat_id": str(cat.id), "description": "Too many photos"},
        files=[("photos", (f"cat-{index}.jpg", _jpeg_bytes(), "image/jpeg")) for index in range(6)],
    )

    assert response.status_code == 400
    assert response.json()["error"]["code"] == "INVALID_PAYLOAD"
    assert posts_runtime.fake_storage.objects == {}


def test_create_post_with_new_cat_workflow(client: TestClient, posts_runtime) -> None:
    user, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="new-cat-post@example.com",
    )

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        **_with_photo(
            {
                "new_cat": {
                    "name": "New Cat",
                    "status": "needs_help",
                    "canonical_location": {"latitude": 41.31, "longitude": 69.26},
                },
                "description": "New cat found near the park",
                "location": {"latitude": 41.31, "longitude": 69.26},
                "is_public": False,
            }
        ),
    )

    assert response.status_code == 201
    payload = response.json()["data"]
    assert payload["description"] == "New cat found near the park"
    assert payload["thumb_url"].startswith("https://storage.example/posts/thumbs/")
    assert payload["is_liked_by_me"] is False

    with posts_runtime.db_session_manager.session_scope() as session:
        stored_cat = session.scalar(select(schema.Cat).where(schema.Cat.name == "New Cat"))
        stored_post = session.scalar(
            select(schema.Post).where(schema.Post.description == "New cat found near the park")
        )
        assert stored_cat is not None
        assert stored_cat.created_by == user.id
        assert stored_post is not None
        assert stored_post.cat_id == stored_cat.id


def _stored_cat_point(posts_runtime, cat_id: UUID) -> tuple[float, float] | None:
    with posts_runtime.db_session_manager.session_scope() as session:
        row = session.execute(
            select(
                func.ST_Y(schema.Cat.canonical_location),
                func.ST_X(schema.Cat.canonical_location),
            ).where(schema.Cat.id == cat_id)
        ).one()
        if row[0] is None:
            return None
        return float(row[0]), float(row[1])


def _map_cat_ids(client: TestClient, *, kind: str | None, bbox: str) -> set[str]:
    params: dict[str, object] = {"filter": "recently_added", "bbox": bbox, "limit": 100}
    if kind is not None:
        params["kind"] = kind
    response = client.get("/api/v1/cats", params=params)
    assert response.status_code == 200
    return {item["id"] for item in response.json()["data"]["items"]}


@pytest.mark.parametrize("kind", ["needs_help", "observation"])
@pytest.mark.parametrize("cat_name", ["QA Help Named", None])
def test_needs_help_multipart_creation_is_discoverable_on_map(
    client: TestClient,
    posts_runtime,
    cat_name: str | None,
    kind: str,
) -> None:
    """AUTH-205: the mobile client sends new_cat with only a name plus a
    top-level location; the created cat must still be map-eligible."""
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email=f"help-map-{kind}-{'named' if cat_name else 'unnamed'}@example.com",
    )
    latitude, longitude = 41.31116078338159, 69.27969999999999
    data: dict[str, str] = {
        "kind": kind,
        "is_public": "true",
        "description": "Injured paw, needs a vet",
        "location": json.dumps({"latitude": latitude, "longitude": longitude}),
    }
    if cat_name is not None:
        data["new_cat"] = json.dumps({"name": cat_name})

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        data=data,
        files=[("photos", ("help.jpg", _jpeg_bytes(), "image/jpeg"))],
    )

    assert response.status_code == 201, response.text
    payload = response.json()["data"]
    cat_id = payload["cat"]["id"]
    assert payload["cat"].get("name") == cat_name
    assert payload["location"]["latitude"] == pytest.approx(latitude)
    assert payload["location"]["longitude"] == pytest.approx(longitude)

    stored = _stored_cat_point(posts_runtime, UUID(cat_id))
    assert stored is not None
    assert stored[0] == pytest.approx(latitude, abs=1e-9)
    assert stored[1] == pytest.approx(longitude, abs=1e-9)

    bbox = "69.26,41.30,69.30,41.33"
    other_kind = "observation" if kind == "needs_help" else "needs_help"
    assert cat_id in _map_cat_ids(client, kind=kind, bbox=bbox)
    assert cat_id in _map_cat_ids(client, kind=None, bbox=bbox)
    assert cat_id not in _map_cat_ids(client, kind=other_kind, bbox=bbox)
    assert cat_id not in _map_cat_ids(client, kind=kind, bbox="69.0,41.0,69.1,41.1")

    with posts_runtime.db_session_manager.session_scope() as session:
        post_count = session.scalar(
            select(func.count()).select_from(schema.Post).where(schema.Post.cat_id == UUID(cat_id))
        )
    assert post_count == 1


def test_named_new_cat_keeps_explicit_canonical_location(
    client: TestClient,
    posts_runtime,
) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="explicit-canonical@example.com",
    )

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        **_with_photo(
            {
                "new_cat": {
                    "name": "Explicit",
                    "canonical_location": {"latitude": 41.2, "longitude": 69.1},
                },
                "location": {"latitude": 41.31, "longitude": 69.26},
            }
        ),
    )

    assert response.status_code == 201, response.text
    stored = _stored_cat_point(posts_runtime, UUID(response.json()["data"]["cat"]["id"]))
    assert stored == (pytest.approx(41.2), pytest.approx(69.1))


def test_named_new_cat_without_any_location_stays_unlocated(
    client: TestClient,
    posts_runtime,
) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="no-location-named@example.com",
    )

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        **_with_photo(
            {
                "new_cat": {"name": "Nowhere"},
            }
        ),
    )

    assert response.status_code == 201, response.text
    assert _stored_cat_point(posts_runtime, UUID(response.json()["data"]["cat"]["id"])) is None


def test_create_observation_without_cat_creates_unknown_cat(
    client: TestClient,
    posts_runtime,
) -> None:
    user, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="automatic-cat-post@example.com",
    )

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        **_with_photo(
            {
                "description": "Observation without cat matching",
                "location": {"latitude": 41.32, "longitude": 69.27},
            }
        ),
    )

    assert response.status_code == 201
    payload = response.json()["data"]
    assert payload["cat"]["status"] == "unknown"
    cat_id = UUID(payload["cat"]["id"])

    with posts_runtime.db_session_manager.session_scope() as session:
        stored_cat = session.get(schema.Cat, cat_id)
        stored_post = session.scalar(
            select(schema.Post).where(schema.Post.description == "Observation without cat matching")
        )
        assert stored_cat is not None
        assert stored_cat.name is None
        assert stored_cat.created_by == user.id
        assert stored_post is not None
        assert stored_post.cat_id == cat_id


def test_unauthorized_creation(client: TestClient) -> None:
    response = client.post("/api/v1/posts", json={"photo_url": "https://example.com/photo.jpg"})
    assert response.status_code == 401
    assert response.json()["error"]["code"] == "UNAUTHORIZED"


def test_required_image_behavior(client: TestClient, posts_runtime) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="required-image@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=None)

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        files=[
            ("cat_id", (None, str(cat.id))),
            ("description", (None, "No photo")),
            ("latitude", (None, "41.3")),
            ("longitude", (None, "69.25")),
        ],
    )
    assert response.status_code == 400
    assert response.json()["error"]["code"] == "INVALID_PAYLOAD"


@pytest.mark.parametrize(
    "filename, content_type, content, expected_code",
    [
        ("observation.jpg", "text/plain", _jpeg_bytes(), "INVALID_IMAGE"),
        ("observation.jpg", "image/jpeg", b"not-an-image", "INVALID_IMAGE"),
    ],
)
def test_invalid_image_inputs(
    client: TestClient,
    posts_runtime,
    filename: str,
    content_type: str,
    content: bytes,
    expected_code: str,
) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="invalid-image@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=None)

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        data={
            "cat_id": str(cat.id),
            "description": "Invalid image",
            "latitude": "41.3",
            "longitude": "69.25",
        },
        files={"photo": (filename, content, content_type)},
    )
    assert response.status_code == 422
    assert response.json()["error"]["code"] == expected_code


def test_invalid_description_and_coordinates(client: TestClient, posts_runtime) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="invalid-fields@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=None)

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        **_with_photo(
            {
                "cat_id": str(cat.id),
                "description": "x" * 2001,
                "location": {"latitude": 200, "longitude": 69.25},
            }
        ),
    )
    assert response.status_code == 422


def test_post_detail_retrieval_and_private_field_boundary(
    client: TestClient,
    posts_runtime,
) -> None:
    author, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="detail-post@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=author.id)
    post_id = _create_seeded_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=author.id,
        created_at=datetime.now(UTC) - timedelta(minutes=2),
        description="Seeded observation",
    )

    response = client.get(f"/api/v1/posts/{post_id}")
    assert response.status_code == 200
    payload = response.json()["data"]
    assert payload["id"] == str(post_id)
    assert payload["cat"]["id"] == str(cat.id)
    assert payload["cat"]["name"] == cat.name
    assert payload["author"]["id"] == str(author.id)
    assert payload["author"]["name"] == author.name
    assert payload["photo_url"].startswith("https://example.com/")
    assert payload["thumb_url"].startswith("https://example.com/")
    assert payload["description"] == "Seeded observation"
    assert payload["created_at"] is not None
    assert payload["like_count"] == 0
    assert payload["comment_count"] == 0
    assert payload["is_liked_by_me"] is False
    assert "user_id" not in payload
    assert "cat_id" not in payload
    assert "deleted_at" not in payload
    assert payload["is_public"] is True


def test_cat_association_validation(
    client: TestClient,
    posts_runtime,
) -> None:
    user, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="cat-association@example.com",
    )

    missing_cat_id = uuid4()
    deleted_cat = _create_cat(
        posts_runtime.db_session_manager,
        creator_id=user.id,
        deleted_at=datetime.now(UTC),
    )
    inactive_cat = _create_cat(
        posts_runtime.db_session_manager,
        creator_id=user.id,
        is_active=False,
    )
    merged_target_cat = _create_cat(
        posts_runtime.db_session_manager,
        creator_id=user.id,
        name="Merge Target",
    )
    merged_cat = _create_cat(
        posts_runtime.db_session_manager,
        creator_id=user.id,
        merged_into=merged_target_cat.id,
    )

    for cat_id in (missing_cat_id, deleted_cat.id, inactive_cat.id, merged_cat.id):
        response = client.post(
            "/api/v1/posts",
            headers={"Authorization": f"Bearer {token}"},
            **_with_photo(
                {
                    "cat_id": str(cat_id),
                    "description": "Association check",
                    "location": {"latitude": 41.3, "longitude": 69.25},
                }
            ),
        )
        assert response.status_code == 404
        assert response.json()["error"]["code"] == "CAT_NOT_FOUND"


def test_private_post_visibility_and_soft_delete_behavior(
    client: TestClient,
    posts_runtime,
) -> None:
    author, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="private-post@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=author.id)

    create_response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        **_with_photo(
            {
                "cat_id": str(cat.id),
                "description": "Private observation",
                "location": {"latitude": 41.31, "longitude": 69.26},
                "is_public": False,
            }
        ),
    )
    assert create_response.status_code == 201
    post_id = UUID(create_response.json()["data"]["id"])

    anonymous_response = client.get(f"/api/v1/posts/{post_id}")
    assert anonymous_response.status_code == 404

    author_response = client.get(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert author_response.status_code == 200

    user_posts_response = client.get(
        f"/api/v1/users/{author.id}/posts",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert user_posts_response.status_code == 200
    assert len(user_posts_response.json()["data"]["items"]) == 1

    delete_response = client.delete(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert delete_response.status_code == 204

    repeat_delete_response = client.delete(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert repeat_delete_response.status_code == 204

    deleted_detail_response = client.get(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert deleted_detail_response.status_code == 404

    edit_deleted_response = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {token}"},
        json={"description": "Cannot revive a deleted observation"},
    )
    assert edit_deleted_response.status_code == 404


def test_listing_by_cat_and_author_paginates_stably(
    client: TestClient,
    posts_runtime,
) -> None:
    author, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="pagination@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=author.id)
    older = _create_seeded_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=author.id,
        created_at=datetime.now(UTC) - timedelta(minutes=5),
        description="Older observation",
    )
    newer = _create_seeded_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=author.id,
        created_at=datetime.now(UTC) - timedelta(minutes=1),
        description="Newer observation",
    )

    user_page = client.get(
        f"/api/v1/users/{author.id}/posts",
        params={"limit": 1, "sort": "latest"},
        headers={"Authorization": f"Bearer {token}"},
    )
    assert user_page.status_code == 200
    user_page_payload = user_page.json()["data"]
    assert len(user_page_payload["items"]) == 1
    assert user_page_payload["items"][0]["id"] == str(newer)
    assert user_page_payload["next_cursor"] is not None

    next_page = client.get(
        f"/api/v1/users/{author.id}/posts",
        params={"limit": 1, "sort": "latest", "cursor": user_page_payload["next_cursor"]},
        headers={"Authorization": f"Bearer {token}"},
    )
    assert next_page.status_code == 200
    assert next_page.json()["data"]["items"][0]["id"] == str(older)

    cat_page = client.get(
        f"/api/v1/cats/{cat.id}/posts",
        params={"limit": 2, "sort": "oldest"},
    )
    assert cat_page.status_code == 200
    cat_items = cat_page.json()["data"]["items"]
    assert [item["id"] for item in cat_items] == [str(older), str(newer)]


def test_cleanup_and_rollback_on_database_failure_after_upload(
    client: TestClient,
    posts_runtime,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    user, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="rollback@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=user.id)

    def fail_after_insert(self, cat_id: UUID):
        raise RuntimeError("database failure after upload")

    monkeypatch.setattr(
        SqlAlchemyPostRepository,
        "recalculate_cat_stats",
        fail_after_insert,
    )

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        data={
            "cat_id": str(cat.id),
            "description": "Will roll back",
            "latitude": "41.3",
            "longitude": "69.25",
        },
        files={
            "photo": ("rollback.jpg", _jpeg_bytes(), "image/jpeg"),
        },
    )
    assert response.status_code == 500
    assert response.json()["error"]["code"] == "INTERNAL_SERVER_ERROR"
    assert len(posts_runtime.fake_storage.deleted_keys) == 2
    assert posts_runtime.fake_storage.objects == {}

    with posts_runtime.db_session_manager.session_scope() as session:
        post_count = session.scalar(select(schema.Post).where(schema.Post.cat_id == cat.id))
        stored_cat = session.get(schema.Cat, cat.id)
        assert post_count is None
        assert stored_cat is not None
        assert stored_cat.total_observations == 0


def test_owner_can_edit_post_and_moderator_can_read_history(
    client: TestClient,
    posts_runtime,
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-editor@example.com",
    )
    other, other_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="other-editor@example.com",
    )
    _, moderator_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-history-moderator@example.com",
        is_moderator=True,
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=owner.id)
    post_id = _create_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=owner.id,
        description="Original observation",
    )

    unauthenticated = client.patch(f"/api/v1/posts/{post_id}", json={"description": "No"})
    assert unauthenticated.status_code == 401

    forbidden = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {other_token}"},
        json={"description": "Trying an IDOR edit"},
    )
    assert forbidden.status_code == 403

    forbidden_upload = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {other_token}"},
        files=[("photos", ("idor.jpg", _jpeg_bytes(), "image/jpeg"))],
    )
    assert forbidden_upload.status_code == 403
    assert posts_runtime.fake_storage.objects == {}

    arbitrary_media = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"photo_url": "https://storage.example/posts/someone-elses-photo.jpg"},
    )
    assert arbitrary_media.status_code == 422

    liked = client.post(
        f"/api/v1/posts/{post_id}/likes",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert liked.status_code == 200
    before_edit = client.get(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert before_edit.status_code == 200
    assert before_edit.json()["data"]["is_edited"] is False

    edited = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "description": "Updated observation",
            "status": "healthy",
            "location": {"latitude": 41.31, "longitude": 69.26},
            "is_public": False,
        },
    )
    assert edited.status_code == 200, edited.text
    payload = edited.json()["data"]
    assert payload["description"] == "Updated observation"
    assert payload["status"] == "healthy"
    assert payload["location"] == {
        "latitude": pytest.approx(41.31),
        "longitude": pytest.approx(69.26),
    }
    assert payload["is_public"] is False
    assert payload["is_edited"] is True
    assert payload["updated_at"] is not None

    normal_history = client.get(
        f"/api/v1/moderation/posts/{post_id}/history",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert normal_history.status_code == 403

    moderator_history = client.get(
        f"/api/v1/moderation/posts/{post_id}/history",
        headers={"Authorization": f"Bearer {moderator_token}"},
    )
    assert moderator_history.status_code == 200, moderator_history.text
    history = moderator_history.json()["data"]
    assert len(history) == 1
    assert history[0]["action"] == "edited"
    assert history[0]["actor_id"] == str(owner.id)
    assert history[0]["before"]["description"] == "Original observation"
    assert history[0]["after"]["description"] == "Updated observation"
    assert history[0]["before"]["status"] == "unknown"
    assert history[0]["after"]["status"] == "healthy"
    assert history[0]["before"]["is_public"] is True
    assert history[0]["after"]["is_public"] is False


def test_post_edit_and_history_write_are_atomic(
    client: TestClient,
    posts_runtime,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-atomic-history@example.com",
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=owner.id)
    post_id = _create_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=owner.id,
        description="Original atomic version",
    )

    def fail_history_write(*args, **kwargs) -> None:
        raise RuntimeError("simulated history failure")

    monkeypatch.setattr(SqlAlchemyPostRepository, "add_history", fail_history_write)

    response = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"description": "Must be rolled back"},
    )
    assert response.status_code == 500

    with posts_runtime.db_session_manager.session_scope() as session:
        stored = session.get(schema.Post, post_id)
        assert stored is not None
        assert stored.description == "Original atomic version"
        assert (
            session.scalars(
                select(schema.PostHistory).where(schema.PostHistory.post_id == post_id)
            ).all()
            == []
        )


def test_post_edit_history_is_chronological_and_ignores_noop_updates(
    client: TestClient,
    posts_runtime,
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-history-owner@example.com",
    )
    _, moderator_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-history-reader@example.com",
        is_moderator=True,
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=owner.id)
    post_id = _create_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=owner.id,
        description="First version",
    )

    noop = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"description": "First version"},
    )
    assert noop.status_code == 200

    for description in ("Second version", "Third version"):
        response = client.patch(
            f"/api/v1/posts/{post_id}",
            headers={"Authorization": f"Bearer {owner_token}"},
            json={"description": description},
        )
        assert response.status_code == 200

    history = client.get(
        f"/api/v1/moderation/posts/{post_id}/history",
        headers={"Authorization": f"Bearer {moderator_token}"},
    ).json()["data"]
    assert len(history) == 2
    assert history[0]["before"]["description"] == "Second version"
    assert history[0]["after"]["description"] == "Third version"
    assert history[1]["before"]["description"] == "First version"
    assert history[1]["after"]["description"] == "Second version"


def test_owner_can_replace_post_photos_and_history_preserves_versions(
    client: TestClient,
    posts_runtime,
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-photo-editor@example.com",
    )
    _, moderator_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-photo-history@example.com",
        is_moderator=True,
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=owner.id)
    post_id = _create_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=owner.id,
        photo_url="https://example.com/original.jpg",
        thumb_url="https://example.com/original-thumb.jpg",
    )

    updated = client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
        files=[
            ("photos", ("replacement-one.jpg", _jpeg_bytes(), "image/jpeg")),
            ("photos", ("replacement-two.jpg", _jpeg_bytes((0, 255, 0)), "image/jpeg")),
        ],
    )
    assert updated.status_code == 200, updated.text
    payload = updated.json()["data"]
    assert len(payload["photo_urls"]) == 2
    assert all(url.startswith("https://storage.example/posts/") for url in payload["photo_urls"])

    history = client.get(
        f"/api/v1/moderation/posts/{post_id}/history",
        headers={"Authorization": f"Bearer {moderator_token}"},
    ).json()["data"]
    assert history[0]["before"]["photo_urls"] == ["https://example.com/original.jpg"]
    assert history[0]["after"]["photo_urls"] == payload["photo_urls"]


def test_owner_can_replace_lost_pet_photos_without_partial_update_on_failure(
    client: TestClient,
    posts_runtime,
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="lost-pet-photo-editor@example.com",
    )
    with posts_runtime.db_session_manager.session_scope() as session:
        pet = schema.LostPet(
            user_id=owner.id,
            pet_name="Photo Mittens",
            owner_phone_number="+998 90 123 4567",
            owner_phone_publication_consent=True,
            last_seen_location=WKTElement("POINT(69.25 41.3)", srid=4326),
            is_public=True,
            is_resolved=False,
        )
        pet.photos = [schema.LostPetPhoto(photo_url="https://example.com/old.jpg")]
        session.add(pet)
        session.flush()
        pet_id = pet.id

    headers = {"Authorization": f"Bearer {owner_token}"}
    path = f"/api/v1/lost-pets/{pet_id}"
    replaced = client.patch(
        path,
        headers=headers,
        files=[("photos", ("new.jpg", _jpeg_bytes(), "image/jpeg"))],
    )
    assert replaced.status_code == 200, replaced.text
    replacement_urls = replaced.json()["data"]["photo_urls"]
    assert len(replacement_urls) == 1
    assert replacement_urls[0].startswith("https://storage.example/lost-pets/")

    invalid = client.patch(
        path,
        headers=headers,
        files=[("photos", ("invalid.jpg", b"not-an-image", "image/jpeg"))],
    )
    assert invalid.status_code == 422
    assert invalid.json()["error"]["code"] == "INVALID_IMAGE"

    with posts_runtime.db_session_manager.session_scope() as session:
        stored = session.get(schema.LostPet, pet_id)
        assert [photo.photo_url for photo in stored.photos] == replacement_urls
        assert stored.pet_name == "Photo Mittens"


def test_adoption_create_needs_contact_phone_but_no_publication_checkbox(
    client: TestClient,
    posts_runtime,
) -> None:
    owner, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="adoption-create-owner@example.com",
    )
    headers = {"Authorization": f"Bearer {token}"}
    files = [("photos", ("pet.jpg", _jpeg_bytes(), "image/jpeg"))]
    no_phone = client.post(
        "/api/v1/adoption-posts",
        headers=headers,
        data={"pet_name": "Mittens"},
        files=files,
    )
    assert no_phone.status_code == 403
    assert no_phone.json()["error"]["code"] == "PHONE_NUMBER_REQUIRED"
    with posts_runtime.db_session_manager.session_scope() as session:
        session.get(schema.User, owner.id).phone_number = "+998 90 123 45 67"
    created = client.post(
        "/api/v1/adoption-posts",
        headers=headers,
        data={"pet_name": "Mittens"},
        files=files,
    )
    assert created.status_code == 201, created.text
    assert created.json()["data"]["is_resolved"] is False


def test_owner_can_replace_adoption_photos_without_partial_update_on_failure(
    client: TestClient,
    posts_runtime,
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="adoption-photo-editor@example.com",
    )
    with posts_runtime.db_session_manager.session_scope() as session:
        post = schema.AdoptionPost(
            user_id=owner.id,
            pet_name="Photo Mittens",
            owner_phone_number="+998 90 123 4567",
            owner_phone_publication_consent=True,
            is_public=True,
            is_resolved=False,
        )
        post.photos = [schema.AdoptionPostPhoto(photo_url="https://example.com/old.jpg")]
        session.add(post)
        session.flush()
        post_id = post.id

    headers = {"Authorization": f"Bearer {owner_token}"}
    path = f"/api/v1/adoption-posts/{post_id}"
    replaced = client.patch(
        path,
        headers=headers,
        files=[("photos", ("new.jpg", _jpeg_bytes(), "image/jpeg"))],
    )
    assert replaced.status_code == 200, replaced.text
    replacement_urls = replaced.json()["data"]["photo_urls"]
    assert len(replacement_urls) == 1
    assert replacement_urls[0].startswith("https://storage.example/adoption/")

    invalid = client.patch(
        path,
        headers=headers,
        files=[("photos", ("invalid.jpg", b"not-an-image", "image/jpeg"))],
    )
    assert invalid.status_code == 422
    assert invalid.json()["error"]["code"] == "INVALID_IMAGE"
    with posts_runtime.db_session_manager.session_scope() as session:
        stored = session.get(schema.AdoptionPost, post_id)
        assert [photo.photo_url for photo in stored.photos] == replacement_urls
        assert stored.pet_name == "Photo Mittens"


def test_post_delete_authorization_and_moderator_audit(
    client: TestClient,
    posts_runtime,
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-delete-owner@example.com",
    )
    _, other_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-delete-other@example.com",
    )
    moderator, moderator_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="post-delete-moderator@example.com",
        is_moderator=True,
    )
    cat = _create_cat(posts_runtime.db_session_manager, creator_id=owner.id)
    own_post_id = _create_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=owner.id,
    )
    other_post_id = _create_post(
        posts_runtime.db_session_manager,
        cat_id=cat.id,
        user_id=owner.id,
        description="For moderator deletion",
    )

    assert client.delete(f"/api/v1/posts/{own_post_id}").status_code == 401
    assert (
        client.delete(
            f"/api/v1/posts/{own_post_id}",
            headers={"Authorization": f"Bearer {other_token}"},
        ).status_code
        == 403
    )
    assert (
        client.delete(
            f"/api/v1/posts/{own_post_id}",
            headers={"Authorization": f"Bearer {owner_token}"},
        ).status_code
        == 204
    )
    assert (
        client.delete(
            f"/api/v1/moderation/posts/{other_post_id}",
            headers={"Authorization": f"Bearer {moderator_token}"},
        ).status_code
        == 204
    )

    history = client.get(
        f"/api/v1/moderation/posts/{other_post_id}/history",
        headers={"Authorization": f"Bearer {moderator_token}"},
    ).json()["data"]
    assert len(history) == 1
    assert history[0]["action"] == "deleted"
    assert history[0]["actor_id"] == str(moderator.id)

    with posts_runtime.db_session_manager.session_scope() as session:
        post = session.get(schema.Post, other_post_id)
        assert post is not None and post.deleted_at is not None


# --- DEV-GAP-01: a location added while editing locates the cat ----------------

_HELP_BBOX = "69.26,41.30,69.30,41.33"
_A = (41.311, 69.2797)
_B = (41.321, 69.2897)


def _create_post_api(
    client: TestClient,
    token: str,
    *,
    kind: str = "observation",
    location: tuple[float, float] | None = None,
    cat_name: str | None = None,
    cat_id: UUID | None = None,
) -> dict:
    data: dict[str, str] = {"kind": kind, "is_public": "true"}
    if kind == "needs_help":
        data["description"] = "Needs a vet"
    if location is not None:
        data["location"] = json.dumps({"latitude": location[0], "longitude": location[1]})
    if cat_name is not None:
        data["new_cat"] = json.dumps({"name": cat_name})
    if cat_id is not None:
        data["cat_id"] = str(cat_id)
    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        data=data,
        files=[("photos", ("edit.jpg", _jpeg_bytes(), "image/jpeg"))],
    )
    assert response.status_code == 201, response.text
    return response.json()["data"]


def _edit_post_api(client: TestClient, token: str, post_id: str, body: dict):
    return client.patch(
        f"/api/v1/posts/{post_id}",
        headers={"Authorization": f"Bearer {token}"},
        json=body,
    )


def _to_help(location: tuple[float, float] | None) -> dict:
    return {
        "kind": "needs_help",
        "description": "Needs a vet",
        "location": (
            None if location is None else {"latitude": location[0], "longitude": location[1]}
        ),
    }


def _counts(posts_runtime, cat_id: UUID) -> tuple[int, int]:
    with posts_runtime.db_session_manager.session_scope() as session:
        posts = session.scalar(
            select(func.count()).select_from(schema.Post).where(schema.Post.cat_id == cat_id)
        )
        history = session.scalar(
            select(func.count())
            .select_from(schema.PostHistory)
            .join(schema.Post, schema.Post.id == schema.PostHistory.post_id)
            .where(schema.Post.cat_id == cat_id)
        )
    return int(posts), int(history)


@pytest.mark.parametrize("cat_name", ["Edited Named", None])
def test_edit_into_needs_help_with_new_location_reaches_map(
    client: TestClient, posts_runtime, cat_name: str | None
) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email=f"edit-help-{'named' if cat_name else 'unnamed'}@example.com",
    )
    created = _create_post_api(client, token, cat_name=cat_name)
    cat_id = UUID(created["cat"]["id"])
    assert _stored_cat_point(posts_runtime, cat_id) is None
    assert str(cat_id) not in _map_cat_ids(client, kind=None, bbox=_HELP_BBOX)

    edited = _edit_post_api(client, token, created["id"], _to_help(_A))

    assert edited.status_code == 200, edited.text
    assert edited.json()["data"]["kind"] == "needs_help"
    assert _stored_cat_point(posts_runtime, cat_id) == (pytest.approx(_A[0]), pytest.approx(_A[1]))
    assert str(cat_id) in _map_cat_ids(client, kind="needs_help", bbox=_HELP_BBOX)
    assert str(cat_id) not in _map_cat_ids(client, kind="observation", bbox=_HELP_BBOX)
    # One post, exactly one audited edit, no extra observation.
    assert _counts(posts_runtime, cat_id) == (1, 1)


def test_edit_adding_location_to_ordinary_post_locates_cat(
    client: TestClient, posts_runtime
) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager, posts_runtime.token_service, email="edit-obs@example.com"
    )
    created = _create_post_api(client, token)
    cat_id = UUID(created["cat"]["id"])

    edited = _edit_post_api(
        client, token, created["id"], {"location": {"latitude": _A[0], "longitude": _A[1]}}
    )

    assert edited.status_code == 200, edited.text
    assert edited.json()["data"]["kind"] == "observation"
    assert str(cat_id) in _map_cat_ids(client, kind="observation", bbox=_HELP_BBOX)


def test_edit_never_moves_a_located_cat(client: TestClient, posts_runtime) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager, posts_runtime.token_service, email="edit-move@example.com"
    )
    created = _create_post_api(client, token, location=_A, cat_name="Located")
    cat_id = UUID(created["cat"]["id"])

    edited = _edit_post_api(client, token, created["id"], _to_help(_B))

    assert edited.status_code == 200, edited.text
    assert edited.json()["data"]["location"]["latitude"] == pytest.approx(_B[0])
    assert _stored_cat_point(posts_runtime, cat_id) == (pytest.approx(_A[0]), pytest.approx(_A[1]))


def test_edit_does_not_locate_an_existing_cat_it_did_not_create(
    client: TestClient, posts_runtime
) -> None:
    owner, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager, posts_runtime.token_service, email="cat-owner@example.com"
    )
    _, other_token = _create_user_with_token(
        posts_runtime.db_session_manager, posts_runtime.token_service, email="cat-guest@example.com"
    )
    own_cat = _create_cat(posts_runtime.db_session_manager, creator_id=owner.id)
    others_cat = _create_cat(posts_runtime.db_session_manager, creator_id=owner.id, name="Shared")

    # The owner's own later post on a cat created separately (POST /cats).
    own_post = _create_post_api(client, owner_token, cat_id=own_cat.id)
    # Another user's post referencing the owner's cat.
    other_post = _create_post_api(client, other_token, cat_id=others_cat.id)

    for token, post in ((owner_token, own_post), (other_token, other_post)):
        edited = _edit_post_api(client, token, post["id"], _to_help(_A))
        assert edited.status_code == 200, edited.text

    assert _stored_cat_point(posts_runtime, own_cat.id) is None
    assert _stored_cat_point(posts_runtime, others_cat.id) is None


def test_location_removed_then_added_keeps_first_cat_location(
    client: TestClient, posts_runtime
) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="edit-remove-add@example.com",
    )
    created = _create_post_api(client, token)
    cat_id = UUID(created["cat"]["id"])
    post_id = created["id"]

    assert _edit_post_api(client, token, post_id, _to_help(_A)).status_code == 200
    removed = _edit_post_api(client, token, post_id, {"kind": "observation", "location": None})
    assert removed.status_code == 200, removed.text
    assert removed.json()["data"].get("location") is None
    assert _stored_cat_point(posts_runtime, cat_id) == (pytest.approx(_A[0]), pytest.approx(_A[1]))

    assert _edit_post_api(client, token, post_id, _to_help(_B)).status_code == 200
    assert _stored_cat_point(posts_runtime, cat_id) == (pytest.approx(_A[0]), pytest.approx(_A[1]))
    assert _counts(posts_runtime, cat_id) == (1, 3)

    # Created with a point, removed, then a different point: cat never moves.
    located = _create_post_api(client, token, location=_A)
    located_cat = UUID(located["cat"]["id"])
    assert _edit_post_api(client, token, located["id"], {"location": None}).status_code == 200
    assert _edit_post_api(client, token, located["id"], _to_help(_B)).status_code == 200
    assert _stored_cat_point(posts_runtime, located_cat) == (
        pytest.approx(_A[0]),
        pytest.approx(_A[1]),
    )


def test_unrelated_field_edit_does_not_locate_cat(client: TestClient, posts_runtime) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="edit-unrelated@example.com",
    )
    created = _create_post_api(client, token, location=_A, cat_name="Legacy")
    cat_id = UUID(created["cat"]["id"])
    # A record left unlocated by the pre-AUTH-205 creation bug.
    with posts_runtime.db_session_manager.session_scope() as session:
        session.get(schema.Cat, cat_id).canonical_location = None

    edited = _edit_post_api(client, token, created["id"], {"description": "Better details"})

    assert edited.status_code == 200, edited.text
    assert _stored_cat_point(posts_runtime, cat_id) is None


def test_unauthorized_edit_changes_nothing(client: TestClient, posts_runtime) -> None:
    _, owner_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="edit-owner@example.com",
    )
    _, other_token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="edit-intruder@example.com",
    )
    created = _create_post_api(client, owner_token)
    cat_id = UUID(created["cat"]["id"])

    forbidden = _edit_post_api(client, other_token, created["id"], _to_help(_A))
    anonymous = client.patch(f"/api/v1/posts/{created['id']}", json=_to_help(_A))

    assert forbidden.status_code == 403
    assert anonymous.status_code == 401
    assert _stored_cat_point(posts_runtime, cat_id) is None
    assert _counts(posts_runtime, cat_id) == (1, 0)


def test_edit_failure_rolls_back_post_and_cat_location(
    client: TestClient, posts_runtime, monkeypatch: pytest.MonkeyPatch
) -> None:
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="edit-rollback@example.com",
    )
    created = _create_post_api(client, token, cat_name="Rollback")
    cat_id = UUID(created["cat"]["id"])

    def failing_history(self, **kwargs):
        raise RuntimeError("history write failed")

    monkeypatch.setattr(SqlAlchemyPostRepository, "add_history", failing_history)
    failed = _edit_post_api(client, token, created["id"], _to_help(_A))
    monkeypatch.undo()

    assert failed.status_code == 500
    assert _stored_cat_point(posts_runtime, cat_id) is None
    with posts_runtime.db_session_manager.session_scope() as session:
        post = session.get(schema.Post, UUID(created["id"]))
        assert post.location is None
        assert post.kind == schema.PostKind.OBSERVATION
    assert _counts(posts_runtime, cat_id) == (1, 0)


@pytest.mark.parametrize(
    "photo_url",
    [
        # Another user's photo on our own storage: the AZ-01 case.
        "https://storage.example/posts/original/someone-elses-photo.jpg",
        "https://tracker.example/pixel.jpg",
    ],
)
@pytest.mark.parametrize("multipart", [False, True])
def test_post_creation_refuses_a_photo_url(
    client: TestClient, posts_runtime, photo_url: str, multipart: bool
) -> None:
    """AZ-01: photos arrive only as uploads. A photo_url (JSON, or multipart with or without
    files) let a post point at another user's stored image, which deleting that post or account
    then removed from storage."""
    _, token = _create_user_with_token(
        posts_runtime.db_session_manager,
        posts_runtime.token_service,
        email="external-photo-url@example.com",
    )
    body = {"photo_url": photo_url, "description": "Borrowed photo"}

    response = client.post(
        "/api/v1/posts",
        headers={"Authorization": f"Bearer {token}"},
        **(_with_photo(body) if multipart else {"json": body}),
    )

    assert response.status_code == 422
    error = response.json()["error"]
    assert error["code"] == "VALIDATION_ERROR"
    assert [item["loc"] for item in error["details"]] == [["photo_url"]]
    assert posts_runtime.fake_storage.objects == {}
    with posts_runtime.db_session_manager.session_scope() as session:
        assert (
            session.scalar(select(schema.Post).where(schema.Post.description == "Borrowed photo"))
            is None
        )
