from __future__ import annotations

from datetime import UTC, datetime
from typing import Protocol
from uuid import UUID, uuid4

from structlog import get_logger

from app.core.security import api_error
from app.core.storage import (
    StorageConfigurationError,
    StorageOperationError,
    StorageValidationError,
)
from app.features.auth.domain.models import AuthUser
from app.features.cats.domain.models import CatRecord, CatStatus
from app.features.cats.domain.repositories import CatRepository
from app.features.posts.application.schemas import (
    GenericListResponse,
    PostCreateJSONRequest,
    PostCreateMultipartRequest,
    PostHistoryEntryResponse,
    PostListItem,
    PostResponse,
    PostUpdateJSONRequest,
    PostUpdateMultipartRequest,
    to_post_history_response,
    to_post_page_response,
    to_post_response,
)
from app.features.posts.domain.models import (
    CatObservationStats,
    PostDetailRecord,
    PostSortOrder,
    post_history_snapshot,
    post_history_snapshot_from_values,
)
from app.features.posts.domain.repositories import (
    PostCreateDraft,
    PostPhotoDraft,
    PostRepository,
    PostUpdateDraft,
)
from app.features.users.domain.repositories import UserProfileRepository
from app.infrastructure.db.enums import PostKind
from app.infrastructure.db.session import CommitOutcomeUnknownError, DatabaseSessionManager
from app.infrastructure.publication_operations import PublicationContext
from app.infrastructure.storage.publication_media import (
    PUBLICATION_DELETED,
    PUBLICATION_REMOVED,
    publication_media_keys,
    trash_publication_media,
    trash_replaced_media,
)
from app.infrastructure.storage.service import MediaStorageService, UploadPurpose

logger = get_logger(__name__)


class PostRepositoryFactory(Protocol):
    def __call__(self, session) -> PostRepository: ...


class CatRepositoryFactory(Protocol):
    def __call__(self, session) -> CatRepository: ...


class UserProfileRepositoryFactory(Protocol):
    def __call__(self, session) -> UserProfileRepository: ...


class PostsService:
    def __init__(
        self,
        *,
        db_session_manager: DatabaseSessionManager,
        post_repository_factory: PostRepositoryFactory,
        cat_repository_factory: CatRepositoryFactory,
        user_repository_factory: UserProfileRepositoryFactory,
        media_storage_service: MediaStorageService | None = None,
        notification_repository_factory=None,
    ) -> None:
        self.db_session_manager = db_session_manager
        self.post_repository_factory = post_repository_factory
        self.cat_repository_factory = cat_repository_factory
        self.user_repository_factory = user_repository_factory
        self.media_storage_service = media_storage_service
        self.notification_repository_factory = notification_repository_factory

    def create_post(
        self,
        user: AuthUser,
        payload: PostCreateJSONRequest | PostCreateMultipartRequest,
        *,
        photo_content: bytes | None = None,
        photo_content_type: str | None = None,
        photo_filename: str | None = None,
        publication_context: PublicationContext | None = None,
        photos: list[tuple[bytes, str | None, str | None]] | None = None,
    ) -> PostResponse:
        photo_payloads = list(photos or [])
        if photo_content is not None:
            photo_payloads.insert(0, (photo_content, photo_content_type, photo_filename))
        if not photo_payloads:
            raise api_error(400, "INVALID_PAYLOAD", "At least one photo must be provided.")

        post_id = publication_context.target_id if publication_context else uuid4()
        uploaded_keys: list[str] = []
        photo_url: str | None = None
        thumb_url: str | None = None
        photo_drafts: list[PostPhotoDraft] = []

        try:
            if photo_payloads:
                if len(photo_payloads) > 5:
                    raise api_error(
                        400,
                        "INVALID_PAYLOAD",
                        "Observation posts can include up to 5 photos.",
                    )
                for index, (content, content_type, filename) in enumerate(photo_payloads):
                    photo_id = uuid4()
                    uploaded_url, uploaded_thumb_url, keys = self._upload_post_photo(
                        entity_id=photo_id,
                        content=content,
                        content_type=content_type,
                        filename=filename,
                        journal=publication_context.track_key if publication_context else None,
                    )
                    uploaded_keys.extend(keys)
                    if index == 0:
                        photo_url = uploaded_url
                        thumb_url = uploaded_thumb_url
                    photo_drafts.append(
                        PostPhotoDraft(
                            id=photo_id,
                            photo_url=uploaded_url,
                            thumb_url=uploaded_thumb_url,
                            position=index,
                        )
                    )

            with self.db_session_manager.session_scope() as session:
                if publication_context:
                    publication_context.lock_for_commit(session)
                post_repository = self.post_repository_factory(session)
                cat_repository = self.cat_repository_factory(session)
                location = payload.location

                cat = self._resolve_cat_for_create(cat_repository, user, payload)
                if payload.new_cat is not None or payload.cat_id is None:
                    cat = cat_repository.create(
                        cat=CatRecord(
                            id=cat.id,
                            name=(
                                payload.new_cat.name.strip()
                                if payload.new_cat is not None and payload.new_cat.name
                                else None
                            ),
                            status=(
                                payload.new_cat.status
                                if payload.new_cat is not None
                                else CatStatus.UNKNOWN
                            ),
                            approximate_age_smallyears=None,
                            cover_photo_url=None,
                            canonical_location=cat.canonical_location,
                            first_seen_at=None,
                            last_seen_at=None,
                            total_observations=0,
                            total_contributors=0,
                            total_likes=0,
                            created_by=user.id,
                            is_active=True,
                        )
                    )

                created = post_repository.create(
                    PostCreateDraft(
                        id=post_id,
                        cat_id=cat.id,
                        user_id=user.id,
                        photo_url=photo_url or "",
                        thumb_url=thumb_url,
                        photos=photo_drafts,
                        description=payload.description.strip() if payload.description else None,
                        kind=payload.kind,
                        location_latitude=location.latitude if location is not None else None,
                        location_longitude=location.longitude if location is not None else None,
                        status=payload.status
                        or (payload.new_cat.status if payload.new_cat is not None else None),
                        is_public=payload.is_public,
                    )
                )

                stats = post_repository.recalculate_cat_stats(cat.id)
                self._apply_cat_stats(cat_repository, cat, stats)
                detail = post_repository.get_by_id(created.id, viewer_user_id=user.id)
                if detail is None:
                    raise RuntimeError("Created post could not be loaded.")
                self._notify_friends_if_public(session, detail, was_public=False)
                if publication_context:
                    publication_context.complete(session)
                return to_post_response(detail)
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
                500,
                "STORAGE_NOT_CONFIGURED",
                "Image storage is not configured.",
            ) from exc
        except StorageOperationError as exc:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise api_error(502, "IMAGE_UPLOAD_FAILED", "Image upload failed.") from exc
        except Exception:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise

    def get_post(
        self,
        post_id: UUID,
        *,
        current_user: AuthUser | None = None,
    ) -> PostResponse:
        with self.db_session_manager.session_scope() as session:
            post_repository = self.post_repository_factory(session)
            detail = post_repository.get_by_id(
                post_id,
                include_deleted=False,
                viewer_user_id=current_user.id if current_user is not None else None,
                respect_blocks=True,
            )
            if detail is None or not self._can_view_post(detail, current_user):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
            return to_post_response(detail)

    def delete_post(
        self,
        post_id: UUID,
        user: AuthUser,
        removal_reason: str | None = None,
    ) -> None:
        with self.db_session_manager.session_scope() as session:
            post_repository = self.post_repository_factory(session)
            cat_repository = self.cat_repository_factory(session)
            current = post_repository.get_by_id(
                post_id,
                include_deleted=True,
                viewer_user_id=user.id,
                for_update=True,
            )
            if current is None:
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")

            if current.deleted_at is not None:
                if user.is_moderator or current.user_id == user.id:
                    return
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")

            if not user.is_moderator and current.user_id != user.id:
                raise api_error(
                    403,
                    "FORBIDDEN",
                    "You do not have permission to perform this action.",
                )

            deleted = post_repository.mark_deleted(
                post_id,
                deleted_at=datetime.now(UTC),
                deleted_by=user.id,
            )
            if not deleted:
                return

            post_repository.add_history(
                post_id=post_id,
                actor_id=user.id,
                action="deleted",
                before=post_history_snapshot(current),
                after={"deleted": True, "kind": current.kind.value},
            )
            trash_publication_media(
                session,
                self.media_storage_service,
                "post",
                post_id,
                reason=(PUBLICATION_DELETED if current.user_id == user.id else PUBLICATION_REMOVED),
            )

            stats = post_repository.recalculate_cat_stats(current.cat_id)
            cat = cat_repository.get_by_id(current.cat.id)
            if cat is None:
                raise api_error(404, "CAT_NOT_FOUND", "Cat not found.")
            self._apply_cat_stats(cat_repository, cat, stats)
            if current.user_id != user.id and self.notification_repository_factory is not None:
                self.notification_repository_factory(session).create_publication_removed(
                    owner_id=current.user_id,
                    moderator_id=user.id,
                    target_kind="post",
                    target_id=post_id,
                    removal_reason=removal_reason,
                )
            logger.info(
                "post_deleted",
                post_id=str(post_id),
                actor_id=str(user.id),
                moderator=user.is_moderator,
            )

    def update_post(
        self,
        post_id: UUID,
        user: AuthUser,
        payload: PostUpdateJSONRequest | PostUpdateMultipartRequest,
        *,
        photos: list[tuple[bytes, str | None, str | None]] | None = None,
    ) -> PostResponse:
        """Update only mutable observation fields and atomically record its version."""
        photo_payloads = list(photos or [])
        if len(photo_payloads) > 5:
            raise api_error(
                400,
                "INVALID_PAYLOAD",
                "Observation posts can include up to 5 photos.",
            )

        uploaded_keys: list[str] = []
        replacement_photos: list[PostPhotoDraft] | None = None
        try:
            if photo_payloads:
                # Reject an IDOR before doing externally billed storage work. The
                # post is checked again under a row lock in the mutation transaction.
                with self.db_session_manager.session_scope() as session:
                    existing = self.post_repository_factory(session).get_by_id(
                        post_id,
                        include_deleted=True,
                        viewer_user_id=user.id,
                    )
                    self._require_editable_owner(existing, user)

                replacement_photos = []
                for index, (content, content_type, filename) in enumerate(photo_payloads):
                    photo_id = uuid4()
                    photo_url, thumb_url, keys = self._upload_post_photo(
                        entity_id=photo_id,
                        content=content,
                        content_type=content_type,
                        filename=filename,
                    )
                    uploaded_keys.extend(keys)
                    replacement_photos.append(
                        PostPhotoDraft(
                            id=photo_id,
                            photo_url=photo_url,
                            thumb_url=thumb_url,
                            position=index,
                        )
                    )
            with self.db_session_manager.session_scope() as session:
                post_repository = self.post_repository_factory(session)
                current = post_repository.get_by_id(
                    post_id,
                    include_deleted=True,
                    viewer_user_id=user.id,
                    for_update=True,
                )
                self._require_editable_owner(current, user)
                assert current is not None

                before = post_history_snapshot(current)
                location = (
                    payload.location if "location" in payload.model_fields_set else current.location
                )
                kind = payload.kind if "kind" in payload.model_fields_set else current.kind
                if kind == PostKind.NEEDS_HELP and location is None:
                    raise api_error(
                        422,
                        "VALIDATION_ERROR",
                        "Location is required for needs-help observations.",
                        details={"location": ["required_for_needs_help"]},
                    )
                description = (
                    (payload.description.strip() if payload.description else None)
                    if "description" in payload.model_fields_set
                    else current.description
                )
                if kind == PostKind.NEEDS_HELP and not (description and description.strip()):
                    raise api_error(
                        422,
                        "VALIDATION_ERROR",
                        "Help details are required for cat needs help posts.",
                        details={"description": ["required_for_needs_help"]},
                    )
                draft = PostUpdateDraft(
                    description=description,
                    kind=kind,
                    location_latitude=location.latitude if location is not None else None,
                    location_longitude=location.longitude if location is not None else None,
                    status=(
                        payload.status if "status" in payload.model_fields_set else current.status
                    ),
                    is_public=(
                        payload.is_public
                        if "is_public" in payload.model_fields_set
                        else current.is_public
                    ),
                    photos=replacement_photos,
                )
                proposed = post_history_snapshot_from_values(
                    description=draft.description,
                    kind=draft.kind.value,
                    status=draft.status.value if draft.status is not None else None,
                    location_latitude=draft.location_latitude,
                    location_longitude=draft.location_longitude,
                    is_public=draft.is_public,
                    photo_urls=(
                        [photo.photo_url for photo in draft.photos]
                        if draft.photos is not None
                        else current.photo_urls
                    ),
                )
                if before == proposed:
                    return to_post_response(current)

                media_before = (
                    publication_media_keys(session, self.media_storage_service, "post", post_id)
                    if replacement_photos is not None
                    else set()
                )
                updated = post_repository.update(post_id, draft)
                if replacement_photos is not None:
                    trash_replaced_media(
                        session, self.media_storage_service, "post", post_id, before=media_before
                    )
                if location is not None and location != current.location:
                    # DEV-GAP-01: a location added (or set) by an edit locates a
                    # cat that this post created and that still has no location,
                    # in the same transaction. Never moves a located cat.
                    self.cat_repository_factory(session).set_canonical_location_if_missing(
                        current.cat_id,
                        location,
                        originating_post_id=post_id,
                    )
                after = post_history_snapshot(updated)
                post_repository.add_history(
                    post_id=post_id,
                    actor_id=user.id,
                    action="edited",
                    before=before,
                    after=after,
                )
                audited = post_repository.get_by_id(
                    post_id,
                    include_deleted=False,
                    viewer_user_id=user.id,
                )
                if audited is None:
                    raise RuntimeError("Updated post could not be loaded after audit write.")
                # A private post made public reaches the author's friends now (FRIENDS.md).
                self._notify_friends_if_public(
                    session, audited, was_public=self._can_view_post(current, None)
                )
                return to_post_response(audited)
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
                500,
                "STORAGE_NOT_CONFIGURED",
                "Image storage is not configured.",
            ) from exc
        except StorageOperationError as exc:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise api_error(502, "IMAGE_UPLOAD_FAILED", "Image upload failed.") from exc
        except Exception:
            self._cleanup_uploaded_objects(uploaded_keys)
            raise

    def get_post_history(
        self,
        post_id: UUID,
        *,
        current_user: AuthUser,
    ) -> list[PostHistoryEntryResponse]:
        if not current_user.is_moderator:
            raise api_error(
                403,
                "FORBIDDEN",
                "You do not have permission to perform this action.",
            )
        with self.db_session_manager.session_scope() as session:
            post_repository = self.post_repository_factory(session)
            post = post_repository.get_by_id(
                post_id,
                include_deleted=True,
                viewer_user_id=current_user.id,
            )
            if post is None:
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
            return to_post_history_response(post_repository.list_history(post_id))

    def list_posts_by_user(
        self,
        user_id: UUID,
        *,
        current_user: AuthUser | None = None,
        limit: int = 20,
        cursor: str | None = None,
        sort: PostSortOrder = PostSortOrder.LATEST,
        kind: PostKind | None = None,
    ) -> GenericListResponse[PostListItem]:
        with self.db_session_manager.session_scope() as session:
            user_repository = self.user_repository_factory(session)
            target_user = user_repository.get_by_id(user_id)
            if target_user is None or not target_user.is_active:
                raise api_error(404, "USER_NOT_FOUND", "User not found.")

            is_owner_or_moderator = bool(
                current_user is not None
                and (current_user.is_moderator or current_user.id == user_id)
            )
            if not is_owner_or_moderator and not target_user.allow_public_activity_view:
                raise api_error(
                    403,
                    "ACTIVITY_PRIVATE",
                    "This user does not allow public activity viewing.",
                )

            include_private = bool(
                current_user is not None
                and (current_user.is_moderator or current_user.id == user_id)
            )
            post_repository = self.post_repository_factory(session)
            page = post_repository.list_for_user(
                user_id,
                limit=limit,
                cursor=cursor,
                sort=sort,
                include_private=include_private,
                require_visible_cat=not include_private,
                viewer_user_id=current_user.id if current_user is not None else None,
                kind=kind,
            )
            return to_post_page_response(page)

    def save_post(self, post_id: UUID, user: AuthUser) -> None:
        """Adds another user's visible cat post to the user's saved posts (idempotent)."""
        with self.db_session_manager.session_scope() as session:
            post_repository = self.post_repository_factory(session)
            post = post_repository.get_by_id(
                post_id,
                include_deleted=False,
                viewer_user_id=user.id,
                respect_blocks=True,
            )
            if post is None:
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
            # Own posts first, so the author always gets this reason (even for a private or
            # Needs-help post of theirs).
            if post.user_id == user.id:
                raise api_error(422, "CANNOT_SAVE_OWN_POST", "You cannot save your own post.")
            # Only publicly visible posts: the saved list shows nothing else, so a moderator
            # must not be able to save a private or hidden-cat post that would never appear.
            if not self._can_view_post(post, None):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
            if post.kind != PostKind.OBSERVATION:
                raise api_error(422, "POST_NOT_SAVEABLE", "Only cat posts can be saved.")
            post_repository.save_post(post_id, user.id)
            logger.info("post_saved", post_id=str(post_id), actor_id=str(user.id))

    def unsave_post(self, post_id: UUID, user: AuthUser) -> None:
        """Removes a post from the user's saved posts. Removing an unsaved or deleted post
        succeeds, so the button never gets stuck."""
        with self.db_session_manager.session_scope() as session:
            self.post_repository_factory(session).unsave_post(post_id, user.id)

    def list_saved_posts(
        self,
        user: AuthUser,
        *,
        limit: int = 20,
        cursor: str | None = None,
    ) -> GenericListResponse[PostListItem]:
        with self.db_session_manager.session_scope() as session:
            page = self.post_repository_factory(session).list_saved(
                user.id, limit=limit, cursor=cursor
            )
            return to_post_page_response(page)

    def list_posts_by_cat(
        self,
        cat_id: UUID,
        *,
        current_user: AuthUser | None = None,
        limit: int = 20,
        cursor: str | None = None,
        sort: PostSortOrder = PostSortOrder.LATEST,
    ) -> GenericListResponse[PostListItem]:
        with self.db_session_manager.session_scope() as session:
            cat_repository = self.cat_repository_factory(session)
            cat = cat_repository.get_by_id(cat_id)
            if (
                cat is None
                or cat.deleted_at is not None
                or not cat.is_active
                or cat.merged_into is not None
            ):
                raise api_error(404, "CAT_NOT_FOUND", "Cat not found.")

            include_private = bool(current_user is not None and current_user.is_moderator)
            post_repository = self.post_repository_factory(session)
            page = post_repository.list_for_cat(
                cat_id,
                limit=limit,
                cursor=cursor,
                sort=sort,
                include_private=include_private,
                require_visible_cat=not include_private,
                viewer_user_id=current_user.id if current_user is not None else None,
            )
            return to_post_page_response(page)

    def _resolve_cat_for_create(
        self,
        cat_repository: CatRepository,
        user: AuthUser,
        payload: PostCreateJSONRequest | PostCreateMultipartRequest,
    ) -> CatRecord:
        if payload.cat_id is not None:
            cat = cat_repository.get_by_id(payload.cat_id)
            if (
                cat is None
                or cat.deleted_at is not None
                or not cat.is_active
                or cat.merged_into is not None
            ):
                raise api_error(404, "CAT_NOT_FOUND", "Cat not found.")
            return cat

        # Cat matching is intentionally no longer part of the observation flow.
        # Keep the legacy fields optional for older clients, but create an
        # unnamed cat record automatically when neither is supplied.
        if payload.new_cat is None:
            return CatRecord(
                id=uuid4(),
                name=None,
                status=CatStatus.UNKNOWN,
                approximate_age_smallyears=None,
                cover_photo_url=None,
                canonical_location=payload.location,
                first_seen_at=None,
                last_seen_at=None,
                total_observations=0,
                total_contributors=0,
                total_likes=0,
                created_by=user.id,
                is_active=True,
            )

        return CatRecord(
            id=uuid4(),
            name=payload.new_cat.name.strip() if payload.new_cat.name else None,
            status=payload.new_cat.status,
            approximate_age_smallyears=None,
            cover_photo_url=None,
            # A named new cat is still created from this publication, so its
            # canonical location follows the publication point unless the
            # client supplies an explicit one (API.md, POST /posts new_cat).
            canonical_location=(
                payload.new_cat.canonical_location
                if payload.new_cat.canonical_location is not None
                else payload.location
            ),
            first_seen_at=None,
            last_seen_at=None,
            total_observations=0,
            total_contributors=0,
            total_likes=0,
            created_by=user.id,
            is_active=True,
        )

    def _apply_cat_stats(
        self,
        cat_repository: CatRepository,
        cat: CatRecord,
        stats: CatObservationStats,
    ) -> None:
        cat.first_seen_at = stats.first_seen_at
        cat.last_seen_at = stats.last_seen_at
        cat.total_observations = stats.total_observations
        cat.total_contributors = stats.total_contributors
        cat.total_likes = stats.total_likes
        cat_repository.save(cat)

    @staticmethod
    def _require_editable_owner(post: PostDetailRecord | None, user: AuthUser) -> None:
        if post is None or post.deleted_at is not None:
            raise api_error(404, "POST_NOT_FOUND", "Post not found.")
        if post.user_id != user.id:
            raise api_error(
                403,
                "FORBIDDEN",
                "You do not have permission to perform this action.",
            )

    def _upload_post_photo(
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
            purpose=UploadPurpose.POST_OBSERVATION,
            entity_id=entity_id,
            content=content,
            content_type=content_type,
            original_filename=filename,
            journal=journal,
        )
        uploaded_keys = [media.canonical.key]
        thumb_url = None
        if media.thumbnail is not None:
            uploaded_keys.append(media.thumbnail.key)
            thumb_url = media.thumbnail.url
        return media.canonical.url, thumb_url, uploaded_keys

    def _cleanup_uploaded_objects(self, keys: list[str]) -> None:
        if self.media_storage_service is None:
            return
        for key in keys:
            try:
                self.media_storage_service.delete_object(key)
            except Exception:  # pragma: no cover - best-effort cleanup
                logger.warning("post_upload_cleanup_failed", key=key)

    def _notify_friends_if_public(
        self, session, post: PostDetailRecord, *, was_public: bool
    ) -> None:
        """Friend post notices for a post that has just become visible to everyone (created
        public, or made public by an edit). Same transaction as the post (docs/FRIENDS.md)."""
        if (
            self.notification_repository_factory is None
            or post.user_id is None
            or was_public
            or not self._can_view_post(post, None)
        ):
            return
        self.notification_repository_factory(session).create_friend_post_events(
            author_id=post.user_id, target_kind="post", target_id=post.id
        )

    @staticmethod
    def _can_view_post(post: PostDetailRecord, current_user: AuthUser | None) -> bool:
        if current_user is not None and current_user.is_moderator:
            return True
        if current_user is not None and post.user_id == current_user.id:
            return True

        cat_visible = (
            post.cat.deleted_at is None and post.cat.is_active and post.cat.merged_into is None
        )
        return post.is_public and cat_visible
