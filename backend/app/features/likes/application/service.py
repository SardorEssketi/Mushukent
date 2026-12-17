from __future__ import annotations

from typing import Protocol
from uuid import UUID

from structlog import get_logger

from app.core.security import api_error
from app.features.auth.domain.models import AuthUser
from app.features.likes.application.schemas import LikeResponse
from app.features.likes.domain.models import LikeResult
from app.features.likes.domain.repositories import LikeRepository
from app.infrastructure.db.session import DatabaseSessionManager

logger = get_logger(__name__)


# Error for a target that does not exist or that the viewer may not see (same as its read path).
TARGET_NOT_FOUND: dict[str, tuple[str, str]] = {
    "lost_pet": ("LOST_PET_NOT_FOUND", "Lost pet post not found."),
    "adoption_post": ("ADOPTION_POST_NOT_FOUND", "Adoption post not found."),
    "forum_topic": ("FORUM_TOPIC_NOT_FOUND", "Forum topic not found."),
    "comment": ("COMMENT_NOT_FOUND", "Comment not found."),
}


class LikeRepositoryFactory(Protocol):
    def __call__(self, session) -> LikeRepository: ...


class LikesService:
    def __init__(
        self,
        *,
        db_session_manager: DatabaseSessionManager,
        repository_factory: LikeRepositoryFactory,
    ) -> None:
        self.db_session_manager = db_session_manager
        self.repository_factory = repository_factory

    def like_post(self, post_id: UUID, user: AuthUser) -> LikeResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            post = repository.lock_visible_post(
                post_id, viewer_user_id=user.id, respect_blocks=True
            )
            if post is None or not self._can_view_post(post, user):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")

            created = repository.create_like(post_id, user.id)
            if not created:
                raise api_error(409, "ALREADY_LIKED", "User already liked this post.")

            repository.increment_post_like_count(post_id)
            result = LikeResult(liked=True, like_count=post.like_count + 1)
            logger.info("post_liked", post_id=str(post_id), actor_id=str(user.id))
            return LikeResponse.model_validate(result, from_attributes=True)

    def unlike_post(self, post_id: UUID, user: AuthUser) -> None:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            post = repository.lock_visible_post(post_id, viewer_user_id=user.id)
            if post is None or not self._can_view_post(post, user):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")

            removed = repository.delete_like(post_id, user.id)
            if not removed:
                return

            repository.decrement_post_like_count(post_id)
            logger.info("post_unliked", post_id=str(post_id), actor_id=str(user.id))

    def like_target(self, target: str, target_id: UUID, user: AuthUser) -> tuple[LikeResponse, str]:
        """Like a lost-pet post, adoption post, Forum topic or comment (same contract as posts).

        Returns the response and the publication kind (for a comment: the kind of publication it
        belongs to) for analytics.
        """
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            publication_kind = repository.lock_visible_target(
                target,
                target_id,
                viewer_user_id=user.id,
                viewer_is_moderator=user.is_moderator,
                respect_blocks=True,
            )
            if publication_kind is None:
                raise api_error(404, *TARGET_NOT_FOUND[target])

            if not repository.create_target_like(target, target_id, user.id):
                raise api_error(409, "ALREADY_LIKED", "User already liked this item.")

            like_count = repository.increment_target_like_count(target, target_id)
            logger.info(
                "target_liked", target=target, target_id=str(target_id), actor_id=str(user.id)
            )
            return LikeResponse(liked=True, like_count=like_count), publication_kind

    def unlike_target(self, target: str, target_id: UUID, user: AuthUser) -> None:
        """Idempotent; like cat posts, retracting a like ignores blocks (docs/BLOCKING.md)."""
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            publication_kind = repository.lock_visible_target(
                target,
                target_id,
                viewer_user_id=user.id,
                viewer_is_moderator=user.is_moderator,
                respect_blocks=False,
            )
            if publication_kind is None:
                raise api_error(404, *TARGET_NOT_FOUND[target])

            if not repository.delete_target_like(target, target_id, user.id):
                return

            repository.decrement_target_like_count(target, target_id)
            logger.info(
                "target_unliked", target=target, target_id=str(target_id), actor_id=str(user.id)
            )

    @staticmethod
    def _can_view_post(post, current_user: AuthUser | None) -> bool:
        if current_user is not None and current_user.is_moderator:
            return True
        if current_user is not None and post.user_id == current_user.id:
            return True

        cat_visible = (
            post.cat.deleted_at is None and post.cat.is_active and post.cat.merged_into is None
        )
        return post.is_public and cat_visible
