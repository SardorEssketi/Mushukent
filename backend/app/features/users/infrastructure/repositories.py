from __future__ import annotations

from uuid import UUID

from sqlalchemy import func, select

from app.features.auth.infrastructure.repositories import SqlAlchemyAuthUserRepository
from app.features.comments.infrastructure.repositories import SqlAlchemyCommentRepository
from app.features.users.domain.repositories import UserProfileRepository
from app.infrastructure.db.models import schema


class SqlAlchemyUserProfileRepository(SqlAlchemyAuthUserRepository, UserProfileRepository):
    def count_observations(self, user_id: UUID) -> int:
        statement = select(func.count(schema.Post.id)).where(
            schema.Post.user_id == user_id,
            schema.Post.deleted_at.is_(None),
        )
        return int(self.session.scalar(statement) or 0)

    def count_likes_received(self, user_id: UUID) -> int:
        statement = (
            select(func.count(schema.Like.id))
            .join(schema.Post, schema.Like.post_id == schema.Post.id)
            .where(
                schema.Post.user_id == user_id,
                schema.Post.deleted_at.is_(None),
            )
        )
        return int(self.session.scalar(statement) or 0)

    def count_comments(
        self, user_id: UUID, *, include_private: bool, viewer_user_id: UUID | None
    ) -> int:
        """The number of comments the same viewer gets from ``GET /users/{id}/comments`` (E2E-09:
        the counter also counted comments on deleted posts and topics and on blocked content)."""
        return SqlAlchemyCommentRepository(self.session).count_for_user(
            user_id, include_private=include_private, viewer_user_id=viewer_user_id
        )
