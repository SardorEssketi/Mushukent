"""Whether a stored media object is still used by a live record (AZ-01).

Deleting an object from storage is permanent, so every path that deletes media asks this first,
whoever queued the deletion. A record is live while its publication is not soft-deleted; user
avatars and cat covers are live while their row is not deleted. Rows that account deletion
anonymised hold ``deleted://`` placeholders and never match.

Candidate rows are found by the object's file name (keys end in a random id), then confirmed
with ``media_key_for_url``, which reads every spelling of one of our URLs that the API ever
accepted. Over-matching is impossible after the confirmation, and under-matching would need a
stored URL whose file name is percent-encoded, which the server never wrote.
"""

from __future__ import annotations

from collections.abc import Iterator

from sqlalchemy import Select, select

from app.core.storage import ObjectStorage
from app.infrastructure.db.models import schema
from app.infrastructure.storage.service import media_key_for_url


def _like_pattern(key: str) -> str:
    name = key.rsplit("/", 1)[-1]
    escaped = name.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    return f"%{escaped}%"


def _candidate_queries(pattern: str) -> Iterator[Select]:
    post = schema.Post
    for column in (post.photo_url, post.thumb_url):
        yield select(column).where(post.deleted_at.is_(None), column.like(pattern, escape="\\"))

    photo_tables = (
        (schema.PostPhoto, schema.PostPhoto.post_id, schema.Post),
        (schema.LostPetPhoto, schema.LostPetPhoto.lost_pet_id, schema.LostPet),
        (schema.AdoptionPostPhoto, schema.AdoptionPostPhoto.adoption_post_id, schema.AdoptionPost),
        (schema.ForumTopicPhoto, schema.ForumTopicPhoto.topic_id, schema.ForumTopic),
    )
    for photo, parent_id, parent in photo_tables:
        for column in (photo.photo_url, photo.thumb_url):
            yield (
                select(column)
                .join(parent, parent.id == parent_id)
                .where(parent.deleted_at.is_(None), column.like(pattern, escape="\\"))
            )

    cat = schema.Cat
    yield select(cat.cover_photo_url).where(
        cat.deleted_at.is_(None), cat.cover_photo_url.like(pattern, escape="\\")
    )
    user = schema.User
    yield select(user.avatar_url).where(user.avatar_url.like(pattern, escape="\\"))


def has_live_media_reference(session, storage: ObjectStorage, key: str) -> bool:
    """True when a live record still stores a URL of the object ``key``."""
    pattern = _like_pattern(key)
    for query in _candidate_queries(pattern):
        for url in session.scalars(query):
            if media_key_for_url(storage, url) == key:
                return True
    return False
