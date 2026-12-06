"""The trash bucket and the CDN purge for removed publication photos (SEC-04, ADR-0028).

Media is served through Cloudflare with a one-year immutable cache header, so deleting an object
from R2 alone leaves it reachable from the cache. A removed photo is therefore copied to a private
trash bucket, deleted from the public bucket and purged from the Cloudflare cache; the trash copy
is deleted 7 days later. Both steps are idempotent, so a retried job is harmless.
"""

from __future__ import annotations

import httpx
from botocore.exceptions import BotoCoreError, ClientError

from app.core.config import Settings
from app.core.storage import (
    CachePurgeError,
    CachePurger,
    MediaTrash,
    ObjectStorage,
    StorageOperationError,
    TrashCopyError,
)
from app.infrastructure.storage.local import LocalFileObjectStorage
from app.infrastructure.storage.r2 import R2ObjectStorage

_MISSING = {"404", "NoSuchKey", "NotFound"}
CLOUDFLARE_API_BASE = "https://api.cloudflare.com/client/v4"
PURGE_TIMEOUT = httpx.Timeout(5.0, connect=3.0)


class R2MediaTrash(MediaTrash):
    def __init__(self, client, *, public_bucket: str, trash_bucket: str) -> None:
        self._client = client
        self._public_bucket = public_bucket
        self.bucket_name = trash_bucket

    def copy_in(self, key: str) -> bool:
        try:
            self._client.copy_object(
                Bucket=self.bucket_name,
                Key=key,
                CopySource={"Bucket": self._public_bucket, "Key": key},
            )
        except ClientError as exc:
            if str(exc.response.get("Error", {}).get("Code", "")) in _MISSING:
                return False
            raise TrashCopyError("Failed to copy an object into the trash bucket.") from exc
        except BotoCoreError as exc:
            raise TrashCopyError("Failed to copy an object into the trash bucket.") from exc
        return True

    def delete(self, key: str) -> None:
        try:
            self._client.delete_object(Bucket=self.bucket_name, Key=key)
        except ClientError as exc:
            if str(exc.response.get("Error", {}).get("Code", "")) in _MISSING:
                return
            raise StorageOperationError("Failed to delete an object from the trash.") from exc
        except BotoCoreError as exc:
            raise StorageOperationError("Failed to delete an object from the trash.") from exc


class LocalMediaTrash(MediaTrash):
    """Development: a sibling directory of the local media bucket."""

    def __init__(self, public: LocalFileObjectStorage, *, trash_bucket: str) -> None:
        self._public = public
        self._trash = LocalFileObjectStorage(public.root_dir, bucket_name=trash_bucket)
        self.bucket_name = trash_bucket

    def copy_in(self, key: str) -> bool:
        path = self._public._resolve_path(key)
        if not path.exists():
            return False
        try:
            content = path.read_bytes()
        except OSError as exc:
            raise TrashCopyError("Failed to read an object for the trash.") from exc
        self._trash.upload(key=key, content=content, content_type="application/octet-stream")
        return True

    def delete(self, key: str) -> None:
        self._trash.delete(key)


class CloudflareCachePurger(CachePurger):
    """Purge by URL with a token that has only the zone's Cache Purge permission."""

    def __init__(self, *, zone_id: str, token: str, client: httpx.Client | None = None) -> None:
        self._url = f"{CLOUDFLARE_API_BASE}/zones/{zone_id}/purge_cache"
        self._token = token
        self._client = client

    def purge(self, urls: list[str]) -> None:
        if not urls:
            return
        post = self._client.post if self._client is not None else httpx.post
        try:
            response = post(
                self._url,
                json={"files": urls},
                headers={"Authorization": f"Bearer {self._token}"},
                timeout=PURGE_TIMEOUT,
            )
            body = response.json()
        except (httpx.HTTPError, ValueError) as exc:
            raise CachePurgeError("Cloudflare cache purge request failed.") from exc
        if response.status_code != 200 or not isinstance(body, dict) or not body.get("success"):
            raise CachePurgeError(f"Cloudflare cache purge refused ({response.status_code}).")


def build_media_trash(settings: Settings, storage: ObjectStorage | None) -> MediaTrash | None:
    """The trash for ``storage``, or None while R2_TRASH_BUCKET is not set."""
    trash_bucket = settings.r2_trash_bucket.strip()
    if not trash_bucket or storage is None:
        return None
    if isinstance(storage, R2ObjectStorage):
        return R2MediaTrash(
            storage._client, public_bucket=storage.bucket_name, trash_bucket=trash_bucket
        )
    if isinstance(storage, LocalFileObjectStorage):
        return LocalMediaTrash(storage, trash_bucket=trash_bucket)
    return None


def build_cache_purger(settings: Settings) -> CachePurger | None:
    zone_id = settings.cloudflare_zone_id.strip()
    token = settings.cloudflare_cache_purge_token.strip()
    if not (zone_id and token):
        return None
    return CloudflareCachePurger(zone_id=zone_id, token=token)
