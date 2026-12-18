from __future__ import annotations

from collections import Counter
from datetime import UTC, datetime
from typing import Protocol
from uuid import UUID

from sqlalchemy import (
    Integer,
    Text,
    and_,
    cast,
    column,
    delete,
    func,
    or_,
    select,
    union,
    update,
    values,
)
from sqlalchemy.dialects.postgresql import UUID as PGUUID
from sqlalchemy.dialects.postgresql import insert as pg_insert
from structlog import get_logger

from app.core.phone import UzbekPhoneNumberError, normalize_uzbek_phone_number
from app.core.security import api_error
from app.core.storage import (
    StorageConfigurationError,
    StorageOperationError,
    StorageValidationError,
)
from app.features.auth.application.schemas import (
    CURRENT_PRIVACY_VERSION,
    CURRENT_TERMS_VERSION,
    legal_acceptance_required,
)
from app.features.auth.domain.models import AuthUser
from app.features.auth.infrastructure.email import AccountDeletionConfirmationSender
from app.features.auth.infrastructure.tokens import JoseAccountDeletionTokenService
from app.features.users.application.schemas import BlockedUser, UserProfile, UserPublic, UserUpdate
from app.features.users.domain.repositories import UserProfileRepository
from app.infrastructure.analytics_deletion import enqueue_analytics_deletion
from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager
from app.infrastructure.repositories.friendships import (
    delete_all_for_user as delete_friendships_for_user,
)
from app.infrastructure.repositories.friendships import (
    friend_count,
    friendship_status,
    lock_pair,
    sever,
)
from app.infrastructure.storage.deletion_jobs import enqueue_media_deletions
from app.infrastructure.storage.service import MediaStorageService, UploadPurpose

logger = get_logger(__name__)


class UserProfileRepositoryFactory(Protocol):
    def __call__(self, session) -> UserProfileRepository: ...


def _is_suspended(session, user_id: UUID) -> bool:
    """A moderator suspended the account (it is inactive but not a deletion tombstone)."""
    return (
        session.scalar(select(schema.User.suspended_at).where(schema.User.id == user_id))
        is not None
    )


class UsersService:
    def __init__(
        self,
        *,
        db_session_manager: DatabaseSessionManager,
        repository_factory: UserProfileRepositoryFactory,
        media_storage_service: MediaStorageService | None = None,
        account_deletion_token_service: JoseAccountDeletionTokenService | None = None,
        account_deletion_email_sender: AccountDeletionConfirmationSender | None = None,
    ) -> None:
        self.db_session_manager = db_session_manager
        self.repository_factory = repository_factory
        self.media_storage_service = media_storage_service
        self.account_deletion_token_service = account_deletion_token_service
        self.account_deletion_email_sender = account_deletion_email_sender

    def get_me(self, user: AuthUser) -> UserProfile:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            profile = repository.get_by_id(user.id)
            if profile is None or not profile.is_active:
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")

            return self._build_self_profile(repository, profile)

    def get_public_profile(self, user_id: UUID, viewer: AuthUser | None = None) -> UserPublic:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_id(user_id)
            if user is None or not user.is_active:
                raise api_error(404, "USER_NOT_FOUND", "User not found.")

            observation_count = repository.count_observations(user.id)
            return UserPublic(
                id=user.id,
                name=user.name,
                avatar_url=user.avatar_url,
                bio=user.bio,
                registered_at=user.registered_at,
                observation_count=observation_count,
                total_likes_received=repository.count_likes_received(user.id),
                comment_count=repository.count_comments(
                    user.id,
                    include_private=viewer is not None
                    and (viewer.is_moderator or viewer.id == user.id),
                    viewer_user_id=viewer.id if viewer is not None else None,
                ),
                allow_public_activity_view=user.allow_public_activity_view,
                is_blocked_by_viewer=viewer is not None
                and session.scalar(
                    select(schema.UserBlock.id).where(
                        schema.UserBlock.blocker_id == viewer.id,
                        schema.UserBlock.blocked_id == user.id,
                    )
                )
                is not None,
                friend_count=friend_count(session, user.id),
                friendship_status=(
                    friendship_status(session, viewer.id, user.id)
                    if viewer is not None and viewer.id != user.id
                    else None
                ),
            )

    def update_me(self, user: AuthUser, payload: UserUpdate) -> UserProfile:
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            current = repository.get_by_id(user.id)
            if current is None or not current.is_active:
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")

            if payload.name is not None:
                current.name = payload.name.strip()
            if payload.bio is not None:
                current.bio = payload.bio.strip()
            if payload.phone_number is not None:
                try:
                    current.phone_number = (
                        normalize_uzbek_phone_number(payload.phone_number)
                        if payload.phone_number.strip()
                        else None
                    )
                except UzbekPhoneNumberError as exc:
                    raise api_error(
                        422,
                        "INVALID_PHONE_NUMBER",
                        "Use Uzbekistan phone format: +998 XX XXX XXXX.",
                    ) from exc
            if payload.telegram_username is not None:
                current.telegram_username = (
                    payload.telegram_username.strip().removeprefix("@") or None
                )
            if payload.preferred_language is not None:
                current.preferred_language = payload.preferred_language
            if payload.allow_public_activity_view is not None:
                current.allow_public_activity_view = payload.allow_public_activity_view

            updated = repository.save(current)
            return self._build_self_profile(repository, updated)

    def delete_me(self, user: AuthUser, *, allow_suspended: bool = False) -> None:
        """Delete the account. ``allow_suspended``: the emailed link also works for an account a
        moderator suspended (SEC-06); the app's own route needs an active session."""
        media_urls: list[str | None] = []
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            current = repository.get_by_id(user.id)
            if current is None or not (
                current.is_active or (allow_suspended and _is_suspended(session, user.id))
            ):
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")

            now = datetime.now(UTC)
            media_urls.append(current.avatar_url)
            user_model = session.get(schema.User, user.id)
            if user_model is None:
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")

            self._lock_affected_publications(session, user.id)
            # After the publication locks (the order every deletion uses, so two deletions cannot
            # deadlock): a friend request or acceptance involving this account holds a share lock
            # on the user row, so it either finishes before this deletion or sees the account
            # gone. NO KEY UPDATE conflicts with that share lock but not with the key-share locks
            # foreign-key checks of other deletions take on this row.
            session.execute(
                select(schema.User.id)
                .where(schema.User.id == user.id)
                .with_for_update(key_share=True)
            )
            post_rows = session.scalars(
                select(schema.Post).where(schema.Post.user_id == user.id)
            ).all()
            owned_post_ids = {post.id for post in post_rows}
            for post in post_rows:
                media_urls.extend([post.photo_url, post.thumb_url])
                media_urls.extend(photo.photo_url for photo in post.photos)
                media_urls.extend(photo.thumb_url for photo in post.photos)
                post.user_id = None
                post.description = None
                post.photo_url = f"deleted://post/{post.id}"
                post.thumb_url = None
                post.is_public = False
                post.deleted_at = post.deleted_at or now
                for photo in post.photos:
                    photo.photo_url = f"deleted://post-photo/{photo.id}"
                    photo.thumb_url = None

            history_filter = schema.PostHistory.actor_id == user.id
            if owned_post_ids:
                history_filter = or_(
                    history_filter,
                    schema.PostHistory.post_id.in_(owned_post_ids),
                )
            history_rows = session.scalars(select(schema.PostHistory).where(history_filter)).all()
            for history in history_rows:
                if history.post_id in owned_post_ids:
                    media_urls.extend(self._history_photo_urls(history.before))
                    media_urls.extend(self._history_photo_urls(history.after))
                    history.before = self._redact_post_history_snapshot(history.before)
                    history.after = self._redact_post_history_snapshot(history.after)
                if history.actor_id == user.id:
                    history.actor_id = None

            self._delete_account_comments(session, user.id, now)
            session.execute(
                schema.Comment.__table__.update()
                .where(schema.Comment.deleted_by_id == user.id)
                .values(deleted_by_id=None)
            )
            for removed_model in (schema.LostPet, schema.AdoptionPost, schema.ForumTopic):
                session.execute(
                    update(removed_model)
                    .where(removed_model.deleted_by_id == user.id)
                    .values(deleted_by_id=None)
                    .execution_options(synchronize_session=False)
                )

            lost_pet_rows = session.scalars(
                select(schema.LostPet).options().where(schema.LostPet.user_id == user.id)
            ).all()
            for lost_pet in lost_pet_rows:
                media_urls.extend(photo.photo_url for photo in lost_pet.photos)
                media_urls.extend(photo.thumb_url for photo in lost_pet.photos)
                lost_pet.user_id = None
                lost_pet.owner_phone_number = "[deleted]"
                lost_pet.owner_telegram_username = None
                lost_pet.owner_phone_publication_consent = False
                lost_pet.additional_info = None
                lost_pet.is_public = False
                lost_pet.deleted_at = lost_pet.deleted_at or now
                for photo in lost_pet.photos:
                    photo.photo_url = f"deleted://lost-pet/{photo.id}"
                    photo.thumb_url = None

            session.execute(
                delete(schema.LostPetFollowUp).where(
                    schema.LostPetFollowUp.owner_id == user.id,
                    schema.LostPetFollowUp.completed_at.is_(None),
                )
            )
            session.execute(
                update(schema.LostPetFollowUp)
                .where(schema.LostPetFollowUp.owner_id == user.id)
                .values(owner_id=None)
            )
            session.execute(
                update(schema.LostPetContactEvent)
                .where(schema.LostPetContactEvent.owner_id == user.id)
                .values(owner_id=None)
            )
            session.execute(
                update(schema.LostPetContactEvent)
                .where(schema.LostPetContactEvent.contacting_user_id == user.id)
                .values(contacting_user_id=None)
            )

            adoption_post_rows = session.scalars(
                select(schema.AdoptionPost).where(schema.AdoptionPost.user_id == user.id)
            ).all()
            for adoption_post in adoption_post_rows:
                media_urls.extend(photo.photo_url for photo in adoption_post.photos)
                media_urls.extend(photo.thumb_url for photo in adoption_post.photos)
                adoption_post.user_id = None
                adoption_post.owner_phone_number = "[deleted]"
                adoption_post.owner_telegram_username = None
                adoption_post.owner_phone_publication_consent = False
                adoption_post.additional_info = None
                adoption_post.is_public = False
                adoption_post.deleted_at = adoption_post.deleted_at or now
                for photo in adoption_post.photos:
                    photo.photo_url = f"deleted://adoption-post/{photo.id}"
                    photo.thumb_url = None

            # Forum topics are handled like posts (ADR-0026): hidden, anonymised, media queued.
            forum_topic_rows = session.scalars(
                select(schema.ForumTopic).where(schema.ForumTopic.user_id == user.id)
            ).all()
            for topic in forum_topic_rows:
                media_urls.extend(photo.photo_url for photo in topic.photos)
                media_urls.extend(photo.thumb_url for photo in topic.photos)
                topic.user_id = None
                topic.title = "[deleted]"
                topic.body = "[deleted]"
                topic.is_pinned = False
                topic.pinned_at = None
                topic.deleted_at = topic.deleted_at or now
                for photo in topic.photos:
                    photo.photo_url = f"deleted://forum-topic/{photo.id}"
                    photo.thumb_url = None

            session.execute(
                delete(schema.AdoptionFollowUp).where(
                    schema.AdoptionFollowUp.owner_id == user.id,
                    schema.AdoptionFollowUp.completed_at.is_(None),
                )
            )
            session.execute(
                update(schema.AdoptionFollowUp)
                .where(schema.AdoptionFollowUp.owner_id == user.id)
                .values(owner_id=None)
            )
            session.execute(
                update(schema.AdoptionContactEvent)
                .where(schema.AdoptionContactEvent.owner_id == user.id)
                .values(owner_id=None)
            )
            session.execute(
                update(schema.AdoptionContactEvent)
                .where(schema.AdoptionContactEvent.contacting_user_id == user.id)
                .values(contacting_user_id=None)
            )

            liked_post_counts = session.execute(
                select(schema.Like.post_id, func.count(schema.Like.id))
                .where(schema.Like.user_id == user.id)
                .group_by(schema.Like.post_id)
            ).all()
            for post_id, like_count in liked_post_counts:
                post = session.get(schema.Post, post_id)
                if post is not None:
                    post.like_count = max(0, post.like_count - int(like_count))
            session.execute(delete(schema.Like).where(schema.Like.user_id == user.id))
            self._delete_account_target_likes(session, user.id)
            session.execute(delete(schema.SavedPost).where(schema.SavedPost.user_id == user.id))
            session.execute(
                delete(schema.UserBlock).where(
                    or_(
                        schema.UserBlock.blocker_id == user.id,
                        schema.UserBlock.blocked_id == user.id,
                    )
                )
            )
            session.execute(
                delete(schema.LeaderboardCache).where(
                    cast(schema.LeaderboardCache.data, Text).contains(str(user.id))
                )
            )
            session.execute(
                update(schema.AuthRefreshSession)
                .where(
                    schema.AuthRefreshSession.user_id == user.id,
                    schema.AuthRefreshSession.revoked_at.is_(None),
                )
                .values(revoked_at=now)
            )
            session.execute(
                delete(schema.PasswordResetToken).where(
                    schema.PasswordResetToken.user_id == user.id
                )
            )
            # Friends (docs/FRIENDS.md): friendships and requests both ways, and the friend
            # notices this account caused or that point at its profile.
            delete_friendships_for_user(session, user.id)
            session.execute(
                delete(schema.Notification).where(
                    or_(
                        and_(
                            schema.Notification.actor_id == user.id,
                            schema.Notification.kind.in_(
                                ("friend_request", "friend_accepted", "friend_post")
                            ),
                        ),
                        and_(
                            schema.Notification.target_kind == "user",
                            schema.Notification.target_id == user.id,
                        ),
                    )
                )
            )
            session.execute(
                update(schema.Notification)
                .where(schema.Notification.actor_id == user.id)
                .values(actor_id=None)
            )
            session.execute(
                delete(schema.NotificationPushJob).where(
                    schema.NotificationPushJob.recipient_id == user.id
                )
            )
            session.execute(
                delete(schema.Notification).where(schema.Notification.recipient_id == user.id)
            )
            session.execute(
                delete(schema.NotificationDevice).where(
                    schema.NotificationDevice.user_id == user.id
                )
            )
            session.execute(
                delete(schema.NotificationPreference).where(
                    schema.NotificationPreference.user_id == user.id
                )
            )
            # View totals on posts stay; only the record of who viewed what is removed.
            session.execute(delete(schema.PostView).where(schema.PostView.user_id == user.id))
            session.execute(
                schema.Cat.__table__.update()
                .where(schema.Cat.created_by == user.id)
                .values(created_by=None)
            )
            session.execute(
                schema.Report.__table__.update()
                .where(schema.Report.reporter_id == user.id)
                .values(reporter_id=None, reason=None, metadata=None)
            )
            session.execute(
                schema.Report.__table__.update()
                .where(schema.Report.handled_by == user.id)
                .values(handled_by=None)
            )

            # PRIV-01: which contacts this account viewed, and who viewed the contacts on its
            # lost-pet and rehoming posts, go with the account; feedback text stays, unlinked.
            reveal = schema.ContactReveal
            reveal_filters = [reveal.user_id == user.id, reveal.owner_id == user.id]
            own_lost_pet_ids = [lost_pet.id for lost_pet in lost_pet_rows]
            own_adoption_ids = [adoption_post.id for adoption_post in adoption_post_rows]
            if own_lost_pet_ids:
                reveal_filters.append(
                    and_(reveal.post_kind == "lost_pet", reveal.post_id.in_(own_lost_pet_ids))
                )
            if own_adoption_ids:
                reveal_filters.append(
                    and_(reveal.post_kind == "adoption", reveal.post_id.in_(own_adoption_ids))
                )
            session.execute(delete(reveal).where(or_(*reveal_filters)))
            session.execute(
                update(schema.Feedback)
                .where(schema.Feedback.user_id == user.id)
                .values(user_id=None)
            )
            # The PostHog person and events are deleted by the worker (PRIV-01).
            enqueue_analytics_deletion(session, str(user.id))

            user_model.email = f"deleted+{user.id}@mushukistan.invalid"
            # PRIV-01: the Google account link goes too; signing in with that Google account later
            # creates a new, empty account.
            user_model.google_subject = None
            user_model.email_verified = False
            user_model.password_hash = None
            user_model.name = None
            user_model.avatar_url = None
            user_model.phone_number = None
            user_model.telegram_username = None
            user_model.preferred_language = "en"
            user_model.bio = None
            user_model.allow_public_activity_view = False
            user_model.accepted_terms_version = None
            user_model.accepted_privacy_version = None
            user_model.accepted_legal_at = None
            user_model.is_active = False
            user_model.suspended_at = None  # a tombstone, no longer a suspension
            user_model.is_moderator = False
            user_model.last_login_at = None
            user_model.last_active_at = None

            current.is_active = False
            # The photos are deleted from R2 by the worker, not here (ADR-0025): recording the keys
            # in this transaction means a restart or an R2 error cannot leave them behind, and the
            # request returns without waiting for hundreds of sequential R2 calls.
            if self.media_storage_service is not None:
                enqueue_media_deletions(
                    session,
                    (self.media_storage_service.key_for_url(url) for url in media_urls),
                    reason="account_deletion",
                )
            session.flush()

    def request_external_account_deletion(self, email: str) -> None:
        normalized_email = email.strip().casefold()
        if (
            self.account_deletion_token_service is None
            or self.account_deletion_email_sender is None
        ):
            logger.warning("account_deletion_email_not_configured")
            return

        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_email(normalized_email)
            if user is None or not (user.is_active or _is_suspended(session, user.id)):
                return
            token = self.account_deletion_token_service.issue_token(
                user_id=user.id,
                email=user.email,
            )
            recipient = user.email

        try:
            self.account_deletion_email_sender.send_confirmation_email(
                email=recipient,
                token=token,
            )
        except Exception:  # pragma: no cover - preserves anti-enumeration behavior
            logger.warning(
                "account_deletion_email_delivery_failed",
                email_domain=recipient.rsplit("@", 1)[-1],
            )

    def confirm_external_account_deletion(self, token: str) -> None:
        if self.account_deletion_token_service is None:
            raise api_error(
                500,
                "ACCOUNT_DELETION_NOT_CONFIGURED",
                "Account deletion confirmation is not configured.",
            )

        claims = self.account_deletion_token_service.decode_token(token)
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_id(claims.user_id)
            if user is None or user.email.casefold() != claims.email.casefold():
                raise api_error(
                    401,
                    "INVALID_ACCOUNT_DELETION_TOKEN",
                    "Invalid or expired account deletion token.",
                )
            if not (user.is_active or _is_suspended(session, user.id)):
                raise api_error(
                    410,
                    "ACCOUNT_ALREADY_DELETED",
                    "This account is already deleted or inactive.",
                )

        self.delete_me(user, allow_suspended=True)

    @staticmethod
    def _history_photo_urls(snapshot: dict[str, object]) -> list[str]:
        photo_urls = snapshot.get("photo_urls")
        if not isinstance(photo_urls, list):
            return []
        return [url for url in photo_urls if isinstance(url, str)]

    @staticmethod
    def _redact_post_history_snapshot(snapshot: dict[str, object]) -> dict[str, object]:
        redacted = dict(snapshot)
        if "description" in redacted:
            redacted["description"] = None
        if "location" in redacted:
            redacted["location"] = None
        if "photo_urls" in redacted:
            redacted["photo_urls"] = []
        return redacted

    def update_avatar(
        self,
        user: AuthUser,
        *,
        content: bytes,
        content_type: str | None,
        filename: str | None,
    ) -> UserProfile:
        if self.media_storage_service is None:
            raise api_error(500, "STORAGE_NOT_CONFIGURED", "Image storage is not configured.")

        try:
            media = self.media_storage_service.upload_image(
                purpose=UploadPurpose.USER_AVATAR,
                entity_id=user.id,
                content=content,
                content_type=content_type,
                original_filename=filename,
            )
        except StorageValidationError as exc:
            raise api_error(422, "INVALID_IMAGE", "Invalid image file.") from exc
        except StorageConfigurationError as exc:
            raise api_error(
                500,
                "STORAGE_NOT_CONFIGURED",
                "Image storage is not configured.",
            ) from exc
        except StorageOperationError as exc:
            raise api_error(502, "IMAGE_UPLOAD_FAILED", "Image upload failed.") from exc

        previous_avatar_url: str | None = None
        try:
            with self.db_session_manager.session_scope() as session:
                repository = self.repository_factory(session)
                current = repository.get_by_id(user.id)
                if current is None or not current.is_active:
                    raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")

                previous_avatar_url = current.avatar_url
                current.avatar_url = media.canonical.url
                updated = repository.save(current)
                profile = self._build_self_profile(repository, updated)
        except Exception:
            try:
                self.media_storage_service.delete_object(media.canonical.key)
            except Exception:  # pragma: no cover - best-effort cleanup
                logger.warning("avatar_upload_cleanup_failed", key=media.canonical.key)
            raise

        if previous_avatar_url and previous_avatar_url != media.canonical.url:
            try:
                self.media_storage_service.delete_media_url(previous_avatar_url)
            except Exception:  # pragma: no cover - best-effort cleanup
                logger.warning("previous_avatar_cleanup_failed", user_id=str(user.id))
        return profile

    def remove_avatar(self, user: AuthUser) -> UserProfile:
        """Clear the avatar, then delete its file once the change is committed."""
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            current = repository.get_by_id(user.id)
            if current is None or not current.is_active:
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")
            previous_avatar_url = current.avatar_url
            if previous_avatar_url is not None:
                current.avatar_url = None
                current = repository.save(current)
            profile = self._build_self_profile(repository, current)

        if previous_avatar_url and self.media_storage_service is not None:
            try:
                self.media_storage_service.delete_media_url(previous_avatar_url)
            except Exception:  # pragma: no cover - best-effort cleanup
                logger.warning("removed_avatar_cleanup_failed", user_id=str(user.id))
        return profile

    def block_user(self, user: AuthUser, blocked_user_id: UUID) -> None:
        if user.id == blocked_user_id:
            raise api_error(422, "VALIDATION_ERROR", "You cannot block your own account.")
        with self.db_session_manager.session_scope() as session:
            # The pair lock orders the block with a friend request or acceptance of the same
            # two people, so no friendship or request can appear after the block (FRIENDS.md).
            lock_pair(session, user.id, blocked_user_id)
            blocked = session.get(schema.User, blocked_user_id)
            if blocked is None or not blocked.is_active:
                raise api_error(404, "USER_NOT_FOUND", "User not found.")
            sever(session, user.id, blocked_user_id, datetime.now(UTC))
            # Idempotent and race-safe: the unique (blocker_id, blocked_id) constraint makes
            # concurrent duplicate requests collapse into one row instead of raising.
            session.execute(
                pg_insert(schema.UserBlock)
                .values(blocker_id=user.id, blocked_id=blocked_user_id)
                .on_conflict_do_nothing(constraint="uq_user_blocks_blocker_blocked")
            )

    def list_blocked_users(self, user: AuthUser, *, limit: int = 200) -> list[BlockedUser]:
        with self.db_session_manager.session_scope() as session:
            rows = session.execute(
                select(schema.User, schema.UserBlock.created_at)
                .join(schema.UserBlock, schema.UserBlock.blocked_id == schema.User.id)
                .where(
                    schema.UserBlock.blocker_id == user.id,
                    schema.User.is_active.is_(True),
                )
                .order_by(schema.UserBlock.created_at.desc(), schema.UserBlock.id.desc())
                .limit(limit)
            ).all()
            return [
                BlockedUser(
                    id=blocked.id,
                    name=blocked.name,
                    avatar_url=blocked.avatar_url,
                    blocked_at=blocked_at,
                )
                for blocked, blocked_at in rows
            ]

    def unblock_user(self, user: AuthUser, blocked_user_id: UUID) -> None:
        with self.db_session_manager.session_scope() as session:
            session.execute(
                delete(schema.UserBlock).where(
                    schema.UserBlock.blocker_id == user.id,
                    schema.UserBlock.blocked_id == blocked_user_id,
                )
            )

    @staticmethod
    def _lock_affected_publications(session, user_id: UUID) -> None:
        """Lock every publication row this account deletion will update, in one fixed order.

        Deleting an account updates its own posts, lost-pet and adoption posts, Forum topics and
        comments and the counters of publications and comments it commented on or liked. Two
        accounts deleted at the same time can share such rows (each commented on the other's
        post); taking all of these row locks up front, table by table and sorted by id, makes
        concurrent deletions wait for each other instead of deadlocking. Comments come last, after
        the publications, the order comment deletion uses too.
        """
        comment, like = schema.Comment, schema.Like
        active_comment = (comment.user_id == user_id, comment.deleted_at.is_(None))

        def liked(like_model, column_name: str):
            return select(getattr(like_model, column_name)).where(like_model.user_id == user_id)

        targets = (
            (
                schema.Post,
                (
                    select(schema.Post.id).where(schema.Post.user_id == user_id),
                    select(comment.post_id).where(comment.post_id.is_not(None), *active_comment),
                    select(like.post_id).where(like.user_id == user_id),
                ),
            ),
            (
                schema.LostPet,
                (
                    select(schema.LostPet.id).where(schema.LostPet.user_id == user_id),
                    select(comment.lost_pet_id).where(
                        comment.lost_pet_id.is_not(None), *active_comment
                    ),
                    liked(schema.LostPetLike, "lost_pet_id"),
                ),
            ),
            (
                schema.AdoptionPost,
                (
                    select(schema.AdoptionPost.id).where(schema.AdoptionPost.user_id == user_id),
                    select(comment.adoption_post_id).where(
                        comment.adoption_post_id.is_not(None), *active_comment
                    ),
                    liked(schema.AdoptionPostLike, "adoption_post_id"),
                ),
            ),
            (
                schema.ForumTopic,
                (
                    select(schema.ForumTopic.id).where(schema.ForumTopic.user_id == user_id),
                    select(comment.forum_topic_id).where(
                        comment.forum_topic_id.is_not(None), *active_comment
                    ),
                    liked(schema.ForumTopicLike, "forum_topic_id"),
                ),
            ),
            # After the publications, as in comment deletion (publication row, then comment
            # row): the account's own comments (soft-deleted below) and those it liked.
            (
                comment,
                (
                    select(comment.id).where(comment.user_id == user_id),
                    liked(schema.CommentLike, "comment_id"),
                ),
            ),
        )
        for model, id_sources in targets:
            session.execute(
                select(model.id)
                .where(model.id.in_(union(*id_sources)))
                .order_by(model.id)
                .with_for_update()
            ).all()

    @staticmethod
    def _delete_account_target_likes(session, user_id: UUID) -> None:
        """Delete the account's likes on lost-pet posts, adoption posts, Forum topics and comments
        and lower each target's stored ``like_count`` by the removed likes (one statement per
        table). The target rows are already locked by ``_lock_affected_publications``."""
        for like_model, column_name, model in (
            (schema.LostPetLike, "lost_pet_id", schema.LostPet),
            (schema.AdoptionPostLike, "adoption_post_id", schema.AdoptionPost),
            (schema.ForumTopicLike, "forum_topic_id", schema.ForumTopic),
            (schema.CommentLike, "comment_id", schema.Comment),
        ):
            removed = Counter(
                session.scalars(
                    delete(like_model)
                    .where(like_model.user_id == user_id)
                    .returning(getattr(like_model, column_name))
                ).all()
            )
            if not removed:
                continue
            removed_counts = values(
                column("id", PGUUID(as_uuid=True)),
                column("removed", Integer),
                name="removed_likes",
            ).data(sorted(removed.items()))
            session.execute(
                update(model)
                .where(model.id == removed_counts.c.id)
                .values(like_count=func.greatest(model.like_count - removed_counts.c.removed, 0))
                .execution_options(synchronize_session=False)
            )

    @staticmethod
    def _delete_account_comments(session, user_id: UUID, now: datetime) -> None:
        """Soft-delete and anonymize the account's comments and keep stored counters exact.

        Only comments that were still active are soft-deleted and counted: the ``UPDATE`` locks
        and changes exactly those rows (a concurrent delete of the same comment then finds it
        already deleted and does not decrement again). The stored ``comment_count`` of each
        affected post, lost-pet post and adoption post is then lowered by that number in one
        statement per table. Comments that were already deleted are only anonymized.
        """
        comment = schema.Comment
        transitioned = session.execute(
            update(comment)
            .where(comment.user_id == user_id, comment.deleted_at.is_(None))
            .values(user_id=None, content="[deleted]", deleted_at=now)
            .returning(
                comment.post_id,
                comment.lost_pet_id,
                comment.adoption_post_id,
                comment.forum_topic_id,
            )
            .execution_options(synchronize_session=False)
        ).all()
        session.execute(
            update(comment)
            .where(comment.user_id == user_id)
            .values(user_id=None, content="[deleted]")
            .execution_options(synchronize_session=False)
        )

        targets = (
            (
                schema.Post,
                "comment_count",
                Counter(row.post_id for row in transitioned if row.post_id),
            ),
            (
                schema.LostPet,
                "comment_count",
                Counter(row.lost_pet_id for row in transitioned if row.lost_pet_id),
            ),
            (
                schema.AdoptionPost,
                "comment_count",
                Counter(row.adoption_post_id for row in transitioned if row.adoption_post_id),
            ),
            (
                schema.ForumTopic,
                "reply_count",
                Counter(row.forum_topic_id for row in transitioned if row.forum_topic_id),
            ),
        )
        for model, counter_name, removed in targets:
            if not removed:
                continue
            removed_counts = values(
                column("id", PGUUID(as_uuid=True)),
                column("removed", Integer),
                name="removed_comments",
            ).data(sorted(removed.items()))
            session.execute(
                update(model)
                .where(model.id == removed_counts.c.id)
                .values(
                    {
                        counter_name: func.greatest(
                            getattr(model, counter_name) - removed_counts.c.removed, 0
                        )
                    }
                )
                .execution_options(synchronize_session=False)
            )

    def _build_self_profile(
        self,
        repository: UserProfileRepository,
        user: AuthUser,
    ) -> UserProfile:
        return UserProfile(
            id=user.id,
            email=user.email,
            name=user.name,
            avatar_url=user.avatar_url,
            phone_number=user.phone_number,
            telegram_username=user.telegram_username,
            preferred_language=user.preferred_language,
            allow_public_activity_view=user.allow_public_activity_view,
            bio=user.bio,
            registered_at=user.registered_at,
            observation_count=repository.count_observations(user.id),
            total_likes_received=repository.count_likes_received(user.id),
            comment_count=repository.count_comments(
                user.id, include_private=True, viewer_user_id=user.id
            ),
            friend_count=friend_count(repository.session, user.id),
            is_moderator=user.is_moderator,
            legal_acceptance_required=legal_acceptance_required(user),
            current_terms_version=CURRENT_TERMS_VERSION,
            current_privacy_version=CURRENT_PRIVACY_VERSION,
        )
