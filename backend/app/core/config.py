from functools import lru_cache
from ipaddress import IPv4Network, IPv6Network, ip_network
from pathlib import Path
from typing import Self
from uuid import UUID

from cryptography.fernet import Fernet
from pydantic import Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

DEVELOPMENT_ENVIRONMENTS = frozenset({"development", "test"})
PRODUCTION_ENVIRONMENTS = frozenset({"production", "staging"})
KNOWN_ENVIRONMENTS = DEVELOPMENT_ENVIRONMENTS | PRODUCTION_ENVIRONMENTS


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", env_file_encoding="utf-8", extra="ignore")

    app_name: str = Field(default="Mushukistan API", alias="APP_NAME")
    # Fail closed: an unset APP_ENV means production. Development-only behaviour (returning
    # verification tokens in API responses, skipping email delivery, weak secrets, open docs)
    # must be requested explicitly with APP_ENV=development or APP_ENV=test.
    app_env: str = Field(default="production", alias="APP_ENV")
    app_debug: bool = Field(default=False, alias="APP_DEBUG")
    enable_api_docs: bool = Field(default=False, alias="ENABLE_API_DOCS")

    posthog_project_token: str = Field(default="", alias="POSTHOG_PROJECT_TOKEN")
    posthog_host: str = Field(default="", alias="POSTHOG_HOST")
    # Analytics are optional by default. Set POSTHOG_REQUIRED=true to fail startup instead when
    # PostHog is not configured or cannot be initialised.
    posthog_required: bool = Field(default=False, alias="POSTHOG_REQUIRED")
    # Deleting a deleted account's PostHog person and events (PRIV-01). The personal API key needs
    # only the person:write scope; the host is the app host (https://eu.posthog.com), not the
    # ingestion host. Optional: until all three are set, the jobs wait.
    posthog_api_host: str = Field(default="", alias="POSTHOG_API_HOST")
    posthog_project_id: str = Field(default="", alias="POSTHOG_PROJECT_ID")
    posthog_personal_api_key: str = Field(default="", alias="POSTHOG_PERSONAL_API_KEY")
    # Comma-separated account ids (UUIDs) of team, QA and test accounts. They are marked
    # $internal_or_test_user in PostHog so the test-account filter excludes them. Keep the list
    # in the server's .env only (the repository is public).
    analytics_internal_user_ids_value: str = Field(default="", alias="ANALYTICS_INTERNAL_USER_IDS")

    api_prefix: str = Field(default="/api/v1", alias="API_PREFIX")
    cors_allowed_origins: str = Field(default="", alias="CORS_ALLOWED_ORIGINS")

    postgres_db: str = Field(default="mushukistan", alias="POSTGRES_DB")
    postgres_user: str = Field(default="mushukistan", alias="POSTGRES_USER")
    postgres_password: str = Field(default="change_me", alias="POSTGRES_PASSWORD")
    database_url: str = Field(
        default="postgresql+psycopg://mushukistan:mushukistan@db:5432/mushukistan",
        alias="DATABASE_URL",
    )

    # API request limits (load audit LT-02). A request never waits more than the pool timeout for
    # a connection, and Postgres cancels statements that outlive the client's 15 s timeout.
    db_pool_timeout_seconds: float = Field(default=3, gt=0, alias="DB_POOL_TIMEOUT_SECONDS")
    db_statement_timeout_ms: int = Field(default=15_000, ge=0, alias="DB_STATEMENT_TIMEOUT_MS")
    db_lock_timeout_ms: int = Field(default=3_000, ge=0, alias="DB_LOCK_TIMEOUT_MS")
    db_idle_in_transaction_timeout_ms: int = Field(
        default=15_000, ge=0, alias="DB_IDLE_IN_TRANSACTION_TIMEOUT_MS"
    )
    # Requests handled at once before new ones are answered 503 SERVICE_BUSY (LT-18). Sized
    # above the thread pool (40) so normal bursts queue briefly, but a spike cannot leave a
    # backlog that keeps the API busy long after the clients left.
    max_in_flight_requests: int = Field(default=48, ge=1, alias="MAX_IN_FLIGHT_REQUESTS")
    service_busy_retry_after_seconds: int = Field(
        default=5, ge=1, alias="SERVICE_BUSY_RETRY_AFTER_SECONDS"
    )

    jwt_secret_key: str = Field(default="change-me", alias="JWT_SECRET_KEY")
    jwt_algorithm: str = Field(default="HS256", alias="JWT_ALGORITHM")
    jwt_access_token_exp_minutes: int = Field(default=60, alias="JWT_ACCESS_TOKEN_EXP_MINUTES")
    refresh_session_exp_days: int = Field(default=30, alias="REFRESH_SESSION_EXP_DAYS")
    jwt_clock_skew_seconds: int = Field(default=60, alias="JWT_CLOCK_SKEW_SECONDS")
    jwt_issuer: str = Field(default="mushukistan-api", alias="JWT_ISSUER")
    jwt_audience: str = Field(default="mushukistan-mobile", alias="JWT_AUDIENCE")
    email_verification_token_exp_hours: int = Field(
        default=24,
        alias="EMAIL_VERIFICATION_TOKEN_EXP_HOURS",
    )
    account_deletion_token_exp_hours: int = Field(
        default=24,
        alias="ACCOUNT_DELETION_TOKEN_EXP_HOURS",
    )
    public_app_base_url: str = Field(default="", alias="PUBLIC_APP_BASE_URL")
    # Password reset (RET-03, ADR-0029): link lifetime, per-account limits and a global daily
    # cap on reset emails (the Resend free plan allows 100 emails a day in total).
    password_reset_token_exp_minutes: int = Field(
        default=60, ge=5, alias="PASSWORD_RESET_TOKEN_EXP_MINUTES"
    )
    password_reset_max_per_hour: int = Field(default=3, ge=1, alias="PASSWORD_RESET_MAX_PER_HOUR")
    password_reset_min_interval_seconds: int = Field(
        default=60, ge=0, alias="PASSWORD_RESET_MIN_INTERVAL_SECONDS"
    )
    password_reset_daily_email_cap: int = Field(
        default=30, ge=0, alias="PASSWORD_RESET_DAILY_EMAIL_CAP"
    )
    resend_api_key: str = Field(default="", alias="RESEND_API_KEY")
    resend_from_email: str = Field(
        default="noreply@mushukistan.uz",
        alias="RESEND_FROM_EMAIL",
    )

    telegram_bot_token: str = Field(default="", alias="TELEGRAM_BOT_TOKEN")
    telegram_feedback_chat_id: str = Field(default="", alias="TELEGRAM_FEEDBACK_CHAT_ID")

    # Production observability (LT-20, docs/OBSERVABILITY_PLAN.md). One summary per interval to
    # PostHog and the log; critical alerts to Telegram (the feedback bot; its chat unless
    # TELEGRAM_OPS_CHAT_ID is set). Thresholds come from the measured 30-user capacity.
    ops_metrics_enabled: bool = Field(default=True, alias="OPS_METRICS_ENABLED")
    ops_metrics_interval_seconds: float = Field(
        default=60, ge=5, alias="OPS_METRICS_INTERVAL_SECONDS"
    )
    ops_alerts_enabled: bool = Field(default=True, alias="OPS_ALERTS_ENABLED")
    telegram_ops_chat_id: str = Field(default="", alias="TELEGRAM_OPS_CHAT_ID")
    app_release: str = Field(default="", alias="APP_RELEASE")
    ops_alert_feed_p95_ms: float = Field(default=500, gt=0, alias="OPS_ALERT_FEED_P95_MS")
    ops_alert_map_p95_ms: float = Field(default=700, gt=0, alias="OPS_ALERT_MAP_P95_MS")
    ops_alert_active_users: int = Field(default=28, ge=1, alias="OPS_ALERT_ACTIVE_USERS")
    ops_alert_requests_per_second: float = Field(
        default=6.5, gt=0, alias="OPS_ALERT_REQUESTS_PER_SECOND"
    )
    feedback_rate_limit_per_hour: int = Field(default=3, alias="FEEDBACK_RATE_LIMIT_PER_HOUR")
    # Forum (ADR-0026). The Telegram chat linked from the Forum screen; empty hides the card.
    forum_chat_url: str = Field(default="https://t.me/mushukistan_chat", alias="FORUM_CHAT_URL")
    # Topics one account may create per rolling hour (moderators are exempt, to seed topics).
    forum_topic_create_limit_per_hour: int = Field(
        default=5, ge=1, alias="FORUM_TOPIC_CREATE_LIMIT_PER_HOUR"
    )
    # Friend requests one account may send per rolling hour and day, and to one person per
    # rolling 7 days (docs/FRIENDS.md). Cancelled and declined requests count too.
    friend_request_limit_per_hour: int = Field(
        default=20, ge=1, alias="FRIEND_REQUEST_LIMIT_PER_HOUR"
    )
    friend_request_limit_per_day: int = Field(
        default=50, ge=1, alias="FRIEND_REQUEST_LIMIT_PER_DAY"
    )
    friend_request_limit_per_recipient_week: int = Field(
        default=3, ge=1, alias="FRIEND_REQUEST_LIMIT_PER_RECIPIENT_WEEK"
    )

    rate_limit_enabled: bool = Field(default=True, alias="RATE_LIMIT_ENABLED")
    rate_limit_auth_per_minute: int = Field(default=10, alias="RATE_LIMIT_AUTH_PER_MINUTE")
    # POST /auth/password-reset-requests: its own, smaller per-IP bucket (each request may send
    # an email to someone else's address).
    rate_limit_password_reset_per_minute: int = Field(
        default=3, ge=1, alias="RATE_LIMIT_PASSWORD_RESET_PER_MINUTE"
    )
    rate_limit_anon_per_minute: int = Field(default=30, alias="RATE_LIMIT_ANON_PER_MINUTE")
    rate_limit_public_read_per_minute: int = Field(
        default=180,
        alias="RATE_LIMIT_PUBLIC_READ_PER_MINUTE",
    )
    rate_limit_user_per_minute: int = Field(default=60, alias="RATE_LIMIT_USER_PER_MINUTE")
    rate_limit_upload_per_minute: int = Field(default=10, alias="RATE_LIMIT_UPLOAD_PER_MINUTE")
    # PATCH /forum/topics/{id}: per-user bucket for topic edits.
    rate_limit_forum_edit_per_minute: int = Field(
        default=10, ge=1, alias="RATE_LIMIT_FORUM_EDIT_PER_MINUTE"
    )
    # Load audit FIX-7. View telemetry (views/seen, .../views) has its own bucket; unset means
    # "same number as the caller's normal bucket" (anon per IP, or per user when signed in).
    rate_limit_telemetry_per_minute: int | None = Field(
        default=None, ge=1, alias="RATE_LIMIT_TELEMETRY_PER_MINUTE"
    )
    # POST /auth/refresh is limited per refresh session, plus a per-IP backstop against floods
    # of made-up tokens. Login and registration stay on the per-IP auth limit.
    rate_limit_refresh_per_minute: int = Field(
        default=10, ge=1, alias="RATE_LIMIT_REFRESH_PER_MINUTE"
    )
    rate_limit_refresh_ip_per_minute: int = Field(
        default=120, ge=1, alias="RATE_LIMIT_REFRESH_IP_PER_MINUTE"
    )
    # Contact reveal: unique posts whose owner contact a user may view per rolling window.
    contact_reveal_max_per_day: int = Field(default=15, ge=1, alias="CONTACT_REVEAL_MAX_PER_DAY")
    contact_reveal_max_per_week: int = Field(default=40, ge=1, alias="CONTACT_REVEAL_MAX_PER_WEEK")
    contact_reveal_min_account_age_hours: int = Field(
        default=0, ge=0, alias="CONTACT_REVEAL_MIN_ACCOUNT_AGE_HOURS"
    )
    # Old app versions read contact details from the detail response. While this is true they still
    # get them (signed in, non-owner, within the same reveal quota). Turn off after they are gone.
    contact_legacy_detail_enabled: bool = Field(default=True, alias="CONTACT_LEGACY_DETAIL_ENABLED")
    rate_limit_backend: str = Field(default="memory", alias="RATE_LIMIT_BACKEND")
    rate_limit_redis_url: str = Field(default="", alias="RATE_LIMIT_REDIS_URL")
    trusted_proxy_cidrs_value: str = Field(
        default="127.0.0.1/32,::1/128,172.16.0.0/12",
        alias="TRUSTED_PROXY_CIDRS",
    )

    @property
    def trusted_proxy_cidrs(self) -> list[IPv4Network | IPv6Network]:
        return [
            ip_network(value.strip(), strict=False)
            for value in self.trusted_proxy_cidrs_value.split(",")
            if value.strip()
        ]

    comment_edit_window_minutes: int = Field(
        default=30,
        ge=1,
        alias="COMMENT_EDIT_WINDOW_MINUTES",
    )

    google_oauth_client_id: str = Field(default="", alias="GOOGLE_OAUTH_CLIENT_ID")
    firebase_credentials_file: str = Field(default="", alias="FIREBASE_CREDENTIALS_FILE")
    firebase_project_id: str = Field(default="", alias="FIREBASE_PROJECT_ID")
    push_token_encryption_key: str = Field(default="", alias="PUSH_TOKEN_ENCRYPTION_KEY")

    @property
    def analytics_internal_user_ids(self) -> frozenset[str]:
        """Valid UUIDs from ANALYTICS_INTERNAL_USER_IDS, normalised; malformed entries ignored."""
        ids: set[str] = set()
        for value in self.analytics_internal_user_ids_value.split(","):
            try:
                ids.add(str(UUID(value.strip())))
            except ValueError:
                continue
        return frozenset(ids)

    @property
    def google_oauth_client_ids(self) -> list[str]:
        return [
            client_id.strip()
            for client_id in self.google_oauth_client_id.split(",")
            if client_id.strip()
        ]

    r2_account_id: str = Field(default="", alias="R2_ACCOUNT_ID")
    r2_access_key_id: str = Field(default="", alias="R2_ACCESS_KEY_ID")
    r2_secret_access_key: str = Field(default="", alias="R2_SECRET_ACCESS_KEY")
    r2_bucket: str = Field(default="mushukistan-media", alias="R2_BUCKET")
    r2_public_base_url: str = Field(default="", alias="R2_PUBLIC_BASE_URL")
    # Deleted and removed publication photos (SEC-04, ADR-0028): moved to this private bucket,
    # purged from the Cloudflare cache, then deleted for good after 7 days. Optional: until both
    # are set, those jobs wait in media_deletion_jobs and the worker logs a warning.
    r2_trash_bucket: str = Field(default="", alias="R2_TRASH_BUCKET")
    cloudflare_zone_id: str = Field(default="", alias="CLOUDFLARE_ZONE_ID")
    cloudflare_cache_purge_token: str = Field(default="", alias="CLOUDFLARE_CACHE_PURGE_TOKEN")
    media_storage_root: str = Field(default=".data/media", alias="MEDIA_STORAGE_ROOT")

    @field_validator("forum_chat_url", mode="after")
    @classmethod
    def _validate_forum_chat_url(cls, value: str) -> str:
        value = value.strip()
        if value and not (value.startswith("https://") and len(value) > len("https://")):
            raise ValueError("FORUM_CHAT_URL must be empty or an https:// link.")
        return value

    @field_validator("app_env", mode="before")
    @classmethod
    def normalize_app_env(cls, value: object) -> str:
        normalized = str(value).strip().casefold()
        if normalized not in KNOWN_ENVIRONMENTS:
            raise ValueError(
                "APP_ENV must be one of: " + ", ".join(sorted(KNOWN_ENVIRONMENTS)) + "."
            )
        return normalized

    @property
    def is_production_like(self) -> bool:
        return self.app_env in PRODUCTION_ENVIRONMENTS

    @property
    def allows_dev_diagnostics(self) -> bool:
        """True only for explicit development/test runs (tokens in responses, no email)."""
        return self.app_env in DEVELOPMENT_ENVIRONMENTS

    @property
    def allowed_cors_origins(self) -> list[str]:
        return [
            origin.strip().rstrip("/")
            for origin in self.cors_allowed_origins.split(",")
            if origin.strip()
        ]

    @model_validator(mode="after")
    def validate_production_settings(self) -> Self:
        if not self.is_production_like:
            return self

        insecure_values = {"", "change_me", "change-me", "mushukistan"}
        errors: list[str] = []
        if self.app_debug:
            errors.append("APP_DEBUG must be false in production.")
        if not self.rate_limit_enabled:
            errors.append("RATE_LIMIT_ENABLED must be true in production.")
        if self.jwt_algorithm not in {"HS256", "HS384", "HS512"}:
            errors.append("JWT_ALGORITHM must be one of HS256, HS384 or HS512.")
        if self.jwt_secret_key in insecure_values or len(self.jwt_secret_key) < 32:
            errors.append("JWT_SECRET_KEY must be set to a strong production secret.")
        if self.postgres_password in insecure_values:
            errors.append("POSTGRES_PASSWORD must be changed for production.")
        if not self.allowed_cors_origins:
            errors.append("CORS_ALLOWED_ORIGINS must include the production frontend origin.")
        if not self.public_app_base_url:
            errors.append("PUBLIC_APP_BASE_URL must be set for email verification links.")
        if not self.resend_api_key:
            errors.append("RESEND_API_KEY must be set for production email delivery.")
        if not self.resend_from_email:
            errors.append("RESEND_FROM_EMAIL must be set to a verified sender address.")
        if not self.google_oauth_client_ids:
            errors.append("GOOGLE_OAUTH_CLIENT_ID must be set for production Google sign-in.")
        if not all((self.r2_account_id, self.r2_access_key_id, self.r2_secret_access_key)):
            errors.append("Complete Cloudflare R2 credentials are required in production.")
        if not self.r2_public_base_url:
            errors.append("R2_PUBLIC_BASE_URL must be set to a client-readable media origin.")
        push_values = (
            self.firebase_credentials_file,
            self.firebase_project_id,
            self.push_token_encryption_key,
        )
        if any(push_values):
            if not all(push_values):
                errors.append(
                    "FCM push requires its credential file, project ID, and encryption key."
                )
            else:
                if not Path(self.firebase_credentials_file).is_file():
                    errors.append("FIREBASE_CREDENTIALS_FILE must name an existing private file.")
                else:
                    try:
                        from firebase_admin import credentials

                        certificate = credentials.Certificate(self.firebase_credentials_file)
                        if certificate.project_id != self.firebase_project_id:
                            raise ValueError("Firebase project mismatch")
                    except Exception:
                        errors.append(
                            "FIREBASE_CREDENTIALS_FILE must contain a valid service account "
                            "for FIREBASE_PROJECT_ID."
                        )
                try:
                    Fernet(self.push_token_encryption_key.encode())
                except (ValueError, TypeError):
                    errors.append("PUSH_TOKEN_ENCRYPTION_KEY must be a valid Fernet key.")
        if errors:
            raise ValueError("Invalid production configuration: " + " ".join(errors))
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()
