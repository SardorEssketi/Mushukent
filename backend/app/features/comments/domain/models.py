from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime
from enum import StrEnum
from uuid import UUID


class CommentOrder(StrEnum):
    ASC = "asc"
    DESC = "desc"


@dataclass(slots=True)
class CommentUserSummary:
    id: UUID | None
    name: str | None
    avatar_url: str | None


@dataclass(slots=True)
class CommentRecord:
    id: UUID
    post_id: UUID | None
    lost_pet_id: UUID | None
    adoption_post_id: UUID | None
    forum_topic_id: UUID | None
    parent_comment_id: UUID | None
    user_id: UUID | None
    content: str
    created_at: datetime
    updated_at: datetime
    edited_at: datetime | None
    deleted_at: datetime | None
    deleted_by_id: UUID | None
    user: CommentUserSummary | None
    # Only in the by-user list ("My comments"), so a forum reply can be found by its topic.
    forum_topic_title: str | None = None
    # Global stored count; is_liked_by_me depends on the viewer (false when anonymous).
    like_count: int = 0
    is_liked_by_me: bool = False


@dataclass(slots=True)
class CommentPage:
    items: list[CommentRecord]
    next_cursor: str | None
    limit: int
