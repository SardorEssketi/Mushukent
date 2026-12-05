"""Activation-funnel analytics: registration, platform, activity and client events.

Privacy rules for every event here: docs/SECURITY.md ("Analytics").
"""

from __future__ import annotations

from uuid import uuid4

import posthog
import pytest
from fastapi.testclient import TestClient

from app.core.analytics import SafeAnalyticsClient
from app.core.client_platform import client_app_version, client_platform
from app.core.dependencies import (
    get_auth_service,
    get_current_active_user,
    get_notification_service,
)
from app.features.auth.application.service import AuthSessionResult, RegistrationResult
from app.features.auth.domain.models import AuthUser
from app.main import create_app


class RecordingClient:
    """Stands in for the PostHog client and records every call with its keyword arguments."""

    def __init__(self) -> None:
        self.calls: list[tuple[str, tuple, dict]] = []

    def __getattr__(self, name: str):
        def record(*args, **kwargs):
            self.calls.append((name, args, kwargs))

        return record

    def events(self) -> list[str]:
        return [call[1][0] for call in self.calls if call[0] == "capture"]

    def captured(self, event: str) -> list[dict]:
        return [
            call[2].get("properties") or {}
            for call in self.calls
            if call[0] == "capture" and call[1][0] == event
        ]


def _user(language: str = "uz") -> AuthUser:
    return AuthUser(
        id=uuid4(),
        email="person@example.com",
        password_hash=None,
        name="Person",
        preferred_language=language,
        email_verified=True,
    )


class FakeAuthService:
    def __init__(self, user: AuthUser, *, created: bool) -> None:
        self.user = user
        self.created = created

    def authenticate_with_google_id_token(self, *args, **kwargs) -> AuthSessionResult:
        return AuthSessionResult(
            user=self.user, access_token="a", refresh_token="r", created=self.created
        )

    def register(self, **kwargs) -> RegistrationResult:
        return RegistrationResult(user=self.user, email=self.user.email, verification_required=True)


@pytest.fixture()
def run_with(monkeypatch: pytest.MonkeyPatch):
    """Build the app with a fake auth service and a recording analytics client."""

    def build(service: FakeAuthService):
        recorder = RecordingClient()
        application = create_app()
        application.dependency_overrides[get_auth_service] = lambda: service
        client = TestClient(application)
        client.__enter__()
        application.state.posthog_client = recorder
        return client, recorder

    clients: list[TestClient] = []

    def tracked(service: FakeAuthService):
        client, recorder = build(service)
        clients.append(client)
        return client, recorder

    yield tracked
    for client in clients:
        client.__exit__(None, None, None)


# ---------------------------------------------------------------------------- registration


def test_new_google_account_sends_exactly_one_registration(run_with) -> None:
    user = _user("uz")
    client, recorder = run_with(FakeAuthService(user, created=True))

    response = client.post("/api/v1/auth/google", json={"id_token": "t"})

    assert response.status_code == 200
    assert recorder.events() == ["user_registered", "user_logged_in"]
    (registered,) = recorder.captured("user_registered")
    assert registered["method"] == "google"
    assert registered["language"] == "uz"
    (set_once,) = [call for call in recorder.calls if call[0] == "set_once"]
    assert set_once[2] == {"distinct_id": str(user.id), "properties": {"signup_method": "google"}}


def test_existing_google_account_is_a_login_not_a_registration(run_with) -> None:
    client, recorder = run_with(FakeAuthService(_user(), created=False))

    assert client.post("/api/v1/auth/google", json={"id_token": "t"}).status_code == 200

    assert recorder.events() == ["user_logged_in"]
    assert not [call for call in recorder.calls if call[0] == "set_once"]


def test_password_registration_carries_the_method(run_with) -> None:
    user = _user("ru")
    client, recorder = run_with(FakeAuthService(user, created=False))

    response = client.post(
        "/api/v1/auth/register",
        json={
            "email": "person@example.com",
            "password": "Password123",
            "name": "Person",
            "accept_terms": True,
            "accept_privacy": True,
        },
    )

    assert response.status_code == 201, response.text
    assert recorder.events() == ["user_registered"]
    (registered,) = recorder.captured("user_registered")
    assert registered["method"] == "password"
    assert registered["language"] == "ru"


def test_registration_without_analytics_still_succeeds(monkeypatch) -> None:
    application = create_app()
    application.dependency_overrides[get_auth_service] = lambda: FakeAuthService(
        _user(), created=True
    )
    with TestClient(application) as client:
        application.state.posthog_client = None
        assert client.post("/api/v1/auth/google", json={"id_token": "t"}).status_code == 200


# ------------------------------------------------------------------ platform / environment


@pytest.mark.parametrize(
    ("headers", "expected"),
    [
        ({"x-client-platform": "android", "user-agent": "Mozilla/5.0"}, "android"),
        ({"x-client-platform": "WEB"}, "web"),
        ({"x-client-platform": "ios", "user-agent": "Dart/3.9 (dart:io)"}, "android"),
        ({"user-agent": "Dart/3.9 (dart:io)"}, "android"),
        ({"user-agent": "Mozilla/5.0 (Linux; Android 14) Chrome/130"}, "web"),
        ({"user-agent": "curl/8.0"}, "unknown"),
        ({}, "unknown"),
    ],
)
def test_client_platform_prefers_the_header_then_the_user_agent(headers, expected) -> None:
    assert client_platform(headers) == expected


@pytest.mark.parametrize(
    ("value", "expected"),
    [("0.2.3+18", "0.2.3+18"), ("1.0.0", "1.0.0"), ("0.2.3+18; drop", None), ("", None)],
)
def test_app_version_is_accepted_only_in_the_release_format(value, expected) -> None:
    assert client_app_version({"x-app-version": value}) == expected


def _tags_app():
    application = create_app()

    @application.get("/tags-probe")
    def probe():
        return posthog.get_tags()

    return application


def test_every_request_is_tagged_with_platform_and_app_version() -> None:
    application = _tags_app()
    with TestClient(application) as client:
        application.state.posthog_client = RecordingClient()
        android = client.get(
            "/tags-probe",
            headers={"User-Agent": "Dart/3.9 (dart:io)", "X-App-Version": "0.2.3+18"},
        ).json()
        browser = client.get("/tags-probe", headers={"User-Agent": "Mozilla/5.0"}).json()

    assert android == {"platform": "android", "app_version": "0.2.3+18"}
    assert browser == {"platform": "web"}


def test_environment_is_added_to_every_captured_event() -> None:
    recorder = RecordingClient()
    client = SafeAnalyticsClient(recorder, base_properties={"environment": "production"})

    client.capture("post_created", properties={"photo_count": 2})
    client.capture("api_started")
    client.set(distinct_id="u", properties={"preferred_language": "ru"})

    assert recorder.captured("post_created") == [{"environment": "production", "photo_count": 2}]
    assert recorder.captured("api_started") == [{"environment": "production"}]
    (set_call,) = [call for call in recorder.calls if call[0] == "set"]
    assert set_call[2]["properties"] == {"preferred_language": "ru"}


# ------------------------------------------------------------------------------ app_active


class FakeNotificationService:
    def __init__(self, written: bool) -> None:
        self.written = written

    def record_activity(self, user_id) -> bool:
        return self.written


@pytest.mark.parametrize(("written", "expected"), [(True, ["app_active"]), (False, [])])
def test_app_active_follows_the_throttled_activity_write(written, expected) -> None:
    application = create_app()
    user = _user()
    application.dependency_overrides[get_current_active_user] = lambda: user
    application.dependency_overrides[get_notification_service] = lambda: FakeNotificationService(
        written
    )
    recorder = RecordingClient()
    with TestClient(application) as client:
        application.state.posthog_client = recorder
        response = client.post("/api/v1/notifications/activity")

    assert response.status_code == 204
    assert recorder.events() == expected


def test_activity_without_analytics_still_returns_204() -> None:
    application = create_app()
    application.dependency_overrides[get_current_active_user] = lambda: _user()
    application.dependency_overrides[get_notification_service] = lambda: FakeNotificationService(
        True
    )
    with TestClient(application) as client:
        application.state.posthog_client = None
        assert client.post("/api/v1/notifications/activity").status_code == 204


# ------------------------------------------------------------------------- client events

INSTALL_ID = "3f1c2b8e-9d4a-4c1e-8b7a-2e5f6a7b8c9d"


def _events_client(recorder):
    application = create_app()
    client = TestClient(application)
    client.__enter__()
    application.state.posthog_client = recorder
    return client


@pytest.fixture()
def events_client():
    recorder = RecordingClient()
    client = _events_client(recorder)
    yield client, recorder
    client.__exit__(None, None, None)


def _batch(*events, install_id=INSTALL_ID):
    return {"install_id": install_id, "events": list(events)}


def test_anonymous_events_use_the_install_id(events_client) -> None:
    client, recorder = events_client
    response = client.post(
        "/api/v1/analytics/events",
        json=_batch(
            {"name": "app_opened", "properties": {"first_open": True, "src": "expo"}},
            {"name": "map_opened"},
        ),
    )
    assert response.status_code == 204
    assert recorder.events() == ["app_opened", "map_opened"]
    for call in [c for c in recorder.calls if c[0] == "capture"]:
        assert call[2]["distinct_id"] == f"install:{INSTALL_ID}"
    assert recorder.captured("app_opened") == [{"first_open": True, "src": "expo"}]


def test_unknown_events_and_properties_are_dropped(events_client) -> None:
    client, recorder = events_client
    response = client.post(
        "/api/v1/analytics/events",
        json=_batch(
            {"name": "$identify", "properties": {"$anon_distinct_id": "x"}},
            {"name": "screen_viewed"},
            {"name": "post_create_abandoned", "properties": {"post_type": "lost", "step": "x"}},
        ),
    )
    assert response.status_code == 204
    assert recorder.events() == ["post_create_abandoned"]
    assert recorder.captured("post_create_abandoned") == [{"post_type": "lost"}]


@pytest.mark.parametrize(
    "body",
    [
        {"install_id": "not-a-uuid", "events": [{"name": "map_opened"}]},
        {"install_id": INSTALL_ID, "events": []},
        {"install_id": INSTALL_ID, "events": [{"name": "map_opened"}] * 21},
        {"install_id": INSTALL_ID, "events": [{"name": "x" * 65}]},
        {"install_id": INSTALL_ID, "events": [{"name": "app_opened", "properties": {"src": 1}}]},
    ],
)
def test_malformed_batches_are_rejected(events_client, body) -> None:
    client, recorder = events_client
    assert client.post("/api/v1/analytics/events", json=body).status_code == 422
    assert recorder.events() == []


def test_implausible_client_times_fall_back_to_server_time() -> None:
    from datetime import UTC, datetime, timedelta

    from app.api.v1.routes.analytics import event_time

    now = datetime(2026, 11, 28, 12, tzinfo=UTC)
    recent = now - timedelta(minutes=30)
    assert event_time(recent, now) == recent
    assert event_time(now - timedelta(days=3), now) == now
    assert event_time(now + timedelta(hours=1), now) == now
    assert event_time(None, now) == now


def test_events_without_analytics_still_return_204() -> None:
    client = _events_client(None)
    try:
        response = client.post("/api/v1/analytics/events", json=_batch({"name": "feed_opened"}))
        assert response.status_code == 204
    finally:
        client.__exit__(None, None, None)


def test_an_invalid_token_only_makes_the_batch_anonymous(events_client) -> None:
    client, recorder = events_client
    response = client.post(
        "/api/v1/analytics/events",
        json=_batch({"name": "feed_opened"}),
        headers={"Authorization": "Bearer expired-or-garbage"},
    )
    assert response.status_code == 204
    (call,) = [c for c in recorder.calls if c[0] == "capture"]
    assert call[2]["distinct_id"] == f"install:{INSTALL_ID}"


def test_an_anonymous_caller_cannot_act_as_an_account(events_client) -> None:
    """REV-02: account ids are public; an install id equal to one stays a separate identity."""
    client, recorder = events_client
    account_id = str(_user().id)
    response = client.post(
        "/api/v1/analytics/events",
        json=_batch({"name": "map_opened"}, install_id=account_id),
    )
    assert response.status_code == 204
    distinct_ids = {c[2]["distinct_id"] for c in recorder.calls if c[0] == "capture"}
    assert distinct_ids == {f"install:{account_id}"}


def test_login_links_the_install_id_to_the_account(run_with) -> None:
    user = _user()
    client, recorder = run_with(FakeAuthService(user, created=False))

    client.post("/api/v1/auth/google", json={"id_token": "t"}, headers={"X-Install-Id": INSTALL_ID})

    assert recorder.events() == ["$identify", "user_logged_in"]
    (identify,) = recorder.captured("$identify")
    assert identify == {"$anon_distinct_id": f"install:{INSTALL_ID}"}


def test_a_malformed_install_id_is_ignored_at_login(run_with) -> None:
    client, recorder = run_with(FakeAuthService(_user(), created=False))
    client.post("/api/v1/auth/google", json={"id_token": "t"}, headers={"X-Install-Id": "abc"})
    assert recorder.events() == ["user_logged_in"]


# ------------------------------------------------------------------------ internal accounts


@pytest.fixture()
def internal_ids(monkeypatch: pytest.MonkeyPatch):
    from app.core.config import get_settings

    def apply(value: str) -> None:
        monkeypatch.setenv("ANALYTICS_INTERNAL_USER_IDS", value)
        get_settings.cache_clear()

    yield apply
    get_settings.cache_clear()


def _person_properties(recorder: RecordingClient) -> dict:
    (set_call,) = [call for call in recorder.calls if call[0] == "set"]
    return set_call[2]["properties"]


def test_allowlisted_accounts_are_marked_internal(run_with, internal_ids) -> None:
    user = _user()
    internal_ids(f" not-a-uuid , {str(user.id).upper()} ")
    client, recorder = run_with(FakeAuthService(user, created=False))
    client.post("/api/v1/auth/google", json={"id_token": "t"})
    assert _person_properties(recorder)["$internal_or_test_user"] is True


def test_moderators_are_marked_internal(run_with, internal_ids) -> None:
    internal_ids("")
    user = _user()
    user.is_moderator = True
    client, recorder = run_with(FakeAuthService(user, created=False))
    client.post("/api/v1/auth/google", json={"id_token": "t"})
    assert _person_properties(recorder)["$internal_or_test_user"] is True


def test_other_accounts_are_explicitly_not_internal(run_with, internal_ids) -> None:
    internal_ids(str(uuid4()))
    client, recorder = run_with(FakeAuthService(_user(), created=False))
    client.post("/api/v1/auth/google", json={"id_token": "t"})
    assert _person_properties(recorder)["$internal_or_test_user"] is False
