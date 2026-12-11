from __future__ import annotations

from collections.abc import Callable
from datetime import UTC, datetime
from typing import Protocol
from uuid import UUID

from sqlalchemy import delete, select, update
from structlog import get_logger

from app.core.security import api_error
from app.features.adoption_posts.domain.repositories import AdoptionPostRepository
from app.features.auth.domain.models import AuthUser
from app.features.cats.domain.repositories import CatRepository
from app.features.comments.domain.repositories import CommentRepository
from app.features.lost_pets.domain.repositories import LostPetRepository
from app.features.posts.domain.models import PostDetailRecord, post_history_snapshot
from app.features.posts.domain.repositories import PostRepository
from app.features.reports.application.alerts import ReportAlerter, reason_category
from app.features.reports.application.schemas import (
    GenericListResponse,
    ReportCreate,
    ReportHandleRequest,
    ReportListQuery,
    ReportResponse,
    to_report_page_response,
    to_report_response,
)
from app.features.reports.domain.models import (
    ReportAction,
    ReportCreateDraft,
    ReportRecord,
    ReportStatus,
    ReportTargetPreview,
    ReportTargetType,
)
from app.features.reports.domain.repositories import ReportRepository
from app.features.users.domain.repositories import UserProfileRepository
from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager
from app.infrastructure.storage.publication_media import (
    PUBLICATION_REMOVED,
    trash_publication_media,
)

logger = get_logger(__name__)


def _is_suspended(session, user_id: UUID) -> bool:
    return (
        session.scalar(select(schema.User.suspended_at).where(schema.User.id == user_id))
        is not None
    )


def _drop_cached_leaderboards(session) -> None:
    """Cached boards are rebuilt on the next read, with or without the (un)suspended user."""
    session.execute(delete(schema.LeaderboardCache))


class ReportRepositoryFactory(Protocol):
    def __call__(self, session) -> ReportRepository: ...


class PostRepositoryFactory(Protocol):
    def __call__(self, session) -> PostRepository: ...


class CommentRepositoryFactory(Protocol):
    def __call__(self, session) -> CommentRepository: ...


class CatRepositoryFactory(Protocol):
    def __call__(self, session) -> CatRepository: ...


class LostPetRepositoryFactory(Protocol):
    def __call__(self, session) -> LostPetRepository: ...


class AdoptionPostRepositoryFactory(Protocol):
    def __call__(self, session) -> AdoptionPostRepository: ...


class UserProfileRepositoryFactory(Protocol):
    def __call__(self, session) -> UserProfileRepository: ...


class ReportsService:
    def __init__(
        self,
        *,
        db_session_manager: DatabaseSessionManager,
        report_repository_factory: ReportRepositoryFactory,
        post_repository_factory: PostRepositoryFactory,
        comment_repository_factory: CommentRepositoryFactory,
        cat_repository_factory: CatRepositoryFactory,
        lost_pet_repository_factory: LostPetRepositoryFactory,
        adoption_post_repository_factory: AdoptionPostRepositoryFactory,
        user_repository_factory: UserProfileRepositoryFactory,
        notification_repository_factory=None,
        media_storage_service=None,
        report_alerter: ReportAlerter | None = None,
    ) -> None:
        self.db_session_manager = db_session_manager
        self.report_repository_factory = report_repository_factory
        self.post_repository_factory = post_repository_factory
        self.comment_repository_factory = comment_repository_factory
        self.cat_repository_factory = cat_repository_factory
        self.lost_pet_repository_factory = lost_pet_repository_factory
        self.adoption_post_repository_factory = adoption_post_repository_factory
        self.user_repository_factory = user_repository_factory
        self.notification_repository_factory = notification_repository_factory
        # Removed publications' photos go to the trash (SEC-04); None in tests without storage.
        self.media_storage_service = media_storage_service
        # Telegram alert to the ops chat for each new report (SEC-05); None when not configured.
        self.report_alerter = report_alerter

    def create_report(
        self,
        user: AuthUser,
        payload: ReportCreate,
        *,
        defer: Callable[..., object] | None = None,
    ) -> ReportResponse:
        """``defer`` runs the ops alert after the response (FastAPI background task); without it
        the alert is sent inline. Only a new report alerts, never a repeated one."""
        response, created = self._create_report(user, payload)
        if created and self.report_alerter is not None:
            kwargs = {
                "report_id": response.id,
                "target_type": payload.target_type.value,
                "category": reason_category(payload.reason),
            }
            if defer is not None:
                defer(self.report_alerter.notify, **kwargs)
            else:
                self.report_alerter.notify(**kwargs)
        return response

    def _create_report(self, user: AuthUser, payload: ReportCreate) -> tuple[ReportResponse, bool]:
        with self.db_session_manager.session_scope() as session:
            report_repository = self.report_repository_factory(session)
            target = self._resolve_target(
                session=session,
                user=user,
                target_type=payload.target_type,
                target_id=payload.target_id,
            )

            duplicate = report_repository.find_open_duplicate(
                reporter_id=user.id,
                target_type=payload.target_type,
                target_id=payload.target_id,
            )
            if duplicate is not None:
                logger.info(
                    "report_duplicate",
                    report_id=str(duplicate.id),
                    reporter_id=str(user.id),
                    target_type=payload.target_type.value,
                    target_id=str(payload.target_id),
                )
                return to_report_response(duplicate, target=target), False

            created = report_repository.create(
                ReportCreateDraft(
                    reporter_id=user.id,
                    target_type=payload.target_type,
                    target_id=payload.target_id,
                    reason=payload.reason.strip() if payload.reason is not None else None,
                    metadata=(
                        payload.metadata.model_dump(exclude_none=True)
                        if payload.metadata is not None
                        else None
                    ),
                )
            )
            logger.info(
                "report_created",
                report_id=str(created.id),
                reporter_id=str(user.id),
                target_type=payload.target_type.value,
                target_id=str(payload.target_id),
            )
            return to_report_response(created, target=target), True

    def list_reports(
        self,
        query: ReportListQuery,
        *,
        user: AuthUser,
    ) -> GenericListResponse[ReportResponse]:
        with self.db_session_manager.session_scope() as session:
            report_repository = self.report_repository_factory(session)
            try:
                page = report_repository.list_reports(
                    status=query.status,
                    limit=query.limit,
                    cursor=query.cursor,
                )
            except ValueError as exc:
                raise api_error(
                    422,
                    "VALIDATION_ERROR",
                    "Validation failed.",
                    details={"cursor": ["invalid"]},
                ) from exc

            target_map = self._load_target_previews(session, page.items, current_user=user)
            return to_report_page_response(page, target_by_report_id=target_map)

    def get_report(self, report_id: UUID, *, user: AuthUser) -> ReportResponse:
        with self.db_session_manager.session_scope() as session:
            report_repository = self.report_repository_factory(session)
            report = report_repository.get_by_id(report_id)
            if report is None:
                raise api_error(404, "REPORT_NOT_FOUND", "Report not found.")
            target = self._resolve_target(
                session=session,
                user=user,
                target_type=report.target_type,
                target_id=report.target_id,
                allow_missing=True,
            )
            return to_report_response(report, target=target)

    def handle_report(
        self,
        report_id: UUID,
        user: AuthUser,
        payload: ReportHandleRequest,
    ) -> ReportResponse:
        with self.db_session_manager.session_scope() as session:
            report_repository = self.report_repository_factory(session)
            report = report_repository.get_by_id(report_id, for_update=True)
            if report is None:
                raise api_error(404, "REPORT_NOT_FOUND", "Report not found.")
            if report.status != ReportStatus.OPEN:
                raise api_error(
                    409,
                    "REPORT_ALREADY_HANDLED",
                    "Report has already been handled.",
                )

            self._apply_moderation_action(
                session, user, report.target_type, report.target_id, payload
            )
            handled = report_repository.resolve(
                report.id,
                status=payload.status,
                handled_by=user.id,
                handled_at=datetime.now(UTC),
            )
            if handled is None:
                raise api_error(404, "REPORT_NOT_FOUND", "Report not found.")
            # Built after the action, in the same transaction, so the response shows the
            # committed target state (removal, deleted_at, suspension) like a later GET would.
            target = self._resolve_target(
                session=session,
                user=user,
                target_type=report.target_type,
                target_id=report.target_id,
                allow_missing=True,
            )

            logger.info(
                "report_handled",
                report_id=str(report_id),
                actor_id=str(user.id),
                target_type=report.target_type.value,
                target_id=str(report.target_id),
                action=(payload.action.value if payload.action is not None else None),
                status=payload.status.value,
            )
            return to_report_response(handled, target=target)

    def _apply_moderation_action(
        self,
        session,
        user: AuthUser,
        target_type: ReportTargetType,
        target_id: UUID,
        payload,
    ) -> None:
        if payload.action is None:
            return

        if (
            payload.action == ReportAction.SOFT_DELETE_POST
            and target_type == ReportTargetType.FORUM_TOPIC
        ):
            self._remove_forum_topic(session, user, target_id, payload.removal_reason)
            return

        if payload.action == ReportAction.SOFT_DELETE_POST and target_type in (
            ReportTargetType.LOST_PET,
            ReportTargetType.ADOPTION_POST,
        ):
            # "Soft delete post" removes the reported publication of any kind.
            self._remove_special_publication(
                session, user, target_type, target_id, payload.removal_reason
            )
            return

        if payload.action == ReportAction.SOFT_DELETE_POST:
            if target_type != ReportTargetType.POST:
                raise api_error(400, "INVALID_PAYLOAD", "Action does not match report target.")
            post_repository = self.post_repository_factory(session)
            post = post_repository.get_by_id(
                target_id,
                include_deleted=True,
                viewer_user_id=user.id,
                for_update=True,
            )
            if post is not None and post.deleted_at is None:
                if post_repository.mark_deleted(
                    target_id, deleted_at=datetime.now(UTC), deleted_by=user.id
                ):
                    post_repository.add_history(
                        post_id=target_id,
                        actor_id=user.id,
                        action="deleted",
                        before=post_history_snapshot(post),
                        after={"deleted": True},
                    )
                    trash_publication_media(
                        session,
                        self.media_storage_service,
                        "post",
                        target_id,
                        reason=PUBLICATION_REMOVED,
                    )
                    stats = post_repository.recalculate_cat_stats(post.cat_id)
                    cat_repository = self.cat_repository_factory(session)
                    cat = cat_repository.get_by_id(post.cat.id)
                    if cat is not None:
                        cat.first_seen_at = stats.first_seen_at
                        cat.last_seen_at = stats.last_seen_at
                        cat.total_observations = stats.total_observations
                        cat.total_contributors = stats.total_contributors
                        cat.total_likes = stats.total_likes
                        cat_repository.save(cat)
                    self._notify_publication_removed(
                        session,
                        user,
                        owner_id=post.user_id,
                        target_kind="post",
                        target_id=target_id,
                        removal_reason=payload.removal_reason,
                    )
            return

        if payload.action == ReportAction.SOFT_DELETE_COMMENT:
            if target_type != ReportTargetType.COMMENT:
                raise api_error(400, "INVALID_PAYLOAD", "Action does not match report target.")
            comment_repository = self.comment_repository_factory(session)
            current = comment_repository.get_by_id(target_id, include_deleted=True)
            if current is not None:
                # Publication row before comment row (see lock_comment_target).
                comment_repository.lock_comment_target(current)
                current = comment_repository.get_by_id(
                    target_id,
                    include_deleted=True,
                    for_update=True,
                )
            if current is not None and current.deleted_at is None:
                if comment_repository.mark_deleted(
                    target_id,
                    deleted_at=comment_repository.database_now(),
                    deleted_by_id=user.id,
                ):
                    comment_repository.decrement_comment_target_count(current)
            return

        if payload.action == ReportAction.SUSPEND_USER:
            if target_type != ReportTargetType.USER:
                raise api_error(400, "INVALID_PAYLOAD", "Action does not match report target.")
            user_repository = self.user_repository_factory(session)
            target_user = user_repository.get_by_id(target_id)
            if target_user is not None and target_user.is_active:
                target_user.is_active = False
                user_repository.save(target_user)
                # SEC-06: marks the account suspended (not deleted), so a moderator can lift it
                # and the emailed deletion link still works. Hides the content too (AZ-03).
                session.execute(
                    update(schema.User)
                    .where(schema.User.id == target_id)
                    .values(suspended_at=datetime.now(UTC))
                )
                _drop_cached_leaderboards(session)
                logger.info("user_suspended", user_id=str(target_id), moderator_id=str(user.id))
            return

        raise api_error(400, "INVALID_PAYLOAD", "Unsupported moderation action.")

    def unsuspend_user(self, user_id: UUID, moderator: AuthUser) -> None:
        """Lift a suspension (SEC-06): the account and all its content come back (AZ-03).

        Idempotent for an active account; a deleted or unknown account is 404.
        """
        if not moderator.is_moderator:
            raise api_error(403, "FORBIDDEN", "You do not have permission to perform this action.")
        with self.db_session_manager.session_scope() as session:
            target = session.scalars(
                select(schema.User).where(schema.User.id == user_id).with_for_update()
            ).first()
            if target is None or (not target.is_active and target.suspended_at is None):
                raise api_error(404, "USER_NOT_FOUND", "User not found.")
            if target.suspended_at is None:
                return
            target.is_active = True
            target.suspended_at = None
            _drop_cached_leaderboards(session)
        logger.info("user_unsuspended", user_id=str(user_id), moderator_id=str(moderator.id))

    def _remove_special_publication(
        self,
        session,
        user: AuthUser,
        target_type: ReportTargetType,
        target_id: UUID,
        removal_reason: str | None = None,
    ) -> None:
        """Soft-delete a reported lost-pet or adoption post once; later reports are no-ops."""
        if target_type == ReportTargetType.LOST_PET:
            repository = self.lost_pet_repository_factory(session)
            target_kind = "lost_pet"
        else:
            repository = self.adoption_post_repository_factory(session)
            target_kind = "adoption_post"
        current = repository.get_by_id(target_id, for_update=True, include_deleted=True)
        if current is None or current.deleted_at is not None:
            return
        repository.soft_delete(target_id, datetime.now(UTC), deleted_by_id=user.id)
        trash_publication_media(
            session,
            self.media_storage_service,
            target_kind,
            target_id,
            reason=PUBLICATION_REMOVED,
        )
        self._notify_publication_removed(
            session,
            user,
            owner_id=current.user_id,
            target_kind=target_kind,
            target_id=target_id,
            removal_reason=removal_reason,
        )

    def _remove_forum_topic(
        self, session, user: AuthUser, target_id: UUID, removal_reason: str | None = None
    ) -> None:
        """Soft-delete a reported forum topic once (ADR-0026); later reports are no-ops."""
        topic = session.scalars(
            select(schema.ForumTopic).where(schema.ForumTopic.id == target_id).with_for_update()
        ).first()
        if topic is None or topic.deleted_at is not None:
            return
        topic.deleted_at = datetime.now(UTC)
        topic.deleted_by_id = user.id
        session.flush()
        trash_publication_media(
            session,
            self.media_storage_service,
            "forum_topic",
            target_id,
            reason=PUBLICATION_REMOVED,
        )
        self._notify_publication_removed(
            session,
            user,
            owner_id=topic.user_id,
            target_kind="forum_topic",
            target_id=target_id,
            removal_reason=removal_reason,
        )

    def _notify_publication_removed(
        self,
        session,
        user: AuthUser,
        *,
        owner_id: UUID | None,
        target_kind: str,
        target_id: UUID,
        removal_reason: str | None = None,
    ) -> None:
        if self.notification_repository_factory is not None:
            self.notification_repository_factory(session).create_publication_removed(
                owner_id=owner_id,
                moderator_id=user.id,
                target_kind=target_kind,
                target_id=target_id,
                removal_reason=removal_reason,
            )

    def _load_target_previews(
        self,
        session,
        reports: list[ReportRecord],
        *,
        current_user: AuthUser | None,
    ) -> dict[UUID, ReportTargetPreview | None]:
        previews: dict[UUID, ReportTargetPreview | None] = {}
        for report in reports:
            try:
                previews[report.id] = self._resolve_target(
                    session=session,
                    user=current_user,
                    target_type=report.target_type,
                    target_id=report.target_id,
                    allow_missing=True,
                )
            except Exception:
                previews[report.id] = None
        return previews

    def _resolve_target(
        self,
        *,
        session,
        user: AuthUser | None,
        target_type: ReportTargetType,
        target_id: UUID,
        allow_missing: bool = False,
    ) -> ReportTargetPreview | None:
        post_repository = self.post_repository_factory(session)
        comment_repository = self.comment_repository_factory(session)
        cat_repository = self.cat_repository_factory(session)
        lost_pet_repository = self.lost_pet_repository_factory(session)
        adoption_post_repository = self.adoption_post_repository_factory(session)
        user_repository = self.user_repository_factory(session)

        if target_type == ReportTargetType.POST:
            target = post_repository.get_by_id(
                target_id,
                include_deleted=True,
                viewer_user_id=user.id if user is not None else None,
            )
            if target is None:
                if allow_missing:
                    return None
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
            if not allow_missing and (
                target.deleted_at is not None or not self._can_view_post(target, user)
            ):
                raise api_error(404, "POST_NOT_FOUND", "Post not found.")
            return ReportTargetPreview(
                id=target.id,
                target_type=target_type,
                title=target.description[:120] if target.description else None,
                subtitle=target.author.name if target.author is not None else None,
                status=target.status.value if target.status is not None else None,
                is_public=target.is_public,
                is_active=target.deleted_at is None,
                deleted_at=target.deleted_at,
            )

        if target_type == ReportTargetType.COMMENT:
            comment = comment_repository.get_by_id(target_id, include_deleted=True)
            if comment is None:
                if allow_missing:
                    return None
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
            if comment.deleted_at is not None and not allow_missing:
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
            if comment.post_id is not None:
                post = post_repository.get_by_id(
                    comment.post_id,
                    include_deleted=True,
                    viewer_user_id=user.id if user is not None else None,
                )
                if post is None:
                    if allow_missing:
                        return None
                    raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
                if not allow_missing and (
                    post.deleted_at is not None or not self._can_view_post(post, user)
                ):
                    raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
                subtitle = f"post:{comment.post_id}"
                is_public = post.is_public
            elif comment.lost_pet_id is not None:
                if not allow_missing and not comment_repository.lost_pet_exists(
                    comment.lost_pet_id
                ):
                    raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
                subtitle = f"lost_pet:{comment.lost_pet_id}"
                is_public = True
            elif comment.adoption_post_id is not None:
                if not allow_missing and not comment_repository.adoption_post_exists(
                    comment.adoption_post_id
                ):
                    raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
                subtitle = f"adoption_post:{comment.adoption_post_id}"
                is_public = True
            elif comment.forum_topic_id is not None:
                if not allow_missing and not comment_repository.forum_topic_exists(
                    comment.forum_topic_id
                ):
                    raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
                subtitle = f"forum_topic:{comment.forum_topic_id}"
                is_public = True
            else:
                if allow_missing:
                    return None
                raise api_error(404, "COMMENT_NOT_FOUND", "Comment not found.")
            return ReportTargetPreview(
                id=comment.id,
                target_type=target_type,
                title=comment.content[:120],
                subtitle=subtitle,
                status=None,
                is_public=is_public,
                is_active=comment.deleted_at is None,
                deleted_at=comment.deleted_at,
            )

        if target_type == ReportTargetType.USER:
            target_user = user_repository.get_by_id(target_id)
            if target_user is None:
                if allow_missing:
                    return None
                raise api_error(404, "USER_NOT_FOUND", "User not found.")
            if not allow_missing and not target_user.is_active:
                raise api_error(404, "USER_NOT_FOUND", "User not found.")
            return ReportTargetPreview(
                id=target_user.id,
                target_type=target_type,
                title=target_user.name,
                subtitle=target_user.avatar_url,
                status="suspended" if _is_suspended(session, target_user.id) else None,
                is_public=True,
                is_active=target_user.is_active,
                deleted_at=None,
            )

        if target_type == ReportTargetType.CAT:
            target_cat = cat_repository.get_by_id(target_id)
            if target_cat is None:
                if allow_missing:
                    return None
                raise api_error(404, "CAT_NOT_FOUND", "Cat not found.")
            if not allow_missing and (
                target_cat.deleted_at is not None
                or not target_cat.is_active
                or target_cat.merged_into is not None
            ):
                raise api_error(404, "CAT_NOT_FOUND", "Cat not found.")
            return ReportTargetPreview(
                id=target_cat.id,
                target_type=target_type,
                title=target_cat.name,
                subtitle=target_cat.cover_photo_url,
                status=target_cat.status.value,
                is_public=None,
                is_active=target_cat.is_active,
                deleted_at=target_cat.deleted_at,
            )

        if target_type == ReportTargetType.LOST_PET:
            lost_pet = lost_pet_repository.get_by_id(target_id, include_deleted=True)
            if lost_pet is None or (lost_pet.deleted_at is not None and not allow_missing):
                if allow_missing:
                    return None
                raise api_error(404, "LOST_PET_NOT_FOUND", "Lost pet post not found.")
            return ReportTargetPreview(
                id=lost_pet.id,
                target_type=target_type,
                title=lost_pet.pet_name,
                subtitle=lost_pet.additional_info[:120] if lost_pet.additional_info else None,
                status="resolved" if lost_pet.is_resolved else None,
                is_public=lost_pet.is_public,
                is_active=lost_pet.deleted_at is None,
                deleted_at=lost_pet.deleted_at,
            )

        if target_type == ReportTargetType.ADOPTION_POST:
            adoption_post = adoption_post_repository.get_by_id(target_id, include_deleted=True)
            if adoption_post is None or (
                adoption_post.deleted_at is not None and not allow_missing
            ):
                if allow_missing:
                    return None
                raise api_error(404, "ADOPTION_POST_NOT_FOUND", "Adoption post not found.")
            return ReportTargetPreview(
                id=adoption_post.id,
                target_type=target_type,
                title=adoption_post.pet_name,
                subtitle=(
                    adoption_post.additional_info[:120] if adoption_post.additional_info else None
                ),
                status=None,
                is_public=adoption_post.is_public,
                is_active=adoption_post.deleted_at is None,
                deleted_at=adoption_post.deleted_at,
            )

        if target_type == ReportTargetType.FORUM_TOPIC:
            topic = session.get(schema.ForumTopic, target_id)
            if topic is None or (topic.deleted_at is not None and not allow_missing):
                if allow_missing:
                    return None
                raise api_error(404, "FORUM_TOPIC_NOT_FOUND", "Forum topic not found.")
            return ReportTargetPreview(
                id=topic.id,
                target_type=target_type,
                title=topic.title,
                subtitle=topic.body[:120],
                status="pinned" if topic.is_pinned else None,
                is_public=True,
                is_active=topic.deleted_at is None,
                deleted_at=topic.deleted_at,
            )

        if allow_missing:
            return None
        raise api_error(400, "INVALID_PAYLOAD", "Unsupported report target type.")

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
