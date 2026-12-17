from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, model_validator

from app.features.posts.application.schemas import PostAuthor
from app.infrastructure.db.enums import ForumCategory
from app.infrastructure.db.models.schema import FORUM_BODY_MAX_LENGTH, FORUM_TITLE_MAX_LENGTH

FORUM_MAX_PHOTOS = 3
FORUM_PREVIEW_LENGTH = 200


class ForumTopicCreateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    category: ForumCategory
    title: str = Field(min_length=1, max_length=FORUM_TITLE_MAX_LENGTH)
    body: str = Field(min_length=1, max_length=FORUM_BODY_MAX_LENGTH)


class ForumTopicUpdateRequest(BaseModel):
    """Author edit: any of category, title and text. Photos cannot be changed (ADR-0026)."""

    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)

    category: ForumCategory | None = None
    title: str | None = Field(default=None, min_length=1, max_length=FORUM_TITLE_MAX_LENGTH)
    body: str | None = Field(default=None, min_length=1, max_length=FORUM_BODY_MAX_LENGTH)

    @model_validator(mode="after")
    def _validate_fields(self) -> ForumTopicUpdateRequest:
        if not self.model_fields_set:
            raise ValueError("Provide category, title or body.")
        for name in self.model_fields_set:
            if getattr(self, name) is None:
                raise ValueError(f"{name} cannot be empty.")
        return self


class ForumTopicPhoto(BaseModel):
    photo_url: str
    thumb_url: str | None = None


class ForumTopicListItem(BaseModel):
    id: UUID
    category: ForumCategory
    title: str
    # The first FORUM_PREVIEW_LENGTH characters of the text.
    preview: str
    author: PostAuthor | None = None
    thumb_url: str | None = None
    photo_count: int = 0
    is_pinned: bool = False
    # Replies this viewer can see (docs/COMMENT_COUNTS.md), like comment_count on posts.
    reply_count: int = 0
    # Global stored count; is_liked_by_me is false for anonymous viewers.
    like_count: int = 0
    is_liked_by_me: bool = False
    last_activity_at: datetime
    created_at: datetime
    edited_at: datetime | None = None


class ForumTopicResponse(ForumTopicListItem):
    body: str
    photos: list[ForumTopicPhoto] = Field(default_factory=list)


class ForumMetaResponse(BaseModel):
    categories: list[ForumCategory]
    # The external Telegram chat; null hides the card.
    chat_url: str | None = None


@dataclass(slots=True)
class ForumTopicPhotoDraft:
    id: UUID
    photo_url: str
    thumb_url: str | None
    position: int
