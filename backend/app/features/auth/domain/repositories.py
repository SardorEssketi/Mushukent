from __future__ import annotations

from datetime import datetime
from typing import Protocol
from uuid import UUID

from app.features.auth.domain.models import (
    AuthPasswordResetToken,
    AuthRefreshSession,
    AuthUser,
)


class AuthUserRepository(Protocol):
    def get_by_id(self, user_id: UUID) -> AuthUser | None: ...

    def get_by_email(self, email: str) -> AuthUser | None: ...

    def get_users_by_email(self, email: str) -> list[AuthUser]: ...

    def get_by_google_subject(self, subject: str) -> AuthUser | None: ...

    def get_by_id_for_update(self, user_id: UUID) -> AuthUser | None: ...

    def create(
        self,
        *,
        email: str,
        password_hash: str | None,
        google_subject: str | None = None,
        legacy_google_unbound: bool = False,
        name: str | None = None,
        preferred_language: str = "en",
        email_verified: bool = False,
        is_moderator: bool = False,
        accepted_terms_version: str | None = None,
        accepted_privacy_version: str | None = None,
        accepted_legal_at: datetime | None = None,
    ) -> AuthUser: ...

    def save(self, user: AuthUser) -> AuthUser: ...

    def update_last_login_at(self, user_id: UUID, last_login_at: datetime) -> AuthUser | None: ...

    def mark_email_verified(self, user_id: UUID) -> AuthUser | None: ...

    def create_refresh_session(
        self,
        *,
        user_id: UUID,
        token_hash: str,
        expires_at: datetime,
    ) -> AuthRefreshSession: ...

    def get_refresh_session_by_hash(self, token_hash: str) -> AuthRefreshSession | None: ...

    def rotate_refresh_session(
        self,
        session_id: UUID,
        *,
        new_token_hash: str,
        expires_at: datetime,
        used_at: datetime,
    ) -> AuthRefreshSession | None: ...

    def revoke_refresh_session(self, token_hash: str, revoked_at: datetime) -> None: ...

    def revoke_user_refresh_sessions(self, user_id: UUID, revoked_at: datetime) -> None: ...

    def revoke_user_refresh_sessions_except(
        self, user_id: UUID, keep_token_hash: str | None, revoked_at: datetime
    ) -> None: ...

    def create_password_reset_token(
        self,
        *,
        user_id: UUID,
        token_hash: str,
        created_at: datetime,
        expires_at: datetime,
        used_at: datetime | None = None,
    ) -> AuthPasswordResetToken: ...

    def count_password_reset_tokens_since(self, user_id: UUID, since: datetime) -> int: ...

    def count_all_password_reset_tokens_since(self, since: datetime) -> int: ...

    def latest_password_reset_token_at(self, user_id: UUID) -> datetime | None: ...

    def get_password_reset_token_for_update(
        self, token_hash: str
    ) -> AuthPasswordResetToken | None: ...

    def consume_password_reset_tokens(self, user_id: UUID, used_at: datetime) -> None: ...

    def delete_password_reset_tokens(self, user_id: UUID) -> None: ...

    def delete_password_reset_tokens_created_before(self, before: datetime) -> None:
        """Delete every account's reset rows older than ``before`` (24-hour retention)."""
        ...

    def user_has_content(self, user_id: UUID) -> bool:
        """Whether the account authored, liked, saved, reported or sent anything."""
        ...
