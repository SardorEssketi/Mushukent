"""Queue a publication's photos for the trash when it is deleted or its photos are replaced.

SEC-04 (ADR-0028): a photo of a post, lost-pet post, rehoming post or forum topic that its author
deleted, a moderator removed, or an edit replaced must stop being publicly reachable. Every path
that soft-deletes a publication or replaces its photos calls ``trash_publication_media`` (or
``trash_replaced_media``) in its own transaction; the worker then moves each object to the private
trash bucket, purges the CDN and deletes the trash copy 7 days later. A photo that another live
record still uses is kept by the worker's reference check (AZ-01).
"""

from __future__ import annotations

from collections.abc import Iterable
from uuid import UUID

from sqlalchemy import select

from app.infrastructure.db.models import schema
from app.infrastructure.storage.deletion_jobs import enqueue_media_deletions

PUBLICATION_DELETED = "publication_deleted"
PUBLICATION_REMOVED = "publication_removed"
PHOTO_REPLACED = "photo_replaced"

_PHOTO_TABLES = {
    "post": (schema.PostPhoto, schema.PostPhoto.post_id),
    "lost_pet": (schema.LostPetPhoto, schema.LostPetPhoto.lost_pet_id),
    "adoption_post": (schema.AdoptionPostPhoto, schema.AdoptionPostPhoto.adoption_post_id),
    "forum_topic": (schema.ForumTopicPhoto, schema.ForumTopicPhoto.topic_id),
}


def publication_media_urls(session, kind: str, publication_id: UUID) -> list[str]:
    """Every photo and thumbnail URL the publication stores now (deleted or not)."""
    photo, parent_id = _PHOTO_TABLES[kind]
    urls: list[str] = []
    for row in session.execute(
        select(photo.photo_url, photo.thumb_url).where(parent_id == publication_id)
    ):
        urls.extend(url for url in row if url)
    if kind == "post":
        row = session.execute(
            select(schema.Post.photo_url, schema.Post.thumb_url).where(
                schema.Post.id == publication_id
            )
        ).first()
        if row is not None:
            urls.extend(url for url in row if url)
    return urls


def publication_media_keys(session, media_storage, kind: str, publication_id: UUID) -> set[str]:
    """The storage keys of the publication's photos. Empty without storage."""
    if media_storage is None:
        return set()
    keys = (
        media_storage.key_for_url(url)
        for url in publication_media_urls(session, kind, publication_id)
    )
    return {key for key in keys if key}


def trash_publication_media(
    session, media_storage, kind: str, publication_id: UUID, *, reason: str
) -> int:
    """Queue every photo of a deleted or removed publication. Returns the jobs written."""
    keys = publication_media_keys(session, media_storage, kind, publication_id)
    return _queue(session, keys, reason=reason)


def trash_replaced_media(
    session, media_storage, kind: str, publication_id: UUID, *, before: Iterable[str]
) -> int:
    """Queue the photos an edit removed: ``before`` minus what the publication stores now."""
    session.flush()
    after = publication_media_keys(session, media_storage, kind, publication_id)
    return _queue(session, set(before) - after, reason=PHOTO_REPLACED)


def _queue(session, keys: set[str], *, reason: str) -> int:
    if not keys:
        return 0
    return enqueue_media_deletions(session, keys, reason=reason, action="trash")
