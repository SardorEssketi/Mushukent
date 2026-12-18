from __future__ import annotations

from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID

from cryptography.fernet import Fernet

from app.core.config import Settings
from app.core.security import api_error
from app.features.notifications.application.schemas import (
    AlertPoint,
    NotificationItem,
    NotificationPage,
    PreferencePatch,
    PreferenceResponse,
)
from app.features.notifications.infrastructure.repository import NotificationRepository
from app.infrastructure.db.session import DatabaseSessionManager


class NotificationService:
    def __init__(self, manager: DatabaseSessionManager, settings: Settings) -> None:
        self.manager = manager
        self.settings = settings

    @property
    def push_available(self) -> bool:
        if not (
            self.settings.firebase_credentials_file
            and self.settings.firebase_project_id
            and Path(self.settings.firebase_credentials_file).is_file()
        ):
            return False
        try:
            Fernet(self.settings.push_token_encryption_key.encode())
        except (ValueError, TypeError):
            return False
        return True

    def _preference_response(
        self, repo: NotificationRepository, user_id: UUID
    ) -> PreferenceResponse:
        preference = repo.preferences(user_id)
        location = repo.get_alert_location(user_id)
        return PreferenceResponse(
            push_comments=preference.push_comments,
            push_replies=preference.push_replies,
            push_followups=preference.push_followups,
            nearby_enabled=preference.nearby_enabled,
            inactivity_enabled=preference.inactivity_enabled,
            friend_posts_enabled=preference.friend_posts_enabled,
            alert_location=(
                AlertPoint(latitude=location[0], longitude=location[1]) if location else None
            ),
            push_available=self.push_available,
        )

    def preferences(self, user_id: UUID) -> PreferenceResponse:
        with self.manager.session_scope() as session:
            return self._preference_response(NotificationRepository(session), user_id)

    def update_preferences(self, user_id: UUID, patch: PreferencePatch) -> PreferenceResponse:
        if patch.expected_user_id is not None and patch.expected_user_id != user_id:
            raise api_error(409, "SESSION_CHANGED", "The account changed. Please retry.")
        # Installed clients explicitly save a private point with this exact pair
        # after the legacy disclosure. This remains an explicit owner action,
        # not consent inferred from OS permission. New automatic clients always
        # carry expected_user_id and must acknowledge the new disclosure.
        legacy_point_consent = (
            "nearby_consent" not in patch.model_fields_set
            and "expected_user_id" not in patch.model_fields_set
            and patch.nearby_enabled is True
            and patch.alert_location is not None
        )
        has_consent = patch.nearby_consent is True or legacy_point_consent
        with self.manager.session_scope() as session:
            repo = NotificationRepository(session)
            preference = repo.preferences(user_id)
            if patch.nearby_enabled is True and not has_consent:
                raise api_error(
                    422, "NEARBY_CONSENT_REQUIRED", "Consent to private nearby alerts is required."
                )
            if patch.nearby_enabled is True and patch.alert_location is None:
                raise api_error(
                    422, "ALERT_LOCATION_REQUIRED", "An authorized location is required."
                )
            if patch.alert_location is not None:
                if not has_consent or patch.nearby_enabled is not True:
                    raise api_error(
                        422,
                        "NEARBY_CONSENT_REQUIRED",
                        "Consent to private nearby alerts is required.",
                    )
                repo.set_alert_location(
                    preference, patch.alert_location.latitude, patch.alert_location.longitude
                )
                session.flush()
            # Category switches of the notification settings page. Released clients before
            # 2026-11-25 never sent them (docs/PRD.md, notification preferences).
            for field in (
                "push_comments",
                "push_replies",
                "push_followups",
                "inactivity_enabled",
                "friend_posts_enabled",
            ):
                if field in patch.model_fields_set:
                    setattr(preference, field, bool(getattr(patch, field)))
            if "nearby_enabled" in patch.model_fields_set:
                preference.nearby_enabled = bool(patch.nearby_enabled)
                if not preference.nearby_enabled:
                    preference.alert_location = None
            if patch.nearby_consent is False:
                preference.nearby_enabled = False
                preference.alert_location = None
            if preference.nearby_enabled and repo.get_alert_location(user_id) is None:
                raise api_error(
                    422, "ALERT_LOCATION_REQUIRED", "An authorized location is required."
                )
            session.flush()
            return self._preference_response(repo, user_id)

    def list_notifications(self, user_id: UUID, limit: int, cursor: str | None) -> NotificationPage:
        with self.manager.session_scope() as session:
            try:
                rows, next_cursor = NotificationRepository(session).list_page(
                    user_id, limit, cursor
                )
            except (ValueError, KeyError, TypeError) as exc:
                raise api_error(422, "INVALID_CURSOR", "Invalid notification cursor.") from exc
            repository = NotificationRepository(session)
            titles = repository.target_titles([item for item, _ in rows])
            snippets = repository.comment_snippets(
                {item.comment_id for item, _ in rows if item.comment_id is not None}
            )
            return NotificationPage(
                items=[
                    NotificationItem(
                        id=item.id,
                        kind=item.kind,
                        actor_name=actor_name,
                        target_kind=item.target_kind,
                        target_id=item.target_id,
                        comment_id=item.comment_id,
                        created_at=item.created_at,
                        read_at=item.read_at,
                        removal_reason=item.removal_reason,
                        target_title=titles.get((item.target_kind, item.target_id)),
                        snippet=snippets.get(item.comment_id) if item.comment_id else None,
                    )
                    for item, actor_name in rows
                ],
                next_cursor=next_cursor,
                limit=limit,
            )

    def unread_count(self, user_id: UUID) -> int:
        with self.manager.session_scope() as session:
            return NotificationRepository(session).unread_count(user_id)

    def mark_read(self, user_id: UUID, notification_id: UUID) -> None:
        with self.manager.session_scope() as session:
            if not NotificationRepository(session).mark_read(
                user_id, notification_id, datetime.now(UTC)
            ):
                raise api_error(404, "NOTIFICATION_NOT_FOUND", "Notification not found.")

    def mark_all_read(self, user_id: UUID) -> int:
        with self.manager.session_scope() as session:
            return NotificationRepository(session).mark_all_read(user_id, datetime.now(UTC))

    def record_activity(self, user_id: UUID) -> bool:
        """Store the activity time; True when it was written (at most once per 15 minutes)."""
        with self.manager.session_scope() as session:
            repo = NotificationRepository(session)
            repo.preferences(user_id)
            return repo.record_activity(user_id, datetime.now(UTC))

    def register_device(self, user_id: UUID, token: str, previous_token: str | None = None) -> None:
        if not self.push_available:
            raise api_error(503, "PUSH_NOT_CONFIGURED", "Android push is not configured.")
        try:
            Fernet(self.settings.push_token_encryption_key.encode())
        except (ValueError, TypeError) as exc:
            raise api_error(503, "PUSH_NOT_CONFIGURED", "Android push key is invalid.") from exc
        with self.manager.session_scope() as session:
            repo = NotificationRepository(session)
            if previous_token and previous_token != token:
                repo.delete_device(user_id, previous_token)
            repo.upsert_device(user_id, token, self.settings.push_token_encryption_key)

    def unregister_device(self, user_id: UUID, token: str) -> None:
        with self.manager.session_scope() as session:
            NotificationRepository(session).delete_device(user_id, token)
