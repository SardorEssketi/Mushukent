"""Activation-funnel analytics: registration, platform, activity and client events.

Privacy rules for every event here: docs/SECURITY.md ("Analytics").
"""

from __future__ import annotations

from uuid import uuid4

import pytest
from fastapi.testclient import TestClient

from app.core.dependencies import get_auth_service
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
