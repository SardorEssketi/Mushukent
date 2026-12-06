from __future__ import annotations

from dataclasses import dataclass
from typing import Protocol


class StorageError(RuntimeError):
    """Base error for storage foundation failures."""


class StorageConfigurationError(StorageError):
    """Raised when storage is missing or misconfigured."""


class StorageValidationError(StorageError):
    """Raised when input media fails validation."""


class StorageOperationError(StorageError):
    """Raised when a storage backend operation fails."""


class TrashCopyError(StorageOperationError):
    """The copy into the media trash bucket failed (SEC-04)."""


class CachePurgeError(StorageOperationError):
    """The CDN did not confirm a cache purge (SEC-04)."""


@dataclass(slots=True)
class StoredObject:
    key: str
    url: str
    content_type: str
    size_bytes: int
    etag: str | None = None


class ObjectStorage(Protocol):
    bucket_name: str

    def upload(
        self,
        *,
        key: str,
        content: bytes,
        content_type: str,
        metadata: dict[str, str] | None = None,
        cache_control: str | None = None,
    ) -> StoredObject: ...

    def delete(self, key: str) -> None: ...

    def exists(self, key: str) -> bool: ...

    def public_url(self, key: str) -> str: ...


class MediaTrash(Protocol):
    """The private trash bucket for removed publication photos (SEC-04, ADR-0028)."""

    def copy_in(self, key: str) -> bool:
        """Copy the public object ``key`` into the trash. False when the public object is gone."""
        ...

    def delete(self, key: str) -> None: ...


class CachePurger(Protocol):
    """Removes URLs from the CDN cache in front of the media bucket."""

    def purge(self, urls: list[str]) -> None: ...
