from __future__ import annotations

from typing import Protocol
from uuid import UUID

from app.features.posts.domain.models import PostDetailRecord


class LikeRepository(Protocol):
    def lock_visible_post(
        self,
        post_id: UUID,
        *,
        viewer_user_id: UUID | None,
        respect_blocks: bool = False,
    ) -> PostDetailRecord | None: ...

    def create_like(self, post_id: UUID, user_id: UUID) -> bool: ...

    def delete_like(self, post_id: UUID, user_id: UUID) -> bool: ...

    def increment_post_like_count(self, post_id: UUID) -> None: ...

    def decrement_post_like_count(self, post_id: UUID) -> None: ...

    # Lost-pet posts, adoption posts, Forum topics and comments ("lost_pet", "adoption_post",
    # "forum_topic", "comment").

    def lock_visible_target(
        self,
        target: str,
        target_id: UUID,
        *,
        viewer_user_id: UUID,
        viewer_is_moderator: bool,
        respect_blocks: bool,
    ) -> str | None: ...

    def create_target_like(self, target: str, target_id: UUID, user_id: UUID) -> bool: ...

    def delete_target_like(self, target: str, target_id: UUID, user_id: UUID) -> bool: ...

    def increment_target_like_count(self, target: str, target_id: UUID) -> int: ...

    def decrement_target_like_count(self, target: str, target_id: UUID) -> None: ...
