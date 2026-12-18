from __future__ import annotations

from datetime import datetime
from typing import Generic, TypeVar
from uuid import UUID

from pydantic import (
    BaseModel,
    ConfigDict,
    EmailStr,
    Field,
    model_validator,
)

from app.infrastructure.storage.public_media import PublicMediaUrl

T = TypeVar("T")


class ApiSuccess(BaseModel, Generic[T]):
    success: bool = True
    data: T


class UserProfile(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    email: EmailStr
    name: str | None = None
    avatar_url: PublicMediaUrl = None
    phone_number: str | None = None
    telegram_username: str | None = None
    preferred_language: str = "en"
    allow_public_activity_view: bool = True
    bio: str | None = None
    registered_at: datetime
    observation_count: int = 0
    total_likes_received: int = 0
    comment_count: int = 0
    # Active friends (suspended and deleted accounts are not counted), docs/FRIENDS.md.
    friend_count: int = 0
    is_moderator: bool = False
    legal_acceptance_required: bool = False
    current_terms_version: str | None = None
    current_privacy_version: str | None = None


class UserPublic(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    name: str | None = None
    avatar_url: PublicMediaUrl = None
    bio: str | None = None
    registered_at: datetime
    observation_count: int = 0
    total_likes_received: int = 0
    comment_count: int = 0
    allow_public_activity_view: bool = True
    # True when the authenticated viewer has blocked this user; always False for anonymous
    # viewers. Lets the client offer "Unblock" instead of "Block".
    is_blocked_by_viewer: bool = False
    # Public to everyone, anonymous viewers included (owner decision): active friends only.
    friend_count: int = 0
    # The signed-in viewer's relation to this user (none, request_sent, request_received,
    # friends); omitted for anonymous viewers and on the viewer's own profile.
    friendship_status: str | None = None


class BlockedUser(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    name: str | None = None
    avatar_url: PublicMediaUrl = None
    blocked_at: datetime


class UserUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    name: str | None = Field(default=None, max_length=100)
    bio: str | None = Field(default=None, max_length=1000)
    phone_number: str | None = Field(default=None, max_length=32)
    telegram_username: str | None = Field(
        default=None, max_length=32, pattern=r"^[A-Za-z0-9_]{5,32}$|^$"
    )
    preferred_language: str | None = Field(default=None, pattern="^(en|uz|ru)$")
    allow_public_activity_view: bool | None = None
    # No longer applied: the photo changes only through POST and DELETE /users/me/avatar, so it
    # is always our own uploaded image. Still accepted (any value) and ignored so a client that
    # sends it can save its other fields; never forwarded to the service or echoed back.
    avatar_url: object | None = Field(default=None, exclude=True)

    @model_validator(mode="after")
    def _require_at_least_one_field(self) -> "UserUpdate":
        if (
            self.name is None
            and self.bio is None
            and self.phone_number is None
            and self.telegram_username is None
            and self.preferred_language is None
            and self.allow_public_activity_view is None
        ):
            if "avatar_url" in self.model_fields_set:
                raise ValueError(
                    "avatar_url cannot be set here; upload the photo to /users/me/avatar."
                )
            raise ValueError("At least one profile field must be provided.")
        return self


class AccountDeletionRequest(BaseModel):
    email: EmailStr


class AccountDeletionRequestStatus(BaseModel):
    accepted: bool = True
    message: str = (
        "If an active Mushukistan account exists for this email address, "
        "a confirmation link will be sent."
    )


class AccountDeletionConfirmRequest(BaseModel):
    token: str = Field(min_length=1)


class AccountDeletionConfirmStatus(BaseModel):
    deleted: bool = True
    message: str = "Account deletion has been confirmed."


UserProfileResponse = ApiSuccess[UserProfile]
UserPublicResponse = ApiSuccess[UserPublic]
AccountDeletionRequestResponse = ApiSuccess[AccountDeletionRequestStatus]
AccountDeletionConfirmResponse = ApiSuccess[AccountDeletionConfirmStatus]
