"""Photos of deleted, removed and edited publications leave the public bucket and the CDN
(SEC-04, ADR-0028): trash jobs, the 7-day purge, the reference check, retries, the adapters, and
every deletion path that queues them."""

from __future__ import annotations

import io
import sys
from datetime import UTC, datetime, timedelta
from pathlib import Path
from uuid import UUID

import httpx
import pytest
from botocore.exceptions import ClientError
from geoalchemy2 import WKTElement
from PIL import Image
from sqlalchemy import select

from app.core.config import Settings
from app.core.storage import CachePurgeError, StorageOperationError, TrashCopyError
from app.infrastructure.db.models import schema
from app.infrastructure.storage.deletion_jobs import (
    MediaDeletionProcessor,
    enqueue_media_deletions,
)
from app.infrastructure.storage.media_trash import (
    CloudflareCachePurger,
    R2MediaTrash,
    build_cache_purger,
    build_media_trash,
)

sys.path.insert(0, str(Path(__file__).parent))
from test_blocking import (  # noqa: E402,F401  (pytest fixtures)
    API,
    Person,
    client,
    make_user,
    runtime,
)
from test_users import AvatarObjectStorage  # noqa: E402

MEDIA = "https://media.example"


class FakeR2:
    bucket_name = "mushukistan-media"

    def __init__(self) -> None:
        self.deleted: list[str] = []

    def public_url(self, key: str) -> str:
        return f"{MEDIA}/{key}"

    def delete(self, key: str) -> None:
        self.deleted.append(key)


class FakeTrash:
    def __init__(self, *, failing_copies: int = 0) -> None:
        self.copied: list[str] = []
        self.deleted: list[str] = []
        self.failing_copies = failing_copies

    def copy_in(self, key: str) -> bool:
        if self.failing_copies:
            self.failing_copies -= 1
            raise TrashCopyError("copy failed")
        self.copied.append(key)
        return True

    def delete(self, key: str) -> None:
        self.deleted.append(key)


class FakePurger:
    def __init__(self, *, failures: int = 0) -> None:
        self.purged: list[str] = []
        self.failures = failures

    def purge(self, urls: list[str]) -> None:
        if self.failures:
            self.failures -= 1
            raise CachePurgeError("purge refused")
        self.purged.extend(urls)


def _jobs(manager) -> dict[str, schema.MediaDeletionJob]:
    with manager.session_scope() as session:
        rows = session.scalars(select(schema.MediaDeletionJob)).all()
        session.expunge_all()
        return {row.object_key: row for row in rows}


def _enqueue(manager, keys, *, action="trash", reason="publication_deleted") -> None:
    with manager.session_scope() as session:
        enqueue_media_deletions(session, keys, reason=reason, action=action)


def _later(**delta) -> datetime:
    return datetime.now(UTC) + timedelta(**delta)


# --------------------------------------------------------------------------- the worker


def test_a_trash_job_moves_the_photo_purges_the_cdn_and_deletes_the_copy_a_week_later(
    db_session_manager,
) -> None:
    _enqueue(db_session_manager, ["posts/a.jpg"])
    r2, trash, purger = FakeR2(), FakeTrash(), FakePurger()
    processor = MediaDeletionProcessor(
        db_session_manager, r2, trash=trash, purger=purger, require_purge=True
    )

    assert processor.process(datetime.now(UTC)) == 1
    assert trash.copied == ["posts/a.jpg"]
    assert r2.deleted == ["posts/a.jpg"]
    assert purger.purged == [f"{MEDIA}/posts/a.jpg"]
    job = _jobs(db_session_manager)["posts/a.jpg"]
    assert (job.action, job.status, job.attempts) == ("purge_trash", "pending", 0)
    assert _later(days=6, hours=23) < job.next_attempt_at < _later(days=7, minutes=1)

    assert processor.process(_later(days=6)) == 0  # still inside the grace period
    assert trash.deleted == []
    processor.process(_later(days=7, minutes=1))
    assert trash.deleted == ["posts/a.jpg"]
    job = _jobs(db_session_manager)["posts/a.jpg"]
    assert (job.status, job.completed_at is not None) == ("done", True)
    assert r2.deleted == ["posts/a.jpg"]  # the public object is never touched twice


def test_a_trash_job_keeps_a_photo_another_live_record_uses(db_session_manager) -> None:
    with db_session_manager.session_scope() as session:
        user = schema.User(email="cover-owner@example.com", name="Owner")
        session.add(user)
        session.flush()
        user.avatar_url = f"{MEDIA}/posts/shared.jpg"
    _enqueue(db_session_manager, ["posts/shared.jpg"])
    r2, trash, purger = FakeR2(), FakeTrash(), FakePurger()
    MediaDeletionProcessor(db_session_manager, r2, trash=trash, purger=purger).process(
        datetime.now(UTC)
    )

    assert (trash.copied, r2.deleted, purger.purged) == ([], [], [])
    job = _jobs(db_session_manager)["posts/shared.jpg"]
    assert (job.status, job.last_error_code) == ("done", "STILL_REFERENCED")


@pytest.mark.parametrize(
    ("trash", "purger", "code"),
    [
        (FakeTrash(failing_copies=1), FakePurger(), "TrashCopyError"),
        (FakeTrash(), FakePurger(failures=1), "CachePurgeError"),
    ],
    ids=["copy", "purge"],
)
def test_a_failed_step_is_retried_and_the_retry_completes(
    db_session_manager, trash, purger, code
) -> None:
    _enqueue(db_session_manager, ["posts/retry.jpg"])
    r2 = FakeR2()
    processor = MediaDeletionProcessor(db_session_manager, r2, trash=trash, purger=purger)

    assert processor.process(datetime.now(UTC)) == 0
    job = _jobs(db_session_manager)["posts/retry.jpg"]
    assert (job.action, job.status, job.last_error_code) == ("trash", "pending", code)

    assert processor.process(_later(minutes=2)) == 1
    assert trash.copied[-1] == "posts/retry.jpg"
    assert purger.purged == [f"{MEDIA}/posts/retry.jpg"]
    assert _jobs(db_session_manager)["posts/retry.jpg"].action == "purge_trash"


def test_trash_jobs_wait_until_the_trash_and_the_production_purger_are_configured(
    db_session_manager,
) -> None:
    _enqueue(db_session_manager, ["posts/waits.jpg"])
    _enqueue(db_session_manager, ["users/avatars/gone.jpg"], action="delete", reason="account")
    r2 = FakeR2()

    # No trash bucket: account deletions go on, publication photos wait unclaimed.
    assert MediaDeletionProcessor(db_session_manager, r2).process(datetime.now(UTC)) == 1
    # Trash but no purger in production: still waiting ("removed" includes the CDN).
    MediaDeletionProcessor(db_session_manager, r2, trash=FakeTrash(), require_purge=True).process(
        datetime.now(UTC)
    )
    assert r2.deleted == ["users/avatars/gone.jpg"]
    job = _jobs(db_session_manager)["posts/waits.jpg"]
    assert (job.status, job.attempts) == ("pending", 0)

    # Development may run without a CDN.
    trash = FakeTrash()
    MediaDeletionProcessor(db_session_manager, r2, trash=trash).process(datetime.now(UTC))
    assert trash.copied == ["posts/waits.jpg"]


def test_a_plain_delete_also_purges_the_cdn_when_a_purger_is_set(db_session_manager) -> None:
    _enqueue(db_session_manager, ["users/avatars/a.jpg"], action="delete", reason="account")
    r2, purger = FakeR2(), FakePurger()
    MediaDeletionProcessor(db_session_manager, r2, purger=purger).process(datetime.now(UTC))
    assert r2.deleted == ["users/avatars/a.jpg"]
    assert purger.purged == [f"{MEDIA}/users/avatars/a.jpg"]
    assert _jobs(db_session_manager)["users/avatars/a.jpg"].status == "done"


def test_a_finished_job_is_queued_again_but_an_open_one_is_kept(db_session_manager) -> None:
    _enqueue(db_session_manager, ["posts/kept.jpg", "posts/open.jpg"])
    with db_session_manager.session_scope() as session:
        kept = session.scalars(
            select(schema.MediaDeletionJob).where(
                schema.MediaDeletionJob.object_key == "posts/kept.jpg"
            )
        ).one()
        kept.status, kept.last_error_code = "done", "STILL_REFERENCED"
        kept.completed_at = datetime.now(UTC)

    _enqueue(db_session_manager, ["posts/kept.jpg", "posts/open.jpg"], reason="photo_replaced")

    jobs = _jobs(db_session_manager)
    assert (jobs["posts/kept.jpg"].status, jobs["posts/kept.jpg"].reason) == (
        "pending",
        "photo_replaced",
    )
    assert jobs["posts/kept.jpg"].last_error_code is None
    assert jobs["posts/open.jpg"].reason == "publication_deleted"  # untouched


def test_an_unknown_action_is_refused(db_session_manager) -> None:
    with pytest.raises(ValueError), db_session_manager.session_scope() as session:
        enqueue_media_deletions(session, ["posts/x.jpg"], reason="x", action="shred")


# --------------------------------------------------------------------------- adapters


def test_the_cloudflare_purge_sends_the_urls_with_the_token() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(200, json={"success": True, "result": {"id": "x"}})

    purger = CloudflareCachePurger(
        zone_id="zone123",
        token="purge-token",
        client=httpx.Client(transport=httpx.MockTransport(handler)),
    )
    purger.purge([f"{MEDIA}/posts/a.jpg"])

    request = seen[0]
    assert request.url == "https://api.cloudflare.com/client/v4/zones/zone123/purge_cache"
    assert request.headers["Authorization"] == "Bearer purge-token"
    assert request.read() == b'{"files":["https://media.example/posts/a.jpg"]}'


@pytest.mark.parametrize(
    "response",
    [
        httpx.Response(200, json={"success": False, "errors": [{"code": 10000}]}),
        httpx.Response(403, json={"success": False}),
        httpx.Response(502, text="bad gateway"),
    ],
)
def test_an_unconfirmed_purge_raises(response) -> None:
    purger = CloudflareCachePurger(
        zone_id="z",
        token="t",
        client=httpx.Client(transport=httpx.MockTransport(lambda _: response)),
    )
    with pytest.raises(CachePurgeError):
        purger.purge(["https://media.example/posts/a.jpg"])


class _S3Stub:
    def __init__(self, error_code: str | None = None) -> None:
        self.calls: list[tuple[str, dict]] = []
        self.error_code = error_code

    def _call(self, name: str, kwargs: dict) -> None:
        self.calls.append((name, kwargs))
        if self.error_code:
            raise ClientError({"Error": {"Code": self.error_code}}, name)

    def copy_object(self, **kwargs) -> None:
        self._call("copy_object", kwargs)

    def delete_object(self, **kwargs) -> None:
        self._call("delete_object", kwargs)


def test_the_r2_trash_copies_between_the_buckets_and_deletes_from_the_trash() -> None:
    s3 = _S3Stub()
    trash = R2MediaTrash(s3, public_bucket="mushukistan-media", trash_bucket="media-trash")
    assert trash.copy_in("posts/a.jpg") is True
    trash.delete("posts/a.jpg")
    assert s3.calls == [
        (
            "copy_object",
            {
                "Bucket": "media-trash",
                "Key": "posts/a.jpg",
                "CopySource": {"Bucket": "mushukistan-media", "Key": "posts/a.jpg"},
            },
        ),
        ("delete_object", {"Bucket": "media-trash", "Key": "posts/a.jpg"}),
    ]


def test_the_r2_trash_treats_a_missing_object_as_already_moved() -> None:
    trash = R2MediaTrash(_S3Stub("NoSuchKey"), public_bucket="p", trash_bucket="t")
    assert trash.copy_in("posts/gone.jpg") is False
    trash.delete("posts/gone.jpg")  # no error
    with pytest.raises(TrashCopyError):
        R2MediaTrash(_S3Stub("AccessDenied"), public_bucket="p", trash_bucket="t").copy_in("k")
    with pytest.raises(StorageOperationError):
        R2MediaTrash(_S3Stub("AccessDenied"), public_bucket="p", trash_bucket="t").delete("k")


def test_trash_and_purger_are_built_only_when_configured(tmp_path) -> None:
    from app.infrastructure.storage.local import LocalFileObjectStorage

    local = LocalFileObjectStorage(tmp_path)
    assert build_media_trash(Settings(R2_TRASH_BUCKET=""), local) is None
    assert build_cache_purger(Settings(CLOUDFLARE_ZONE_ID="z")) is None
    assert (
        build_cache_purger(Settings(CLOUDFLARE_ZONE_ID="z", CLOUDFLARE_CACHE_PURGE_TOKEN="t"))
        is not None
    )

    trash = build_media_trash(Settings(R2_TRASH_BUCKET="media-trash"), local)
    local.upload(key="posts/a.jpg", content=b"jpeg", content_type="image/jpeg")
    assert trash.copy_in("posts/a.jpg") is True
    assert (tmp_path / "media-trash" / "posts" / "a.jpg").read_bytes() == b"jpeg"
    assert trash.copy_in("posts/missing.jpg") is False
    trash.delete("posts/a.jpg")
    assert not (tmp_path / "media-trash" / "posts" / "a.jpg").exists()


# --------------------------------------------------------------------------- deletion paths


@pytest.fixture()
def media(runtime):
    from app.main import app

    storage = AvatarObjectStorage()
    app.state.container.object_storage = storage
    return storage


def _url(key: str) -> str:
    return f"{MEDIA}/{key}"


def _post_with_photos(runtime, author: Person, tag: str) -> UUID:
    with runtime.manager.session_scope() as session:
        cat = schema.Cat(name="C", status=schema.CatStatus.UNKNOWN, created_by=author.id)
        session.add(cat)
        session.flush()
        post = schema.Post(
            cat_id=cat.id,
            user_id=author.id,
            photo_url=_url(f"posts/{tag}0.jpg"),
            thumb_url=_url(f"posts/thumbs/{tag}0.jpg"),
            location=WKTElement("POINT(69.25 41.3)", srid=4326),
            is_public=True,
        )
        session.add(post)
        session.flush()
        for i in range(2):
            session.add(
                schema.PostPhoto(
                    post_id=post.id,
                    photo_url=_url(f"posts/{tag}{i}.jpg"),
                    thumb_url=_url(f"posts/thumbs/{tag}{i}.jpg"),
                    position=i,
                )
            )
        # Not ours: never queued.
        session.add(
            schema.PostPhoto(
                post_id=post.id, photo_url="https://elsewhere.example/x.jpg", position=2
            )
        )
        return post.id


def _special(runtime, owner: Person, kind: str, tag: str) -> UUID:
    model, photo_model, parent = {
        "lost_pet": (schema.LostPet, schema.LostPetPhoto, "lost_pet_id"),
        "adoption_post": (schema.AdoptionPost, schema.AdoptionPostPhoto, "adoption_post_id"),
    }[kind]
    with runtime.manager.session_scope() as session:
        extra = (
            {"last_seen_location": WKTElement("POINT(69.25 41.3)", srid=4326)}
            if kind == "lost_pet"
            else {}
        )
        item = model(
            user_id=owner.id,
            pet_name="Rex",
            owner_phone_number="+998901234567",
            owner_phone_publication_consent=True,
            **extra,
        )
        session.add(item)
        session.flush()
        folder = "lost-pets" if kind == "lost_pet" else "adoption"
        session.add(
            photo_model(
                **{parent: item.id},
                photo_url=_url(f"{folder}/{tag}.jpg"),
                thumb_url=_url(f"{folder}/thumbs/{tag}.jpg"),
                position=0,
            )
        )
        return item.id


def _topic(runtime, author: Person, tag: str) -> UUID:
    with runtime.manager.session_scope() as session:
        topic = schema.ForumTopic(
            user_id=author.id, category="health", title="Sneezing cat", body="What to do?"
        )
        session.add(topic)
        session.flush()
        session.add(
            schema.ForumTopicPhoto(
                topic_id=topic.id,
                photo_url=_url(f"forum/{tag}.jpg"),
                thumb_url=_url(f"forum/thumbs/{tag}.jpg"),
                position=0,
            )
        )
        return topic.id


def _queued(runtime) -> dict[str, tuple[str, str]]:
    return {key: (job.action, job.reason) for key, job in _jobs(runtime.manager).items()}


def test_an_author_deleting_a_post_queues_its_photos_for_the_trash(client, runtime, media):
    author = make_user(runtime, "Author")
    post = _post_with_photos(runtime, author, "p")

    assert client.delete(f"{API}/posts/{post}", headers=author.h).status_code == 204

    queued = _queued(runtime)
    assert set(queued) == {
        "posts/p0.jpg",
        "posts/p1.jpg",
        "posts/thumbs/p0.jpg",
        "posts/thumbs/p1.jpg",
    }
    assert set(queued.values()) == {("trash", "publication_deleted")}
    assert media.deleted_keys == []  # nothing deleted inside the request


def test_every_moderator_removal_queues_the_photos_as_removed(client, runtime, media):
    moderator = make_user(runtime, "Mod", moderator=True)
    owner, reporter = make_user(runtime, "Owner"), make_user(runtime, "Reporter")
    direct_post = _post_with_photos(runtime, owner, "direct")
    reported_post = _post_with_photos(runtime, owner, "reported")
    lost = _special(runtime, owner, "lost_pet", "lost")
    adoption = _special(runtime, owner, "adoption_post", "adopt")
    topic = _topic(runtime, owner, "topic")
    direct_lost = _special(runtime, owner, "lost_pet", "direct-lost")
    direct_topic = _topic(runtime, owner, "direct-topic")

    assert (
        client.delete(f"{API}/moderation/posts/{direct_post}", headers=moderator.h).status_code
        == 204
    )
    assert client.delete(f"{API}/lost-pets/{direct_lost}", headers=moderator.h).status_code == 204
    assert (
        client.delete(f"{API}/forum/topics/{direct_topic}", headers=moderator.h).status_code == 204
    )
    for target_type, target_id in (
        ("post", reported_post),
        ("lost_pet", lost),
        ("adoption_post", adoption),
        ("forum_topic", topic),
    ):
        created = client.post(
            f"{API}/reports",
            json={"target_type": target_type, "target_id": str(target_id), "reason": "Spam"},
            headers=reporter.h,
        )
        assert created.status_code == 201, created.text
        handled = client.patch(
            f"{API}/moderation/reports/{created.json()['data']['id']}",
            json={"status": "resolved", "action": "soft_delete_post"},
            headers=moderator.h,
        )
        assert handled.status_code == 200, handled.text

    queued = _queued(runtime)
    for prefix in (
        "posts/direct",
        "posts/reported",
        "lost-pets/lost",
        "adoption/adopt",
        "forum/topic",
        "lost-pets/direct-lost",
        "forum/direct-topic",
    ):
        assert any(key.startswith(prefix) for key in queued), prefix
    assert set(queued.values()) == {("trash", "publication_removed")}


def test_authors_deleting_other_publications_queue_their_photos(client, runtime, media):
    owner = make_user(runtime, "Owner")
    lost = _special(runtime, owner, "lost_pet", "mine-lost")
    adoption = _special(runtime, owner, "adoption_post", "mine-adopt")
    topic = _topic(runtime, owner, "mine-topic")

    assert client.delete(f"{API}/lost-pets/{lost}", headers=owner.h).status_code == 204
    assert client.delete(f"{API}/adoption-posts/{adoption}", headers=owner.h).status_code == 204
    assert client.delete(f"{API}/forum/topics/{topic}", headers=owner.h).status_code == 204

    assert _queued(runtime) == {
        key: ("trash", "publication_deleted")
        for key in (
            "lost-pets/mine-lost.jpg",
            "lost-pets/thumbs/mine-lost.jpg",
            "adoption/mine-adopt.jpg",
            "adoption/thumbs/mine-adopt.jpg",
            "forum/mine-topic.jpg",
            "forum/thumbs/mine-topic.jpg",
        )
    }


def _jpeg() -> bytes:
    buffer = io.BytesIO()
    Image.new("RGB", (64, 64), color=(10, 200, 30)).save(buffer, format="JPEG")
    return buffer.getvalue()


def test_replacing_photos_by_an_edit_queues_only_the_old_ones(client, runtime, media):
    author = make_user(runtime, "Editor")
    post = _post_with_photos(runtime, author, "old")
    lost = _special(runtime, author, "lost_pet", "old-lost")

    response = client.patch(
        f"{API}/posts/{post}",
        data={"description": "new photo"},
        files={"photo": ("new.jpg", _jpeg(), "image/jpeg")},
        headers=author.h,
    )
    assert response.status_code == 200, response.text
    response = client.patch(
        f"{API}/lost-pets/{lost}",
        data={"pet_name": "Rex"},
        files={"photos": ("new.jpg", _jpeg(), "image/jpeg")},
        headers=author.h,
    )
    assert response.status_code == 200, response.text

    queued = _queued(runtime)
    assert set(queued) == {
        "posts/old0.jpg",
        "posts/old1.jpg",
        "posts/thumbs/old0.jpg",
        "posts/thumbs/old1.jpg",
        "lost-pets/old-lost.jpg",
        "lost-pets/thumbs/old-lost.jpg",
    }
    assert set(queued.values()) == {("trash", "photo_replaced")}
    assert not any(key in queued for key in media.objects)  # the new uploads stay


def test_an_edit_without_new_photos_queues_nothing(client, runtime, media):
    author = make_user(runtime, "Editor")
    post = _post_with_photos(runtime, author, "same")
    response = client.patch(
        f"{API}/posts/{post}", json={"description": "text only"}, headers=author.h
    )
    assert response.status_code == 200, response.text
    assert _queued(runtime) == {}
