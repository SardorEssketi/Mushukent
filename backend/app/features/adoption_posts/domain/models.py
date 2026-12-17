from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from uuid import UUID

from app.features.posts.domain.models import PostAuthorSummary


@dataclass(slots=True)
class AdoptionPostPhotoRecord:
    id: UUID
    photo_url: str
    thumb_url: str | None
    position: int


@dataclass(slots=True)
class AdoptionPostRecord:
    id: UUID
    user_id: UUID | None
    pet_name: str
    owner_phone_number: str
    owner_telegram_username: str | None
    owner_phone_publication_consent: bool
    photo_url: str
    thumb_url: str | None
    photo_urls: list[str]
    photos: list[AdoptionPostPhotoRecord]
    additional_info: str | None
    is_public: bool
    is_resolved: bool
    comment_count: int
    view_count: int
    created_at: datetime
    updated_at: datetime
    deleted_at: datetime | None
    author: PostAuthorSummary | None
    # Global stored count; is_liked_by_me depends on the viewer (false when anonymous).
    like_count: int = 0
    is_liked_by_me: bool = False


@dataclass(slots=True)
class AdoptionPostPage:
    items: list[AdoptionPostRecord]
    next_cursor: str | None
    limit: int


@dataclass(slots=True)
class AdoptionPostPhotoDraft:
    id: UUID
    photo_url: str
    thumb_url: str | None
    position: int


@dataclass(slots=True)
class AdoptionPostCreateDraft:
    id: UUID
    user_id: UUID
    pet_name: str
    owner_phone_number: str
    owner_telegram_username: str | None
    owner_phone_publication_consent: bool
    additional_info: str | None
    photos: list[AdoptionPostPhotoDraft]
    contact_consent_version: int | None = None


@dataclass(slots=True)
class AdoptionPostUpdateDraft:
    pet_name: str
    owner_phone_number: str
    owner_telegram_username: str | None
    additional_info: str | None
    photos: list[AdoptionPostPhotoDraft] | None
    updated_at: datetime


@dataclass(slots=True)
class AdoptionFollowUpRecord:
    id: UUID
    adoption_post_id: UUID
    pet_name: str
    due_at: datetime
