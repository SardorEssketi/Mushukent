from __future__ import annotations

from datetime import datetime, timedelta
from typing import Protocol
from uuid import UUID

from structlog import get_logger

from app.core.config import Settings
from app.core.security import api_error
from app.features.auth.domain.models import AuthUser
from app.features.comments.application.schemas import (
    CommentCreate,
    CommentResponse,
    CommentUpdate,
    GenericListResponse,
    to_comment_page_response,
    to_comment_response,
)
from app.features.comments.domain.models import CommentOrder
from app.features.comments.domain.repositories import CommentCreateDraft, CommentRepository
from app.features.users.domain.repositories import UserProfileRepository
from app.infrastructure.db.session import DatabaseSessionManager
from app.infrastructure.repositories.blocking import users_are_blocked

logger = get_logger(__name__)


def comment_edit_window_is_open(
    *,
    created_at: datetime,
    current_time: datetime,
    edit_window_minutes: int,
) -> bool:
    """Return whether the server-side edit deadline has not yet been reached."""
    return current_time < created_at + timedelta(minutes=edit_window_minutes)


class CommentRepositoryFactory(Protocol):
    def __call__(self, session) -> CommentRepository: ...


class UserProfileRepositoryFactory(Protocol):
    def __call__(self, session) -> UserProfileRepository: ...


class CommentsService:
    def __init__(
        self,
        *,
        settings: Settings,
        db_session_manager: DatabaseSessionManager,
        repository_factory: CommentRepositoryFactory,
        user_repository_factory: UserProfileRepositoryFactory,
        notification_repository_factory=None,
    ) -> None:
        self.settings = settings
        self.db_session_manager = db_session_manager
        self.repository_factory = repository_factory
        self.user_repository_factory = user_repository_factory
        self.notification_repository_factory = notification_repository_factory

    def create_comment(
        self,
        post_id: UUID,
        user: AuthUser,
        payload: CommentCreate,
    ) -> CommentResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            post = repository.lock_visible_post(
                post_id, viewer_user_id=user.id, respect_blocks=True
            )
            if post is None or not self._can_view_post(post, user):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
            parent = self._validate_parent_comment(
                repository,
                payload.parent_comment_id,
                post_id=post_id,
                actor_id=user.id,
                session=session,
            )

            created = repository.create(
                CommentCreateDraft(
                    post_id=post_id,
                    lost_pet_id=None,
                    adoption_post_id=None,
                    parent_comment_id=payload.parent_comment_id,
                    user_id=user.id,
                    content=payload.content.strip(),
                )
            )
            repository.increment_post_comment_count(post_id)
            self._notify_comment(
                session,
                created=created,
                actor_id=user.id,
                recipient_id=parent.user_id if parent else post.user_id,
                target_kind="post",
                target_id=post_id,
                is_reply=parent is not None,
            )
            logger.info(
                "comment_created",
                post_id=str(post_id),
                comment_id=str(created.id),
                actor_id=str(user.id),
            )
            return to_comment_response(
                created,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def create_lost_pet_comment(
        self,
        lost_pet_id: UUID,
        user: AuthUser,
        payload: CommentCreate,
    ) -> CommentResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            if not repository.lost_pet_exists(lost_pet_id) or users_are_blocked(
                session, user.id, repository.lost_pet_owner_id(lost_pet_id)
            ):
                raise api_error(404, "LOST_PET_NOT_FOUND", "Lost pet post not found.")
            parent = self._validate_parent_comment(
                repository,
                payload.parent_comment_id,
                lost_pet_id=lost_pet_id,
                actor_id=user.id,
                session=session,
            )

            created = repository.create(
                CommentCreateDraft(
                    post_id=None,
                    lost_pet_id=lost_pet_id,
                    adoption_post_id=None,
                    parent_comment_id=payload.parent_comment_id,
                    user_id=user.id,
                    content=payload.content.strip(),
                )
            )
            repository.increment_lost_pet_comment_count(lost_pet_id)
            self._notify_comment(
                session,
                created=created,
                actor_id=user.id,
                recipient_id=(
                    parent.user_id if parent else repository.lost_pet_owner_id(lost_pet_id)
                ),
                target_kind="lost_pet",
                target_id=lost_pet_id,
                is_reply=parent is not None,
            )
            logger.info(
                "lost_pet_comment_created",
                lost_pet_id=str(lost_pet_id),
                comment_id=str(created.id),
                actor_id=str(user.id),
            )
            return to_comment_response(
                created,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def create_adoption_post_comment(
        self,
        adoption_post_id: UUID,
        user: AuthUser,
        payload: CommentCreate,
    ) -> CommentResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            if not repository.adoption_post_exists(adoption_post_id) or users_are_blocked(
                session, user.id, repository.adoption_post_owner_id(adoption_post_id)
            ):
                raise api_error(404, "ADOPTION_POST_NOT_FOUND", "Adoption post not found.")
            parent = self._validate_parent_comment(
                repository,
                payload.parent_comment_id,
                adoption_post_id=adoption_post_id,
                actor_id=user.id,
                session=session,
            )

            created = repository.create(
                CommentCreateDraft(
                    post_id=None,
                    lost_pet_id=None,
                    adoption_post_id=adoption_post_id,
                    parent_comment_id=payload.parent_comment_id,
                    user_id=user.id,
                    content=payload.content.strip(),
                )
            )
            repository.increment_adoption_post_comment_count(adoption_post_id)
            self._notify_comment(
                session,
                created=created,
                actor_id=user.id,
                recipient_id=(
                    parent.user_id
                    if parent
                    else repository.adoption_post_owner_id(adoption_post_id)
                ),
                target_kind="adoption_post",
                target_id=adoption_post_id,
                is_reply=parent is not None,
            )
            logger.info(
                "adoption_post_comment_created",
                adoption_post_id=str(adoption_post_id),
                comment_id=str(created.id),
                actor_id=str(user.id),
            )
            return to_comment_response(
                created,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def create_forum_topic_comment(
        self,
        topic_id: UUID,
        user: AuthUser,
        payload: CommentCreate,
    ) -> tuple[CommentResponse, str]:
        """A reply in a Forum topic; returns the comment and the topic category (analytics)."""
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            # Topic row first (lock order, see lock_comment_target); a block hides it as missing.
            topic = repository.lock_visible_forum_topic(topic_id, viewer_user_id=user.id)
            if topic is None:
                raise api_error(404, "FORUM_TOPIC_NOT_FOUND", "Forum topic not found.")
            topic_author_id, category = topic
            parent = self._validate_parent_comment(
                repository,
                payload.parent_comment_id,
                forum_topic_id=topic_id,
                actor_id=user.id,
                session=session,
            )

            created = repository.create(
                CommentCreateDraft(
                    post_id=None,
                    forum_topic_id=topic_id,
                    parent_comment_id=payload.parent_comment_id,
                    user_id=user.id,
                    content=payload.content.strip(),
                )
            )
            repository.increment_forum_topic_reply_count(topic_id)
            self._notify_comment(
                session,
                created=created,
                actor_id=user.id,
                recipient_id=parent.user_id if parent else topic_author_id,
                target_kind="forum_topic",
                target_id=topic_id,
                is_reply=parent is not None,
            )
            logger.info(
                "forum_reply_created",
                topic_id=str(topic_id),
                comment_id=str(created.id),
                actor_id=str(user.id),
            )
            return (
                to_comment_response(
                    created,
                    edit_window_minutes=self.settings.comment_edit_window_minutes,
                ),
                category,
            )

    def list_forum_topic_comments(
        self,
        topic_id: UUID,
        *,
        current_user: AuthUser | None = None,
        limit: int = 20,
        cursor: str | None = None,
        order: CommentOrder = CommentOrder.ASC,
    ) -> GenericListResponse[CommentResponse]:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            viewer_id = current_user.id if current_user is not None else None
            if repository.lock_visible_forum_topic(topic_id, viewer_user_id=viewer_id) is None:
                raise api_error(404, "FORUM_TOPIC_NOT_FOUND", "Forum topic not found.")
            try:
                page = repository.list_for_forum_topic(
                    topic_id,
                    viewer_user_id=viewer_id,
                    limit=limit,
                    cursor=cursor,
                    order=order,
                )
            except ValueError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"cursor": ["invalid"]},
                ) from exc
            return to_comment_page_response(
                page,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def list_comments(
        self,
        post_id: UUID,
        *,
        current_user: AuthUser | None = None,
        limit: int = 20,
        cursor: str | None = None,
        order: CommentOrder = CommentOrder.ASC,
    ) -> GenericListResponse[CommentResponse]:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            viewer_id = current_user.id if current_user is not None else None
            post = repository.lock_visible_post(
                post_id, viewer_user_id=viewer_id, respect_blocks=True
            )
            if post is None or not self._can_view_post(post, current_user):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")

            try:
                page = repository.list_for_post(
                    post_id,
                    viewer_user_id=viewer_id,
                    limit=limit,
                    cursor=cursor,
                    order=order,
                )
            except ValueError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"cursor": ["invalid"]},
                ) from exc
            return to_comment_page_response(
                page,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def list_adoption_post_comments(
        self,
        adoption_post_id: UUID,
        *,
        current_user: AuthUser | None = None,
        limit: int = 20,
        cursor: str | None = None,
        order: CommentOrder = CommentOrder.ASC,
    ) -> GenericListResponse[CommentResponse]:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            viewer_id = current_user.id if current_user is not None else None
            if not repository.adoption_post_exists(adoption_post_id) or users_are_blocked(
                session, viewer_id, repository.adoption_post_owner_id(adoption_post_id)
            ):
                raise api_error(404, "ADOPTION_POST_NOT_FOUND", "Adoption post not found.")

            try:
                page = repository.list_for_adoption_post(
                    adoption_post_id,
                    viewer_user_id=viewer_id,
                    limit=limit,
                    cursor=cursor,
                    order=order,
                )
            except ValueError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"cursor": ["invalid"]},
                ) from exc
            return to_comment_page_response(
                page,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def list_lost_pet_comments(
        self,
        lost_pet_id: UUID,
        *,
        current_user: AuthUser | None = None,
        limit: int = 20,
        cursor: str | None = None,
        order: CommentOrder = CommentOrder.ASC,
    ) -> GenericListResponse[CommentResponse]:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            viewer_id = current_user.id if current_user is not None else None
            if not repository.lost_pet_exists(lost_pet_id) or users_are_blocked(
                session, viewer_id, repository.lost_pet_owner_id(lost_pet_id)
            ):
                raise api_error(404, "LOST_PET_NOT_FOUND", "Lost pet post not found.")

            try:
                page = repository.list_for_lost_pet(
                    lost_pet_id,
                    viewer_user_id=viewer_id,
                    limit=limit,
                    cursor=cursor,
                    order=order,
                )
            except ValueError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"cursor": ["invalid"]},
                ) from exc
            return to_comment_page_response(
                page,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def list_comments_by_user(
        self,
        user_id: UUID,
        *,
        current_user: AuthUser | None = None,
        limit: int = 20,
        cursor: str | None = None,
        order: CommentOrder = CommentOrder.DESC,
    ) -> GenericListResponse[CommentResponse]:
        with self.db_session_manager.session_scope() as session:
            user_repository = self.user_repository_factory(session)
            target_user = user_repository.get_by_id(user_id)
            if target_user is None or not target_user.is_active:
                raise api_error(404, "USER_NOT_FOUND", "User not found.")

            include_private = bool(
                current_user is not None
                and (current_user.is_moderator or current_user.id == user_id)
            )
            if not include_private and not target_user.allow_public_activity_view:
                raise api_error(
                    403,
                    "ACTIVITY_PRIVATE",
                    "This user does not allow public activity viewing.",
                )

            repository = self.repository_factory(session)
            try:
                page = repository.list_for_user(
                    user_id,
                    limit=limit,
                    cursor=cursor,
                    order=order,
                    include_private=include_private,
                    viewer_user_id=current_user.id if current_user is not None else None,
                )
            except ValueError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"cursor": ["invalid"]},
                ) from exc
            return to_comment_page_response(
                page,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def update_comment(
        self,
        comment_id: UUID,
        user: AuthUser,
        payload: CommentUpdate,
    ) -> CommentResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            current = repository.get_by_id(comment_id, include_deleted=True)
            if current is None or current.deleted_at is not None:
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")

            self._ensure_target_access(repository, current, user)
            if current.user_id != user.id:
                raise api_error(
                    403,
                    "FORBIDDEN",
                    "You do not have permission to perform this action.",
                )

            locked = repository.get_by_id(comment_id, include_deleted=True, for_update=True)
            if locked is None or locked.deleted_at is not None:
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
            if locked.user_id != user.id:
                raise api_error(
                    403,
                    "FORBIDDEN",
                    "You do not have permission to perform this action.",
                )

            now = repository.database_now()
            if not comment_edit_window_is_open(
                created_at=locked.created_at,
                current_time=now,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            ):
                raise api_error(
                    403,
                    "COMMENT_EDIT_WINDOW_EXPIRED",
                    "The comment editing window has expired.",
                )

            content = payload.content.strip()
            if content == locked.content:
                return to_comment_response(
                    locked,
                    edit_window_minutes=self.settings.comment_edit_window_minutes,
                )

            updated = repository.update_content(
                comment_id,
                content=content,
                edited_at=now,
                viewer_user_id=user.id,
            )
            if updated is None:
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
            logger.info(
                "comment_updated",
                comment_id=str(comment_id),
                actor_id=str(user.id),
            )
            return to_comment_response(
                updated,
                edit_window_minutes=self.settings.comment_edit_window_minutes,
            )

    def delete_comment(self, comment_id: UUID, user: AuthUser) -> None:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            current = repository.get_by_id(comment_id, include_deleted=True)
            if current is None:
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")

            self._ensure_target_access(repository, current, user)

            # Publication row before comment row (see lock_comment_target).
            repository.lock_comment_target(current)
            locked = repository.get_by_id(comment_id, include_deleted=True, for_update=True)
            if locked is None:
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")

            if locked.deleted_at is not None:
                if user.is_moderator or locked.user_id == user.id:
                    return
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")

            if not user.is_moderator and locked.user_id != user.id:
                raise api_error(
                    403,
                    "FORBIDDEN",
                    "You do not have permission to perform this action.",
                )

            deleted_at = repository.database_now()
            deleted = repository.mark_deleted(
                comment_id,
                deleted_at=deleted_at,
                deleted_by_id=user.id,
            )
            if not deleted:
                return

            repository.decrement_comment_target_count(locked)
            logger.info(
                "comment_deleted",
                comment_id=str(comment_id),
                post_id=str(locked.post_id) if locked.post_id is not None else None,
                lost_pet_id=str(locked.lost_pet_id) if locked.lost_pet_id is not None else None,
                adoption_post_id=(
                    str(locked.adoption_post_id) if locked.adoption_post_id is not None else None
                ),
                forum_topic_id=(
                    str(locked.forum_topic_id) if locked.forum_topic_id is not None else None
                ),
                actor_id=str(user.id),
                moderator=user.is_moderator,
            )

    @staticmethod
    def _ensure_target_access(repository: CommentRepository, comment, user: AuthUser) -> None:
        if comment.post_id is not None:
            post = repository.lock_visible_post(comment.post_id, viewer_user_id=user.id)
            if post is None or not CommentsService._can_view_post(post, user):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
        elif comment.lost_pet_id is not None and not repository.lost_pet_exists(
            comment.lost_pet_id
        ):
            raise api_error(404, "LOST_PET_NOT_FOUND", "Lost pet post not found.")
        elif comment.adoption_post_id is not None and not repository.adoption_post_exists(
            comment.adoption_post_id
        ):
            raise api_error(404, "ADOPTION_POST_NOT_FOUND", "Adoption post not found.")
        elif comment.forum_topic_id is not None and not repository.forum_topic_exists(
            comment.forum_topic_id
        ):
            raise api_error(404, "FORUM_TOPIC_NOT_FOUND", "Forum topic not found.")

    @staticmethod
    def _validate_parent_comment(
        repository: CommentRepository,
        parent_comment_id: UUID | None,
        *,
        post_id: UUID | None = None,
        lost_pet_id: UUID | None = None,
        adoption_post_id: UUID | None = None,
        forum_topic_id: UUID | None = None,
        actor_id: UUID | None = None,
        session=None,
    ):
        if parent_comment_id is None:
            return None

        parent = repository.get_by_id(parent_comment_id)
        if parent is None or parent.deleted_at is not None:
            raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
        if users_are_blocked(session, actor_id, parent.user_id):
            raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")

        same_target = (
            (post_id is not None and parent.post_id == post_id)
            or (lost_pet_id is not None and parent.lost_pet_id == lost_pet_id)
            or (adoption_post_id is not None and parent.adoption_post_id == adoption_post_id)
            or (forum_topic_id is not None and parent.forum_topic_id == forum_topic_id)
        )
        if not same_target:
            raise api_error(
                400,
                "INVALID_PARENT_COMMENT",
                "Reply must belong to the same post.",
            )
        return parent

    def _notify_comment(
        self,
        session,
        *,
        created,
        actor_id: UUID,
        recipient_id: UUID | None,
        target_kind: str,
        target_id: UUID,
        is_reply: bool,
    ) -> None:
        if (
            self.notification_repository_factory is None
            or recipient_id is None
            or recipient_id == actor_id
            or users_are_blocked(session, actor_id, recipient_id)
        ):
            return
        notifications = self.notification_repository_factory(session)
        preferences = notifications.preferences(recipient_id)
        notifications.create_event(
            recipient_id=recipient_id,
            actor_id=actor_id,
            kind="reply" if is_reply else "comment",
            target_kind=target_kind,
            target_id=target_id,
            comment_id=created.id,
            event_key=f"comment:{created.id}",
            push_enabled=preferences.push_replies if is_reply else preferences.push_comments,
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
