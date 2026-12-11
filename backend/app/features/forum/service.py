"""Forum topics (ADR-0026): list, read, create (with 0-3 photos), edit, delete, pin.

Replies are comments (``CommentsService.create_forum_topic_comment``). Blocking follows
docs/BLOCKING.md: a topic whose author has a block with the viewer, in either direction, is
hidden from lists and answers 404 like a missing topic.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
from typing import Protocol
from uuid import UUID, uuid4

from structlog import get_logger

from app.core.config import Settings
from app.core.security import api_error
from app.core.storage import (
    StorageConfigurationError,
    StorageOperationError,
    StorageValidationError,
)
from app.features.auth.domain.models import AuthUser
from app.features.forum.repository import SqlAlchemyForumRepository, to_topic_response
from app.features.forum.schemas import (
    FORUM_MAX_PHOTOS,
    ForumMetaResponse,
    ForumTopicCreateRequest,
    ForumTopicListItem,
    ForumTopicPhotoDraft,
    ForumTopicResponse,
    ForumTopicUpdateRequest,
)
from app.features.posts.application.schemas import GenericListResponse
from app.infrastructure.db.enums import ForumCategory
from app.infrastructure.db.session import CommitOutcomeUnknownError, DatabaseSessionManager
from app.infrastructure.publication_operations import PublicationContext
from app.infrastructure.storage.publication_media import (
    PUBLICATION_DELETED,
    PUBLICATION_REMOVED,
    trash_publication_media,
)
from app.infrastructure.storage.service import MediaStorageService, UploadPurpose

logger = get_logger(__name__)

CREATE_LIMIT_WINDOW = timedelta(hours=1)


class ForumRepositoryFactory(Protocol):
    def __call__(self, session) -> SqlAlchemyForumRepository: ...


def topic_not_found():
    return api_error(404, "FORUM_TOPIC_NOT_FOUND", "Forum topic not found.")


class ForumService:
    def __init__(
        self,
        *,
        settings: Settings,
        db_session_manager: DatabaseSessionManager,
        repository_factory: ForumRepositoryFactory = SqlAlchemyForumRepository,
        media_storage_service: MediaStorageService | None = None,
        notification_repository_factory=None,
    ) -> None:
        self.settings = settings
        self.db_session_manager = db_session_manager
        self.repository_factory = repository_factory
        self.media_storage_service = media_storage_service
        self.notification_repository_factory = notification_repository_factory

    def meta(self) -> ForumMetaResponse:
        return ForumMetaResponse(
            categories=list(ForumCategory), chat_url=self.settings.forum_chat_url or None
        )

    def list_topics(
        self,
        *,
        viewer: AuthUser | None,
        category: ForumCategory | None,
        limit: int,
        cursor: str | None,
        mine: bool = False,
        unanswered: bool = False,
    ) -> GenericListResponse[ForumTopicListItem]:
        """``mine``: only the viewer's own topics, for "My posts" (UX-01); sign-in required.
        ``unanswered``: topics nobody but their author has replied to (UX-07)."""
        if mine and viewer is None:
            raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")
        with self.db_session_manager.session_scope() as session:
            try:
                rows, next_cursor = self.repository_factory(session).list_page(
                    viewer_user_id=viewer.id if viewer is not None else None,
                    category=category.value if category is not None else None,
                    limit=limit,
                    cursor=cursor,
                    author_id=viewer.id if mine and viewer is not None else None,
                    unanswered=unanswered and not mine,
                )
            except ValueError as exc:
                raise api_error(
                    422, "VALIDATION_ERROR", "Validation failed.", details={"cursor": ["invalid"]}
                ) from exc
            return GenericListResponse[ForumTopicListItem](
                items=[ForumTopicListItem(**to_topic_response(row, detail=False)) for row in rows],
                next_cursor=next_cursor,
                limit=limit,
            )

    def get_topic(self, topic_id: UUID, viewer: AuthUser | None) -> ForumTopicResponse:
        with self.db_session_manager.session_scope() as session:
            row = self.repository_factory(session).get_visible(
                topic_id, viewer.id if viewer is not None else None
            )
            if row is None:
                raise topic_not_found()
            return ForumTopicResponse(**to_topic_response(row, detail=True))

    def create_topic(
        self,
        user: AuthUser,
        payload: ForumTopicCreateRequest,
        *,
        photos: list[tuple[bytes, str | None, str | None]],
        publication_context: PublicationContext | None = None,
    ) -> ForumTopicResponse:
        if len(photos) > FORUM_MAX_PHOTOS:
            raise api_error(
                400, "INVALID_PAYLOAD", f"Forum topics can include up to {FORUM_MAX_PHOTOS} photos."
            )
        # Cheap check before any image work; the exact check runs again under a lock below.
        with self.db_session_manager.session_scope() as session:
            self._check_create_limit(self.repository_factory(session), user)

        topic_id = publication_context.target_id if publication_context else uuid4()
        uploaded_keys: list[str] = []
        drafts: list[ForumTopicPhotoDraft] = []
        try:
            for index, (content, content_type, filename) in enumerate(photos):
                photo_id = uuid4()
                photo_url, thumb_url, keys = self._upload_photo(
                    entity_id=photo_id,
                    content=content,
                    content_type=content_type,
                    filename=filename,
                    journal=publication_context.track_key if publication_context else None,
                )
                uploaded_keys.extend(keys)
                drafts.append(
                    ForumTopicPhotoDraft(
                        id=photo_id, photo_url=photo_url, thumb_url=thumb_url, position=index
                    )
                )

            with self.db_session_manager.session_scope() as session:
                if publication_context:
                    publication_context.lock_for_commit(session)
                repository = self.repository_factory(session)
                repository.lock_user(user.id)
                self._check_create_limit(repository, user)
                repository.create(
                    topic_id=topic_id,
                    user_id=user.id,
                    category=payload.category.value,
                    title=payload.title,
                    body=payload.body,
                    photos=drafts,
                )
                if publication_context:
                    publication_context.complete(session)
                row = repository.get_visible(topic_id, user.id)
                assert row is not None
                logger.info(
                    "forum_topic_created",
                    topic_id=str(topic_id),
                    actor_id=str(user.id),
                    photo_count=len(drafts),
                )
                return ForumTopicResponse(**to_topic_response(row, detail=True))
        except CommitOutcomeUnknownError as exc:
            raise api_error(
                503,
                "PUBLICATION_OUTCOME_UNKNOWN",
                "The publication outcome is unknown. Check its status before retrying.",
            ) from exc
        except StorageValidationError as exc:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise api_error(422, "INVALID_IMAGE", "Invalid image file.") from exc
        except StorageConfigurationError as exc:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise api_error(
                500, "STORAGE_NOT_CONFIGURED", "Image storage is not configured."
            ) from exc
        except StorageOperationError as exc:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise api_error(502, "IMAGE_UPLOAD_FAILED", "Image upload failed.") from exc
        except Exception:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise

    def update_topic(
        self, topic_id: UUID, user: AuthUser, payload: ForumTopicUpdateRequest
    ) -> ForumTopicResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            topic = repository.get_for_update(topic_id)
            if topic is None:
                raise topic_not_found()
            if topic.user_id != user.id:
                raise api_error(
                    403, "FORBIDDEN", "You do not have permission to perform this action."
                )
            changes = {
                name: (value.value if isinstance(value, ForumCategory) else value)
                for name, value in payload.model_dump(exclude_unset=True).items()
            }
            changes = {
                name: value for name, value in changes.items() if getattr(topic, name) != value
            }
            if changes:
                for name, value in changes.items():
                    setattr(topic, name, value)
                topic.edited_at = datetime.now(UTC)
                session.flush()
                logger.info(
                    "forum_topic_updated",
                    topic_id=str(topic_id),
                    actor_id=str(user.id),
                    fields=sorted(changes),
                )
            row = repository.get_visible(topic_id, user.id)
            assert row is not None
            return ForumTopicResponse(**to_topic_response(row, detail=True))

    def delete_topic(
        self,
        topic_id: UUID,
        user: AuthUser,
        removal_reason: str | None = None,
    ) -> None:
        """Author or moderator soft-deletes a topic; repeating it is a no-op."""
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            topic = repository.get_for_update(topic_id, include_deleted=True)
            if topic is None:
                raise topic_not_found()
            is_author = topic.user_id is not None and topic.user_id == user.id
            if not is_author and not user.is_moderator:
                if topic.deleted_at is not None:
                    raise topic_not_found()
                raise api_error(
                    403, "FORBIDDEN", "You do not have permission to perform this action."
                )
            if topic.deleted_at is not None:
                return
            topic.deleted_at = datetime.now(UTC)
            topic.deleted_by_id = user.id
            session.flush()
            trash_publication_media(
                session,
                self.media_storage_service,
                "forum_topic",
                topic_id,
                reason=PUBLICATION_DELETED if is_author else PUBLICATION_REMOVED,
            )
            if not is_author:
                if self.notification_repository_factory is not None:
                    self.notification_repository_factory(session).create_publication_removed(
                        owner_id=topic.user_id,
                        moderator_id=user.id,
                        target_kind="forum_topic",
                        target_id=topic_id,
                        removal_reason=removal_reason,
                    )
                logger.info(
                    "forum_topic_removed_by_moderator",
                    topic_id=str(topic_id),
                    actor_id=str(user.id),
                )

    def set_pinned(self, topic_id: UUID, user: AuthUser, *, pinned: bool) -> ForumTopicResponse:
        if not user.is_moderator:
            raise api_error(403, "FORBIDDEN", "You do not have permission to perform this action.")
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            topic = repository.get_for_update(topic_id)
            if topic is None:
                raise topic_not_found()
            if topic.is_pinned != pinned:
                topic.is_pinned = pinned
                topic.pinned_at = datetime.now(UTC) if pinned else None
                session.flush()
                logger.info(
                    "forum_topic_pinned" if pinned else "forum_topic_unpinned",
                    topic_id=str(topic_id),
                    actor_id=str(user.id),
                )
            row = repository.get_visible(topic_id, user.id)
            if row is None:
                raise topic_not_found()
            return ForumTopicResponse(**to_topic_response(row, detail=True))

    def _check_create_limit(self, repository: SqlAlchemyForumRepository, user: AuthUser) -> None:
        if user.is_moderator:
            return
        now = datetime.now(UTC)
        count, oldest = repository.count_created_since(user.id, now - CREATE_LIMIT_WINDOW)
        if count < self.settings.forum_topic_create_limit_per_hour:
            return
        retry_after = (
            max(1, int((oldest + CREATE_LIMIT_WINDOW - now).total_seconds()))
            if oldest is not None
            else int(CREATE_LIMIT_WINDOW.total_seconds())
        )
        error = api_error(
            429,
            "FORUM_TOPIC_RATE_LIMITED",
            "You have created a lot of topics recently. Please try again later.",
        )
        error.headers = {"Retry-After": str(retry_after)}
        raise error

    def _upload_photo(
        self,
        *,
        entity_id: UUID,
        content: bytes,
        content_type: str | None,
        filename: str | None,
        journal=None,
    ) -> tuple[str, str | None, list[str]]:
        if self.media_storage_service is None:
            raise api_error(500, "STORAGE_NOT_CONFIGURED", "Image storage is not configured.")
        media = self.media_storage_service.upload_image(
            purpose=UploadPurpose.FORUM_TOPIC,
            entity_id=entity_id,
            content=content,
            content_type=content_type,
            original_filename=filename,
            journal=journal,
        )
        keys = [media.canonical.key]
        thumb_url = None
        if media.thumbnail is not None:
            keys.append(media.thumbnail.key)
            thumb_url = media.thumbnail.url
        return media.canonical.url, thumb_url, keys

    def _cleanup_uploaded_objects(self, keys: list[str]) -> None:
        if self.media_storage_service is None:
            return
        for key in keys:
            try:
                self.media_storage_service.delete_object(key)
            except Exception:  # pragma: no cover
                logger.warning("forum_topic_upload_cleanup_failed", key=key)
