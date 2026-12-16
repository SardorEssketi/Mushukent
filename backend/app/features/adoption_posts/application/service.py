from __future__ import annotations

from datetime import UTC, datetime
from typing import Protocol
from uuid import UUID, uuid4

from structlog import get_logger

from app.core.phone import UzbekPhoneNumberError, normalize_uzbek_phone_number
from app.core.security import api_error
from app.core.storage import (
    StorageConfigurationError,
    StorageOperationError,
    StorageValidationError,
)
from app.features.adoption_posts.application.schemas import (
    AdoptionFollowUpAnswer,
    AdoptionFollowUpItem,
    AdoptionPostCreateRequest,
    AdoptionPostListItem,
    AdoptionPostResponse,
    AdoptionPostUpdateRequest,
    AdoptionResolutionRequest,
    contact_is_available,
    to_adoption_post_page_response,
    to_adoption_post_response,
)
from app.features.adoption_posts.domain.models import (
    AdoptionPostCreateDraft,
    AdoptionPostPhotoDraft,
    AdoptionPostUpdateDraft,
)
from app.features.adoption_posts.domain.repositories import AdoptionPostRepository
from app.features.auth.domain.models import AuthUser
from app.features.contact_reveal.schemas import ContactRevealResponse
from app.features.contact_reveal.service import (
    KIND_ADOPTION,
    MODE_EXPLICIT,
    ContactRevealLimitExceeded,
    RevealRequest,
    contact_consent_refused,
    contact_consent_version,
    limit_exceeded_error,
    record_reveal,
    resolve_detail_contact,
)
from app.features.posts.application.schemas import GenericListResponse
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


class AdoptionPostRepositoryFactory(Protocol):
    def __call__(self, session) -> AdoptionPostRepository: ...


class AdoptionPostsService:
    def __init__(
        self,
        *,
        db_session_manager: DatabaseSessionManager,
        repository_factory: AdoptionPostRepositoryFactory,
        media_storage_service: MediaStorageService | None = None,
        notification_repository_factory=None,
    ) -> None:
        self.db_session_manager = db_session_manager
        self.repository_factory = repository_factory
        self.media_storage_service = media_storage_service
        self.notification_repository_factory = notification_repository_factory

    def create_adoption_post(
        self,
        user: AuthUser,
        payload: AdoptionPostCreateRequest,
        *,
        photos: list[tuple[bytes, str | None, str | None]],
        publication_context: PublicationContext | None = None,
        reveal_mode: bool = False,
    ) -> AdoptionPostResponse:
        phone = user.phone_number.strip() if user.phone_number else ""
        if not phone:
            raise api_error(
                403,
                "PHONE_NUMBER_REQUIRED",
                "Add a phone number to your profile before posting an adoption.",
            )
        try:
            phone = normalize_uzbek_phone_number(phone)
        except UzbekPhoneNumberError as exc:
            raise api_error(
                422,
                "INVALID_PHONE_NUMBER",
                "Use Uzbekistan phone format: +998 XX XXX XXXX.",
            ) from exc
        # The profile phone is the consent (the current client names the number above Publish).
        # An explicit refusal from an older client's unticked checkbox is never overridden.
        consent = payload.owner_contact_consent
        if contact_consent_refused(consent):
            raise api_error(
                422,
                "CONTACT_CONSENT_REQUIRED",
                "An adoption post shares your profile phone with signed-in users;"
                " it cannot be posted with sharing refused.",
            )
        if not photos:
            raise api_error(400, "INVALID_PAYLOAD", "At least one photo is required.")
        if len(photos) > 5:
            raise api_error(400, "INVALID_PAYLOAD", "Adoption posts can include up to 5 photos.")

        adoption_post_id = publication_context.target_id if publication_context else uuid4()
        uploaded_keys: list[str] = []
        photo_drafts: list[AdoptionPostPhotoDraft] = []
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
                photo_drafts.append(
                    AdoptionPostPhotoDraft(
                        id=photo_id,
                        photo_url=photo_url,
                        thumb_url=thumb_url,
                        position=index,
                    )
                )

            with self.db_session_manager.session_scope() as session:
                if publication_context:
                    publication_context.lock_for_commit(session)
                repository = self.repository_factory(session)
                created = repository.create(
                    AdoptionPostCreateDraft(
                        id=adoption_post_id,
                        user_id=user.id,
                        pet_name=payload.pet_name.strip(),
                        owner_phone_number=phone,
                        owner_telegram_username=user.telegram_username,
                        owner_phone_publication_consent=True,
                        contact_consent_version=contact_consent_version(
                            consent, reveal_mode=reveal_mode
                        ),
                        additional_info=(
                            payload.additional_info.strip() if payload.additional_info else None
                        ),
                        photos=photo_drafts,
                    )
                )
                if self.notification_repository_factory is not None:
                    # The owner's friends (docs/FRIENDS.md), same transaction as the listing.
                    self.notification_repository_factory(session).create_friend_post_events(
                        author_id=user.id, target_kind="adoption_post", target_id=created.id
                    )
                if publication_context:
                    publication_context.complete(session)
                return to_adoption_post_response(created)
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

    def get_adoption_post(
        self,
        adoption_post_id: UUID,
        user: AuthUser | None = None,
        *,
        reveal_mode: bool = False,
    ) -> AdoptionPostResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            item = repository.get_by_id(
                adoption_post_id,
                viewer_user_id=user.id if user is not None else None,
                respect_blocks=True,
            )
            if item is None:
                raise api_error(404, "ADOPTION_POST_NOT_FOUND", "Adoption post not found.")
            # See docs/CONTACT_PRIVACY.md for who may receive contact details here.
            include_contact = resolve_detail_contact(
                session,
                kind=KIND_ADOPTION,
                post_id=item.id,
                owner_id=item.user_id,
                viewer_id=user.id if user is not None else None,
                contact_available=contact_is_available(item),
                reveal_mode=reveal_mode,
            )
            response = to_adoption_post_response(item, include_contact=include_contact)
            if item.is_resolved and (user is None or user.id != item.user_id):
                return response.model_copy(
                    update={"owner_phone_number": None, "owner_telegram_username": None}
                )
            return response

    def reveal_contact(self, adoption_post_id: UUID, user: AuthUser) -> ContactRevealResponse:
        with self.db_session_manager.session_scope() as session:
            item = self.repository_factory(session).get_by_id(
                adoption_post_id, viewer_user_id=user.id, respect_blocks=True
            )
            if item is None or not contact_is_available(item):
                raise api_error(404, "ADOPTION_POST_NOT_ACTIVE", "Active adoption post not found.")
            if item.user_id == user.id:
                raise api_error(403, "CONTACT_OWNER_FORBIDDEN", "You own this adoption post.")
            try:
                record_reveal(
                    session,
                    RevealRequest(
                        user_id=user.id,
                        kind=KIND_ADOPTION,
                        post_id=item.id,
                        owner_id=item.user_id,
                        mode=MODE_EXPLICIT,
                    ),
                )
            except ContactRevealLimitExceeded as exc:
                raise limit_exceeded_error(exc) from exc
            return ContactRevealResponse(
                phone_number=item.owner_phone_number,
                telegram_username=item.owner_telegram_username,
            )

    def update_adoption_post(
        self,
        adoption_post_id: UUID,
        user: AuthUser,
        payload: AdoptionPostUpdateRequest,
        *,
        photos: list[tuple[bytes, str | None, str | None]] | None = None,
    ) -> AdoptionPostResponse:
        photo_payloads = list(photos or [])
        if len(photo_payloads) > 5:
            raise api_error(400, "INVALID_PAYLOAD", "Adoption posts can include up to 5 photos.")
        uploaded_keys: list[str] = []
        replacement_photos: list[AdoptionPostPhotoDraft] | None = None
        try:
            with self.db_session_manager.session_scope() as session:
                existing = self.repository_factory(session).get_by_id(adoption_post_id)
                self._require_owner(existing, user)
            assert existing is not None

            for index, (content, content_type, filename) in enumerate(photo_payloads):
                photo_id = uuid4()
                photo_url, thumb_url, keys = self._upload_photo(
                    entity_id=photo_id,
                    content=content,
                    content_type=content_type,
                    filename=filename,
                )
                uploaded_keys.extend(keys)
                if replacement_photos is None:
                    replacement_photos = []
                replacement_photos.append(
                    AdoptionPostPhotoDraft(
                        id=photo_id,
                        photo_url=photo_url,
                        thumb_url=thumb_url,
                        position=index,
                    )
                )

            phone = existing.owner_phone_number
            if "owner_phone_number" in payload.model_fields_set:
                try:
                    phone = normalize_uzbek_phone_number(payload.owner_phone_number or "")
                except UzbekPhoneNumberError as exc:
                    raise api_error(
                        422,
                        "INVALID_PHONE_NUMBER",
                        "Use Uzbekistan phone format: +998 XX XXX XXXX.",
                    ) from exc
            telegram = existing.owner_telegram_username
            if "owner_telegram_username" in payload.model_fields_set:
                telegram = (
                    payload.owner_telegram_username.removeprefix("@") or None
                    if payload.owner_telegram_username is not None
                    else None
                )
            pet_name = (
                payload.pet_name if "pet_name" in payload.model_fields_set else existing.pet_name
            )
            additional_info = (
                payload.additional_info or None
                if "additional_info" in payload.model_fields_set
                else existing.additional_info
            )

            with self.db_session_manager.session_scope() as session:
                repository = self.repository_factory(session)
                current = repository.get_by_id(adoption_post_id, for_update=True)
                self._require_owner(current, user)
                media_before = (
                    publication_media_keys(
                        session, self.media_storage_service, "adoption_post", adoption_post_id
                    )
                    if replacement_photos is not None
                    else set()
                )
                updated = repository.update(
                    adoption_post_id,
                    AdoptionPostUpdateDraft(
                        pet_name=pet_name,
                        owner_phone_number=phone,
                        owner_telegram_username=telegram,
                        additional_info=additional_info,
                        photos=replacement_photos,
                        updated_at=datetime.now(UTC),
                    ),
                )
                if replacement_photos is not None:
                    trash_replaced_media(
                        session,
                        self.media_storage_service,
                        "adoption_post",
                        adoption_post_id,
                        before=media_before,
                    )
                return to_adoption_post_response(updated)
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

    def delete_adoption_post(
        self,
        adoption_post_id: UUID,
        user: AuthUser,
        removal_reason: str | None = None,
    ) -> None:
        """Owner or moderator soft-deletes an adoption post; repeating it is a no-op."""
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            current = repository.get_by_id(adoption_post_id, for_update=True, include_deleted=True)
            if current is None or not user.is_moderator:
                self._require_owner(current, user)
            assert current is not None
            if current.deleted_at is not None:
                return
            repository.soft_delete(adoption_post_id, datetime.now(UTC), deleted_by_id=user.id)
            trash_publication_media(
                session,
                self.media_storage_service,
                "adoption_post",
                adoption_post_id,
                reason=(PUBLICATION_DELETED if current.user_id == user.id else PUBLICATION_REMOVED),
            )
            if current.user_id != user.id:
                if self.notification_repository_factory is not None:
                    self.notification_repository_factory(session).create_publication_removed(
                        owner_id=current.user_id,
                        moderator_id=user.id,
                        target_kind="adoption_post",
                        target_id=adoption_post_id,
                        removal_reason=removal_reason,
                    )
                logger.info(
                    "adoption_post_removed_by_moderator",
                    adoption_post_id=str(adoption_post_id),
                    actor_id=str(user.id),
                )

    def set_resolution(
        self, adoption_post_id: UUID, user: AuthUser, payload: AdoptionResolutionRequest
    ) -> AdoptionPostResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            current = repository.get_by_id(adoption_post_id, for_update=True)
            self._require_owner(current, user)
            updated = repository.set_resolution(
                adoption_post_id,
                is_resolved=payload.is_resolved,
                changed_at=datetime.now(UTC),
            )
            return to_adoption_post_response(updated)

    def contact_owner(self, adoption_post_id: UUID, user: AuthUser) -> None:
        with self.db_session_manager.session_scope() as session:
            try:
                recorded = self.repository_factory(session).record_contact(
                    adoption_post_id, user.id
                )
            except PermissionError as exc:
                raise api_error(
                    403, "CONTACT_OWNER_FORBIDDEN", "You own this adoption post."
                ) from exc
            if not recorded:
                raise api_error(404, "ADOPTION_POST_NOT_ACTIVE", "Active adoption post not found.")

    def list_due_follow_ups(self, user: AuthUser) -> list[AdoptionFollowUpItem]:
        with self.db_session_manager.session_scope() as session:
            records = self.repository_factory(session).list_due_follow_ups(
                user.id, datetime.now(UTC)
            )
            return [
                AdoptionFollowUpItem.model_validate(item, from_attributes=True) for item in records
            ]

    def answer_follow_up(
        self, follow_up_id: UUID, user: AuthUser, payload: AdoptionFollowUpAnswer
    ) -> AdoptionPostResponse:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            result, post_id = repository.answer_follow_up(
                follow_up_id, user.id, payload.answer == "yes", datetime.now(UTC)
            )
            if result == "not_found":
                raise api_error(404, "FOLLOW_UP_NOT_FOUND", "Adoption follow-up not found.")
            if result == "forbidden":
                raise api_error(
                    403, "FOLLOW_UP_FORBIDDEN", "Only the owner can answer this follow-up."
                )
            if result == "completed":
                raise api_error(409, "FOLLOW_UP_COMPLETED", "This follow-up was already answered.")
            if result == "not_due":
                raise api_error(409, "FOLLOW_UP_NOT_DUE", "This follow-up is not due yet.")
            if result != "answered" or post_id is None:
                raise api_error(
                    409, "ADOPTION_POST_NOT_ACTIVE", "Adoption post is no longer active."
                )
            item = repository.get_by_id(post_id, viewer_user_id=user.id)
            if item is None:
                raise RuntimeError("Answered adoption post could not be loaded.")
            return to_adoption_post_response(item)

    def list_my_adoption_posts(
        self, user: AuthUser, *, limit: int = 20, cursor: str | None = None
    ) -> GenericListResponse[AdoptionPostListItem]:
        with self.db_session_manager.session_scope() as session:
            try:
                page = self.repository_factory(session).list_owned(
                    user.id, limit=limit, cursor=cursor
                )
            except ValueError as exc:
                raise api_error(422, "VALIDATION_ERROR", "Invalid cursor.") from exc
            return to_adoption_post_page_response(page)

    @staticmethod
    def _require_owner(item, user: AuthUser) -> None:
        if item is None:
            raise api_error(404, "ADOPTION_POST_NOT_FOUND", "Adoption post not found.")
        if item.user_id != user.id:
            raise api_error(403, "ADOPTION_POST_FORBIDDEN", "Only the owner may change this post.")

    def list_adoption_posts(
        self,
        *,
        limit: int = 20,
        cursor: str | None = None,
        viewer: AuthUser | None = None,
    ) -> GenericListResponse[AdoptionPostListItem]:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            try:
                page = repository.list_public(
                    limit=limit,
                    cursor=cursor,
                    viewer_user_id=viewer.id if viewer is not None else None,
                )
            except ValueError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"cursor": ["invalid"]},
                ) from exc
            return to_adoption_post_page_response(page)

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
            purpose=UploadPurpose.ADOPTION,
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
            except Exception:  # pragma: no cover
                logger.warning("adoption_post_upload_cleanup_failed", key=key)
