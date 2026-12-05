from __future__ import annotations

import hashlib
import secrets
from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from typing import Protocol
from uuid import UUID

from sqlalchemy.exc import IntegrityError
from structlog import get_logger

from app.core.auth import (
    AccessTokenService,
    AuthenticatedPrincipal,
    AuthenticationService,
    GoogleIdTokenClaims,
    GoogleIdTokenVerifier,
    PasswordHasher,
    Role,
)
from app.core.config import Settings
from app.core.security import api_error
from app.features.auth.application.schemas import (
    CURRENT_PRIVACY_VERSION,
    CURRENT_TERMS_VERSION,
)
from app.features.auth.domain.models import AuthUser
from app.features.auth.domain.repositories import AuthUserRepository
from app.features.auth.infrastructure.email import EmailVerificationSender
from app.features.auth.infrastructure.tokens import JoseEmailVerificationTokenService
from app.infrastructure.db.session import DatabaseSessionManager

logger = get_logger(__name__)


class AuthRepositoryFactory(Protocol):
    def __call__(self, session) -> AuthUserRepository: ...


@dataclass(slots=True)
class AuthSessionResult:
    user: AuthUser
    access_token: str
    refresh_token: str
    token_type: str = "Bearer"
    expires_in: int = 3600
    # True only when this sign-in created the account (Google sign-up); analytics uses it to
    # tell a registration from a returning login.
    created: bool = False


@dataclass(slots=True)
class RegistrationResult:
    user: AuthUser | None
    email: str
    verification_required: bool
    dev_verification_token: str | None = None


class AuthService(AuthenticationService):
    def __init__(
        self,
        *,
        settings: Settings,
        db_session_manager: DatabaseSessionManager,
        password_hasher: PasswordHasher,
        access_token_service: AccessTokenService,
        google_token_verifier: GoogleIdTokenVerifier,
        repository_factory: AuthRepositoryFactory,
    ) -> None:
        self.settings = settings
        self.db_session_manager = db_session_manager
        self.password_hasher = password_hasher
        self.access_token_service = access_token_service
        self.email_verification_token_service = JoseEmailVerificationTokenService(settings)
        self.email_verification_sender = EmailVerificationSender(settings)
        self.google_token_verifier = google_token_verifier
        self.repository_factory = repository_factory

    def register(
        self,
        email: str,
        password: str,
        name: str,
        preferred_language: str = "ru",
        accept_terms: bool = False,
        accept_privacy: bool = False,
    ) -> RegistrationResult:
        normalized_email = self._normalize_email(email)
        self._validate_password(password)
        normalized_name = self._validate_name(name)
        self._validate_preferred_language(preferred_language)
        self._validate_legal_acceptance(accept_terms=accept_terms, accept_privacy=accept_privacy)

        try:
            with self.db_session_manager.session_scope() as session:
                repository = self.repository_factory(session)
                if repository.get_users_by_email(normalized_email):
                    # Keep public registration responses indistinguishable for existing and
                    # new addresses. Never create a second account for a normalized email.
                    return RegistrationResult(
                        user=None,
                        email=normalized_email,
                        verification_required=True,
                    )

                user = repository.create(
                    email=normalized_email,
                    password_hash=self.password_hasher.hash_password(password),
                    name=normalized_name,
                    preferred_language=preferred_language,
                    email_verified=False,
                    is_moderator=False,
                    accepted_terms_version=CURRENT_TERMS_VERSION,
                    accepted_privacy_version=CURRENT_PRIVACY_VERSION,
                    accepted_legal_at=datetime.now(UTC),
                )
                token = self.email_verification_token_service.issue_token(
                    user_id=user.id,
                    email=user.email,
                )
                self._emit_verification_link(user.email, token, user.preferred_language)
                return RegistrationResult(
                    user=user,
                    email=user.email,
                    verification_required=True,
                    dev_verification_token=token if self._is_dev_verification_flow else None,
                )
        except IntegrityError:
            # A concurrent registration can win the unique-email constraint after our
            # initial lookup. Return the same generic result if that address now exists.
            with self.db_session_manager.session_scope() as session:
                repository = self.repository_factory(session)
                if repository.get_users_by_email(normalized_email):
                    return RegistrationResult(
                        user=None,
                        email=normalized_email,
                        verification_required=True,
                    )
            raise

    def authenticate_with_password(self, email: str, password: str) -> AuthSessionResult:
        normalized_email = self._normalize_email(email)
        self._validate_password(password)

        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            matching_users = repository.get_users_by_email(normalized_email)
            if len(matching_users) > 1:
                raise api_error(
                    401,
                    "INVALID_CREDENTIALS",
                    "Invalid email or password.",
                )
            user = matching_users[0] if matching_users else None
            if user is None or not user.password_hash:
                raise api_error(
                    401,
                    "INVALID_CREDENTIALS",
                    "Invalid email or password.",
                )
            if not self.password_hasher.verify_password(password, user.password_hash):
                raise api_error(
                    401,
                    "INVALID_CREDENTIALS",
                    "Invalid email or password.",
                )
            if not user.is_active:
                raise api_error(403, "ACCOUNT_DISABLED", "Account is disabled.")
            if not user.email_verified:
                raise api_error(
                    401,
                    "EMAIL_NOT_VERIFIED",
                    "Please confirm your email before signing in.",
                )

            now = datetime.now(UTC)
            user = repository.update_last_login_at(user.id, now) or user
            principal = self._principal_from_user(user)

        return self._issue_session(user, principal)

    def resend_verification(self, email: str) -> str | None:
        normalized_email = self._normalize_email(email)
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            matching_users = repository.get_users_by_email(normalized_email)
            if len(matching_users) != 1:
                return None
            user = matching_users[0]
            if user.email_verified or not user.is_active:
                return None
            token = self.email_verification_token_service.issue_token(
                user_id=user.id,
                email=user.email,
            )
            self._emit_verification_link(user.email, token, user.preferred_language)
            return token if self._is_dev_verification_flow else None

    def verify_email(self, token: str) -> AuthUser:
        claims = self.email_verification_token_service.decode_token(token)
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_id(claims.user_id)
            if user is None or not user.is_active:
                raise api_error(404, "USER_NOT_FOUND", "User not found.")
            if self._normalize_email(user.email) != self._normalize_email(claims.email):
                raise api_error(
                    401,
                    "INVALID_VERIFICATION_TOKEN",
                    "Invalid or expired verification token.",
                )
            if user.email_verified:
                return user
            verified = repository.mark_email_verified(user.id)
            if verified is None:
                raise api_error(404, "USER_NOT_FOUND", "User not found.")
            return verified

    def authenticate_with_google_id_token(
        self,
        id_token: str,
        *,
        accept_terms: bool = False,
        accept_privacy: bool = False,
        password: str | None = None,
        preferred_language: str | None = None,
    ) -> AuthSessionResult:
        claims = self.google_token_verifier.verify(id_token)
        # Used only when this sign-in creates the account; existing accounts keep theirs.
        new_account_language = preferred_language or "ru"
        self._validate_preferred_language(new_account_language)
        self._validate_google_identity_claims(claims)
        assert claims.email is not None and claims.sub is not None

        normalized_email = self._normalize_email(claims.email)

        try:
            return self._authenticate_verified_google(
                normalized_email,
                claims,
                accept_terms,
                accept_privacy,
                password,
                new_account_language,
            )
        except IntegrityError:
            # Re-read after a concurrent create/link and apply the same safe matching rules.
            try:
                return self._authenticate_verified_google(
                    normalized_email,
                    claims,
                    accept_terms,
                    accept_privacy,
                    password,
                    new_account_language,
                )
            except IntegrityError as retry_exc:
                raise api_error(
                    409, "GOOGLE_IDENTITY_CONFLICT", "Google identity could not be connected."
                ) from retry_exc

    def _authenticate_verified_google(
        self,
        normalized_email: str,
        claims: GoogleIdTokenClaims,
        accept_terms: bool,
        accept_privacy: bool,
        password: str | None,
        new_account_language: str = "ru",
    ) -> AuthSessionResult:
        assert claims.sub is not None
        subject = claims.sub
        created = False
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_google_subject(subject)
            if user is not None:
                user = repository.get_by_id_for_update(user.id)
            if user is None:
                email_users = repository.get_users_by_email(normalized_email)
                if len(email_users) > 1:
                    raise api_error(
                        409,
                        "GOOGLE_IDENTITY_CONFLICT",
                        "Google identity could not be connected.",
                    )
                if email_users:
                    email_user = email_users[0]
                    if not email_user.is_active:
                        raise api_error(403, "ACCOUNT_DISABLED", "Account is disabled.")
                    user = repository.get_by_id_for_update(email_user.id)
                    if user is None:
                        raise api_error(
                            409,
                            "GOOGLE_IDENTITY_CONFLICT",
                            "Google identity could not be connected.",
                        )
                    if user.google_subject is not None and user.google_subject != subject:
                        raise api_error(
                            409,
                            "GOOGLE_IDENTITY_CONFLICT",
                            "Google identity could not be connected.",
                        )
                    if not user.is_active:
                        raise api_error(403, "ACCOUNT_DISABLED", "Account is disabled.")
                    if self._normalize_email(user.email) != normalized_email:
                        raise api_error(409, "GOOGLE_IDENTITY_CONFLICT", "Unable to sign in.")
                    if user.google_subject is None:
                        # A verified Google email is not proof of historical account ownership.
                        # Only already-verified consumer Gmail addresses can skip the password.
                        if not user.email_verified:
                            raise api_error(
                                409,
                                "GOOGLE_ACCOUNT_UNVERIFIED",
                                "Sign in with email and password to finish email verification "
                                "first. If you did not create this account, contact support.",
                            )
                        if not self._is_consumer_gmail_address(normalized_email):
                            if user.password_hash is None:
                                raise api_error(
                                    409,
                                    "GOOGLE_IDENTITY_CONFLICT",
                                    "Unable to sign in. Contact support to recover your account.",
                                )
                            if password is None:
                                raise api_error(
                                    409,
                                    "GOOGLE_PASSWORD_REQUIRED",
                                    "Confirm your Mushukistan password to continue.",
                                )
                            if not self.password_hasher.verify_password(
                                password, user.password_hash
                            ):
                                raise api_error(401, "INVALID_CREDENTIALS", "Incorrect password.")
                    user.google_subject = subject
                    user.legacy_google_unbound = False
                    user = repository.save(user)
            if user is not None and not user.is_active:
                raise api_error(403, "ACCOUNT_DISABLED", "Account is disabled.")

            if user is None:
                self._validate_legal_acceptance(
                    accept_terms=accept_terms,
                    accept_privacy=accept_privacy,
                )
                user = repository.create(
                    email=normalized_email,
                    password_hash=None,
                    google_subject=subject,
                    name=claims.name,
                    preferred_language=new_account_language,
                    email_verified=self._is_google_email_authoritative(claims),
                    is_moderator=False,
                    accepted_terms_version=CURRENT_TERMS_VERSION,
                    accepted_privacy_version=CURRENT_PRIVACY_VERSION,
                    accepted_legal_at=datetime.now(UTC),
                )
                created = True
            else:
                if not self._has_current_legal_acceptance(user) and (
                    accept_terms and accept_privacy
                ):
                    # Outdated acceptance is not a reason to refuse a valid Google sign-in
                    # (that would lock people out). Without explicit consent in this request
                    # the session is issued and the client must ask via /auth/legal/accept.
                    user.accepted_terms_version = CURRENT_TERMS_VERSION
                    user.accepted_privacy_version = CURRENT_PRIVACY_VERSION
                    user.accepted_legal_at = datetime.now(UTC)
                if self._is_google_email_authoritative(
                    claims
                ) and normalized_email == self._normalize_email(user.email):
                    user.email_verified = True
                if claims.name and not user.name:
                    user.name = claims.name
                user = repository.save(user)

            user = repository.update_last_login_at(user.id, datetime.now(UTC)) or user
            principal = self._principal_from_user(user)

        result = self._issue_session(user, principal)
        result.created = created
        return result

    def accept_legal(
        self,
        user_id: UUID,
        *,
        accept_terms: bool,
        accept_privacy: bool,
        terms_version: str,
        privacy_version: str,
    ) -> AuthUser:
        """Record an explicit acceptance of the *current* documents.

        The client must name the versions it showed; a stale screen is refused (409) so a
        user can never be recorded as accepting text they did not see. Sessions are untouched.
        """
        self._validate_legal_acceptance(accept_terms=accept_terms, accept_privacy=accept_privacy)
        if terms_version != CURRENT_TERMS_VERSION or privacy_version != CURRENT_PRIVACY_VERSION:
            raise api_error(
                409,
                "LEGAL_VERSION_MISMATCH",
                "The documents changed. Review the current versions and accept again.",
                details={
                    "current_terms_version": CURRENT_TERMS_VERSION,
                    "current_privacy_version": CURRENT_PRIVACY_VERSION,
                },
            )
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_id_for_update(user_id)
            if user is None or not user.is_active:
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")
            if self._has_current_legal_acceptance(user):
                return user  # idempotent: keep the original acceptance time
            user.accepted_terms_version = CURRENT_TERMS_VERSION
            user.accepted_privacy_version = CURRENT_PRIVACY_VERSION
            user.accepted_legal_at = datetime.now(UTC)
            logger.info(
                "legal_acceptance_recorded",
                user_id=str(user.id),
                terms_version=CURRENT_TERMS_VERSION,
                privacy_version=CURRENT_PRIVACY_VERSION,
            )
            return repository.save(user)

    def get_sign_in_methods(self, user_id: UUID) -> dict[str, bool]:
        with self.db_session_manager.session_scope() as session:
            user = self.repository_factory(session).get_by_id(user_id)
            if user is None or not user.is_active:
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")
            return {
                "has_password": user.password_hash is not None,
                "google_connected": user.google_subject is not None or user.legacy_google_unbound,
                "email_verified": user.email_verified,
            }

    def change_password(
        self, user_id: UUID, current_password: str, new_password: str, confirmation: str
    ) -> None:
        self._validate_new_password(new_password, confirmation)
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_id_for_update(user_id)
            if user is None or not user.is_active:
                raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")
            if user.password_hash is None:
                raise api_error(409, "PASSWORD_NOT_SET", "Password is not set.")
            if not self.password_hasher.verify_password(current_password, user.password_hash):
                raise api_error(401, "INVALID_CREDENTIALS", "Invalid current password.")
            user.password_hash = self.password_hasher.hash_password(new_password)
            repository.save(user)

    @classmethod
    def _validate_new_password(cls, password: str, confirmation: str) -> None:
        cls._validate_password(password)
        if password != confirmation:
            raise api_error(
                422,
                "VALIDATION_ERROR",
                "Validation failed.",
                details={"confirm_password": ["does_not_match"]},
            )

    def refresh_session(self, refresh_token: str) -> AuthSessionResult:
        token = refresh_token.strip()
        if not token:
            raise api_error(401, "INVALID_REFRESH_TOKEN", "Invalid or expired session.")

        now = datetime.now(UTC)
        token_hash = self._hash_refresh_token(token)
        new_expires_at = now + timedelta(days=self.settings.refresh_session_exp_days)

        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            refresh_session = repository.get_refresh_session_by_hash(token_hash)
            if (
                refresh_session is None
                or refresh_session.revoked_at is not None
                or refresh_session.expires_at <= now
            ):
                raise api_error(401, "INVALID_REFRESH_TOKEN", "Invalid or expired session.")

            user = repository.get_by_id(refresh_session.user_id)
            if user is None:
                raise api_error(401, "INVALID_REFRESH_TOKEN", "Invalid or expired session.")
            if not user.is_active:
                repository.revoke_user_refresh_sessions(user.id, now)
            else:
                renewed = repository.rotate_refresh_session(
                    refresh_session.id,
                    new_token_hash=token_hash,
                    expires_at=new_expires_at,
                    used_at=now,
                )
                if renewed is None:
                    raise api_error(401, "INVALID_REFRESH_TOKEN", "Invalid or expired session.")
                user = repository.update_last_login_at(user.id, now) or user
                principal = self._principal_from_user(user)

        # Raise after commit so suspension revocation survives a later reactivation.
        if not user.is_active:
            raise api_error(403, "ACCOUNT_DISABLED", "Account is disabled.")

        access_token = self.access_token_service.issue_access_token(principal)
        return AuthSessionResult(
            user=user,
            access_token=access_token,
            refresh_token=token,
            expires_in=self.settings.jwt_access_token_exp_minutes * 60,
        )

    def revoke_refresh_session(
        self, refresh_token: str | None, user_id: UUID | None = None
    ) -> None:
        now = datetime.now(UTC)
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            if isinstance(refresh_token, str) and refresh_token.strip():
                session_record = repository.get_refresh_session_by_hash(
                    self._hash_refresh_token(refresh_token.strip())
                )
                if session_record is not None and (
                    user_id is None or session_record.user_id == user_id
                ):
                    repository.revoke_refresh_session(session_record.token_hash, now)
                return
            if user_id is not None:
                repository.revoke_user_refresh_sessions(user_id, now)

    def resolve_bearer_token(self, token: str) -> AuthenticatedPrincipal:
        principal = self.access_token_service.decode_access_token(token)

        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            user = repository.get_by_id(principal.user_id)
            if user is None:
                raise api_error(
                    401,
                    "UNAUTHORIZED",
                    "Missing or invalid Authorization header.",
                )
            if not user.is_active:
                raise api_error(403, "ACCOUNT_DISABLED", "Account is disabled.")

            expected_role = Role.MODERATOR if user.is_moderator else Role.USER
            if principal.role != expected_role:
                raise api_error(
                    401,
                    "UNAUTHORIZED",
                    "Missing or invalid Authorization header.",
                )
            return AuthenticatedPrincipal(
                user_id=user.id,
                role=expected_role,
                is_active=user.is_active,
            )

    def _issue_session(
        self,
        user: AuthUser,
        principal: AuthenticatedPrincipal,
    ) -> AuthSessionResult:
        refresh_token = self._generate_refresh_token()
        refresh_expires_at = datetime.now(UTC) + timedelta(
            days=self.settings.refresh_session_exp_days
        )
        with self.db_session_manager.session_scope() as session:
            repository = self.repository_factory(session)
            repository.create_refresh_session(
                user_id=user.id,
                token_hash=self._hash_refresh_token(refresh_token),
                expires_at=refresh_expires_at,
            )

        access_token = self.access_token_service.issue_access_token(principal)
        return AuthSessionResult(
            user=user,
            access_token=access_token,
            refresh_token=refresh_token,
            expires_in=self.settings.jwt_access_token_exp_minutes * 60,
        )

    @staticmethod
    def _generate_refresh_token() -> str:
        return secrets.token_urlsafe(48)

    @staticmethod
    def _hash_refresh_token(token: str) -> str:
        return hashlib.sha256(token.encode("utf-8")).hexdigest()

    @staticmethod
    def _normalize_email(email: str) -> str:
        return email.strip().lower()

    @staticmethod
    def _validate_google_identity_claims(claims: GoogleIdTokenClaims) -> None:
        if not isinstance(claims.email, str) or not claims.email.strip():
            raise api_error(400, "GOOGLE_EMAIL_MISSING", "Google token is missing an email claim.")
        if (
            claims.email_verified is not True
            or not isinstance(claims.sub, str)
            or not claims.sub.strip()
            or claims.sub != claims.sub.strip()
        ):
            raise api_error(401, "INVALID_GOOGLE_TOKEN", "Invalid Google token.")

    @classmethod
    def _is_google_email_authoritative(cls, claims: GoogleIdTokenClaims) -> bool:
        return bool(
            claims.email and (cls._is_consumer_gmail_address(claims.email) or claims.hosted_domain)
        )

    @staticmethod
    def _is_consumer_gmail_address(email: str) -> bool:
        return email.rsplit("@", 1)[-1].lower() in {"gmail.com", "googlemail.com"}

    @staticmethod
    def _validate_password(password: str) -> None:
        if len(password) < 8 or len(password) > 128:
            raise api_error(
                422,
                "VALIDATION_ERROR",
                "Validation failed.",
                details={"password": ["length_must_be_between_8_and_128"]},
            )

    @staticmethod
    def _validate_preferred_language(preferred_language: str) -> None:
        if preferred_language not in {"en", "uz", "ru"}:
            raise api_error(
                422,
                "VALIDATION_ERROR",
                "Validation failed.",
                details={"preferred_language": ["unsupported"]},
            )

    @staticmethod
    def _validate_name(name: str) -> str:
        normalized_name = name.strip()
        if not normalized_name:
            raise api_error(
                422,
                "VALIDATION_ERROR",
                "Validation failed.",
                details={"name": ["required"]},
            )
        if len(normalized_name) > 100:
            raise api_error(
                422,
                "VALIDATION_ERROR",
                "Validation failed.",
                details={"name": ["max_length_100"]},
            )
        return normalized_name

    @staticmethod
    def _validate_legal_acceptance(*, accept_terms: bool, accept_privacy: bool) -> None:
        if not accept_terms or not accept_privacy:
            raise api_error(
                422,
                "LEGAL_ACCEPTANCE_REQUIRED",
                "Terms of Service and Privacy Policy acceptance is required.",
                details={
                    "accept_terms": ["required_true"],
                    "accept_privacy": ["required_true"],
                },
            )

    @staticmethod
    def _has_current_legal_acceptance(user: AuthUser) -> bool:
        return (
            user.accepted_terms_version == CURRENT_TERMS_VERSION
            and user.accepted_privacy_version == CURRENT_PRIVACY_VERSION
            and user.accepted_legal_at is not None
        )

    @staticmethod
    def _principal_from_user(user: AuthUser) -> AuthenticatedPrincipal:
        return AuthenticatedPrincipal(
            user_id=user.id,
            role=Role.MODERATOR if user.is_moderator else Role.USER,
            is_active=user.is_active,
        )

    @property
    def _is_dev_verification_flow(self) -> bool:
        return self.settings.allows_dev_diagnostics

    def _emit_verification_link(self, email: str, token: str, language: str | None) -> None:
        self.email_verification_sender.send_verification_email(
            email=email, token=token, language=language
        )
        logger.info(
            "email_verification_issued",
            email_domain=email.rsplit("@", 1)[-1],
        )
