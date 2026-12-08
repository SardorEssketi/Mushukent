"""Password reset by emailed single-use link (RET-03, ADR-0029), password changes signing out the
other devices (AZ-06) and verification that needs the password (AZ-04, owner decision Q8)."""

from __future__ import annotations

import asyncio
from concurrent.futures import ThreadPoolExecutor
from contextlib import contextmanager
from datetime import UTC, datetime, timedelta

import pytest
import structlog
from fastapi import BackgroundTasks, HTTPException
from fastapi.testclient import TestClient
from sqlalchemy import select, update
from structlog.testing import capture_logs

from app.api.v1.routes import auth as auth_routes
from app.features.auth.application import service as service_module
from app.features.auth.application.schemas import PasswordResetRequest
from app.features.auth.application.service import AuthService
from app.features.notifications.application.worker import NotificationWorker
from app.infrastructure.db.models import schema
from tests.test_auth import (  # noqa: F401 (fixtures)
    auth_runtime,
    client,
)

API = "/api/v1/auth"
PASSWORD = "Original123"


class FakeResetSender:
    def __init__(self) -> None:
        self.calls: list[tuple[str, str | None, str | None]] = []

    def send_reset_email(self, *, email: str, token: str, language: str | None = None) -> None:
        self.calls.append(("reset", email, token))

    def send_google_only_email(self, *, email: str, language: str | None = None) -> None:
        self.calls.append(("google_only", email, None))


@pytest.fixture()
def sender(auth_runtime) -> FakeResetSender:  # noqa: F811
    _, service = auth_runtime
    fake = FakeResetSender()
    service.password_reset_sender = fake
    return fake


@pytest.fixture(autouse=True)
def _reset_cap_log_state(monkeypatch):
    monkeypatch.setattr(service_module, "_reset_cap_logged_on", None)


@contextmanager
def _captured_logs(monkeypatch):
    """``capture_logs`` that also sees the auth service's logger. Once an earlier test has run
    ``configure_logging`` (``cache_logger_on_first_use``), the module logger stays bound to the
    real processors; a fresh logger created inside the capture uses the capturing ones."""
    with capture_logs() as logs:
        monkeypatch.setattr(service_module, "logger", structlog.get_logger(service_module.__name__))
        yield logs


def _registered(service: AuthService, email: str, *, verified: bool = True):
    registered = service.register(email, PASSWORD, "User", accept_terms=True, accept_privacy=True)
    if verified:
        service.verify_email(registered.dev_verification_token, PASSWORD)
    return registered.user


def _request(client: TestClient, email: str):
    return client.post(f"{API}/password-reset-requests", json={"email": email})


def _token_rows(service: AuthService) -> list[schema.PasswordResetToken]:
    with service.db_session_manager.session_scope() as session:
        rows = session.scalars(select(schema.PasswordResetToken)).all()
        session.expunge_all()
        return list(rows)


def _no_interval(settings) -> None:
    settings.password_reset_min_interval_seconds = 0


# --- request -----------------------------------------------------------------------------------


def test_every_ineligible_address_gets_the_same_answer_and_no_email(
    client: TestClient, auth_runtime, sender  # noqa: F811
) -> None:
    _, service = auth_runtime
    inactive = _registered(service, "inactive@example.com")
    suspended = _registered(service, "suspended@example.com")
    with service.db_session_manager.session_scope() as session:
        session.get(schema.User, inactive.id).is_active = False
        row = session.get(schema.User, suspended.id)
        row.is_active = False
        row.suspended_at = datetime.now(UTC)
        session.add(
            schema.User(email=f"deleted+{inactive.id}@mushukistan.invalid", is_active=False)
        )

    bodies = []
    for email in (
        "nobody@example.com",
        "inactive@example.com",
        "SUSPENDED@example.com",
    ):
        response = _request(client, email)
        assert response.status_code == 200, response.text
        bodies.append(response.json())
    assert all(body == {"success": True, "data": {"accepted": True}} for body in bodies)
    # A deletion tombstone's address is refused by request validation (reserved domain); the
    # service itself never creates a link for it either.
    tombstone = service.request_password_reset(f"deleted+{inactive.id}@mushukistan.invalid")
    assert tombstone.email is None and tombstone.token is None
    assert sender.calls == []
    assert _token_rows(service) == []


def test_a_password_account_gets_a_link_and_a_google_only_account_a_note(
    client: TestClient, auth_runtime, sender  # noqa: F811
) -> None:
    _, service = auth_runtime
    user = _registered(service, "owner@example.com")
    google = service.authenticate_with_google_id_token(
        "google-id-token", accept_terms=True, accept_privacy=True
    ).user

    response = _request(client, " Owner@Example.com ")
    assert response.status_code == 200
    dev_token = response.json()["data"]["dev_reset_token"]
    assert dev_token
    google_response = _request(client, google.email)
    assert google_response.json() == {"success": True, "data": {"accepted": True}}

    assert sender.calls == [
        ("reset", user.email, dev_token),
        ("google_only", google.email, None),
    ]
    rows = {row.user_id: row for row in _token_rows(service)}
    assert rows[user.id].used_at is None
    assert rows[user.id].token_hash != dev_token  # only the hash is stored
    assert rows[google.id].used_at is not None  # never usable


def test_the_dev_token_is_only_returned_in_development(
    client: TestClient, auth_runtime, sender, monkeypatch  # noqa: F811
) -> None:
    _, service = auth_runtime
    _registered(service, "prod@example.com")
    monkeypatch.setattr(AuthService, "_is_dev_verification_flow", property(lambda self: False))
    response = _request(client, "prod@example.com")
    assert response.json() == {"success": True, "data": {"accepted": True}}
    assert len(sender.calls) == 1


def test_per_account_limits_send_nothing_more_and_answer_the_same(
    client: TestClient, auth_runtime, sender  # noqa: F811
) -> None:
    settings, service = auth_runtime
    _registered(service, "limits@example.com")
    assert _request(client, "limits@example.com").json()["data"]["dev_reset_token"]
    second = _request(client, "limits@example.com")  # within the minute
    assert second.json() == {"success": True, "data": {"accepted": True}}
    assert len(_token_rows(service)) == 1

    _no_interval(settings)
    for _ in range(3):
        _request(client, "limits@example.com")
    assert len(_token_rows(service)) == 3  # 3 per hour
    assert len(sender.calls) == 3


def test_the_daily_cap_stops_reset_emails_and_logs_once(
    client: TestClient, auth_runtime, sender, monkeypatch  # noqa: F811
) -> None:
    settings, service = auth_runtime
    settings.password_reset_daily_email_cap = 2
    for name in ("a", "b", "c", "d"):
        _registered(service, f"{name}@example.com")
    with _captured_logs(monkeypatch) as logs:
        for name in ("a", "b", "c", "d"):
            assert _request(client, f"{name}@example.com").status_code == 200
    assert len(_token_rows(service)) == 2
    assert [entry["event"] for entry in logs].count("password_reset_daily_cap_reached") == 1
    # Email logs name the domain only, never the address.
    assert all("@example.com" not in repr(entry) for entry in logs)


def test_concurrent_requests_for_one_account_record_one_reset(auth_runtime) -> None:  # noqa: F811
    _, service = auth_runtime
    _registered(service, "race@example.com")
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda _: service.request_password_reset("race@example.com"), range(4)))
    assert len(_token_rows(service)) == 1


def test_the_email_is_sent_after_the_response(auth_runtime, sender) -> None:  # noqa: F811
    _, service = auth_runtime
    _registered(service, "later@example.com")
    tasks = BackgroundTasks()
    response = auth_routes.request_password_reset(
        PasswordResetRequest(email="later@example.com"), tasks, service
    )
    assert response.data.accepted is True
    assert sender.calls == []
    asyncio.run(tasks())
    assert [call[0] for call in sender.calls] == ["reset"]


def test_a_failed_delivery_is_logged_without_the_address(
    auth_runtime, monkeypatch  # noqa: F811
) -> None:
    _, service = auth_runtime

    class Broken:
        def send_reset_email(self, **_):
            raise HTTPException(status_code=502)

    service.password_reset_sender = Broken()
    _registered(service, "broken@example.com")
    result = service.request_password_reset("broken@example.com")
    with _captured_logs(monkeypatch) as logs:
        service.deliver_password_reset(result)
    assert logs[-1]["event"] == "password_reset_email_failed"
    assert logs[-1]["email_domain"] == "example.com"
    assert "broken@" not in repr(logs) and result.token not in repr(logs)


# --- confirm -----------------------------------------------------------------------------------


def _confirm(client: TestClient, token: str, password: str = "Changed123", confirm=None):
    return client.post(
        f"{API}/password-reset-confirmations",
        json={
            "token": token,
            "new_password": password,
            "confirm_password": confirm if confirm is not None else password,
        },
    )


def test_a_reset_replaces_the_password_and_signs_out_every_device(
    client: TestClient, auth_runtime, sender, monkeypatch  # noqa: F811
) -> None:
    settings, service = auth_runtime
    _registered(service, "reset@example.com")
    old_session = service.authenticate_with_password("reset@example.com", PASSWORD)
    _no_interval(settings)
    first = service.request_password_reset("reset@example.com").token
    second = service.request_password_reset("reset@example.com").token

    with _captured_logs(monkeypatch) as logs:
        response = _confirm(client, second)
    assert response.status_code == 200, response.text
    assert response.json()["data"] == {"email": "reset@example.com"}
    assert "reset@example.com" not in repr(logs) and second not in repr(logs)

    refresh = client.post(f"{API}/refresh", json={"refresh_token": old_session.refresh_token})
    assert refresh.status_code == 401
    with pytest.raises(HTTPException):
        service.authenticate_with_password("reset@example.com", PASSWORD)
    assert service.authenticate_with_password("reset@example.com", "Changed123")
    for used in (second, first):  # the used link and every other outstanding one
        again = _confirm(client, used, "Another123")
        assert again.status_code == 401
        assert again.json()["error"]["code"] == "INVALID_RESET_TOKEN"


def test_expired_unknown_and_inactive_links_are_refused(
    client: TestClient, auth_runtime, sender  # noqa: F811
) -> None:
    settings, service = auth_runtime
    user = _registered(service, "expired@example.com")
    _no_interval(settings)
    expired = service.request_password_reset("expired@example.com").token
    with service.db_session_manager.session_scope() as session:
        session.execute(
            update(schema.PasswordResetToken).values(
                expires_at=datetime.now(UTC) - timedelta(seconds=1)
            )
        )
    assert _confirm(client, expired).json()["error"]["code"] == "INVALID_RESET_TOKEN"
    assert _confirm(client, "not-a-token").status_code == 401

    fresh = service.request_password_reset("expired@example.com").token
    with service.db_session_manager.session_scope() as session:
        session.get(schema.User, user.id).is_active = False
    assert _confirm(client, fresh).status_code == 401


def test_new_password_validation(client: TestClient, auth_runtime, sender) -> None:  # noqa: F811
    _, service = auth_runtime
    _registered(service, "valid@example.com")
    token = service.request_password_reset("valid@example.com").token
    assert _confirm(client, token, "short").status_code == 422
    mismatch = _confirm(client, token, "Changed123", "Changed124")
    assert mismatch.status_code == 422
    assert mismatch.json()["error"]["details"] == {"confirm_password": ["does_not_match"]}
    assert _confirm(client, token).status_code == 200  # the link survived the refusals


def test_two_concurrent_confirmations_of_one_link_succeed_once(
    auth_runtime, sender  # noqa: F811
) -> None:
    _, service = auth_runtime
    _registered(service, "twice@example.com")
    token = service.request_password_reset("twice@example.com").token

    def confirm(password: str) -> str:
        try:
            service.confirm_password_reset(token, password, password)
            return "ok"
        except HTTPException as exc:
            return exc.detail["error"]["code"]

    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes = sorted(pool.map(confirm, ["FirstNew123", "SecondNew123"]))
    assert outcomes == ["INVALID_RESET_TOKEN", "ok"]


def test_a_reset_recovers_a_squatted_unverified_account(
    client: TestClient, auth_runtime, sender  # noqa: F811
) -> None:
    _, service = auth_runtime
    _registered(service, "victim@example.com", verified=False)  # registered by someone else
    token = service.request_password_reset("victim@example.com").token
    assert _confirm(client, token, "MyOwnPass123").status_code == 200
    login = service.authenticate_with_password("victim@example.com", "MyOwnPass123")
    assert login.user.email_verified is True


def test_a_google_only_account_cannot_set_a_password_by_reset(
    client: TestClient, auth_runtime, sender  # noqa: F811
) -> None:
    _, service = auth_runtime
    google = service.authenticate_with_google_id_token(
        "google-id-token", accept_terms=True, accept_privacy=True
    ).user
    service.request_password_reset(google.email)
    with service.db_session_manager.session_scope() as session:
        # Even a usable-looking row is refused for an account without a password.
        session.execute(update(schema.PasswordResetToken).values(used_at=None))
        session.add(
            schema.PasswordResetToken(
                user_id=google.id,
                token_hash=AuthService._hash_refresh_token("guessed"),
                expires_at=datetime.now(UTC) + timedelta(hours=1),
            )
        )
    assert _confirm(client, "guessed").json()["error"]["code"] == "INVALID_RESET_TOKEN"


def test_the_worker_deletes_records_older_than_a_day(auth_runtime, sender) -> None:  # noqa: F811
    settings, service = auth_runtime
    _registered(service, "old@example.com")
    service.request_password_reset("old@example.com")
    with service.db_session_manager.session_scope() as session:
        session.execute(
            update(schema.PasswordResetToken).values(
                created_at=datetime.now(UTC) - timedelta(hours=25)
            )
        )
    worker = NotificationWorker.__new__(NotificationWorker)
    worker.manager = service.db_session_manager
    assert worker.delete_stale_password_resets(datetime.now(UTC)) == 1
    assert _token_rows(service) == []


# --- AZ-06: changing the password signs out the other devices -----------------------------------


def _change(client, session, refresh_token=None):
    body = {
        "current_password": PASSWORD,
        "new_password": "Changed123",
        "confirm_password": "Changed123",
    }
    if refresh_token is not None:
        body["refresh_token"] = refresh_token
    return client.post(
        f"{API}/change-password",
        json=body,
        headers={"Authorization": f"Bearer {session.access_token}"},
    )


def _refresh_status(client, session) -> int:
    return client.post(f"{API}/refresh", json={"refresh_token": session.refresh_token}).status_code


def test_change_password_keeps_the_current_device_and_signs_out_the_others(
    client: TestClient, auth_runtime  # noqa: F811
) -> None:
    _, service = auth_runtime
    _registered(service, "devices@example.com")
    here = service.authenticate_with_password("devices@example.com", PASSWORD)
    other = service.authenticate_with_password("devices@example.com", PASSWORD)
    assert _change(client, here, here.refresh_token).status_code == 204
    assert _refresh_status(client, other) == 401
    assert _refresh_status(client, here) == 200


def test_change_password_without_a_token_signs_out_everywhere(
    client: TestClient, auth_runtime  # noqa: F811
) -> None:
    _, service = auth_runtime
    _registered(service, "old-app@example.com")
    here = service.authenticate_with_password("old-app@example.com", PASSWORD)
    assert _change(client, here).status_code == 204
    assert _refresh_status(client, here) == 401


def test_another_users_token_does_not_keep_any_session(
    client: TestClient, auth_runtime  # noqa: F811
) -> None:
    _, service = auth_runtime
    _registered(service, "caller@example.com")
    _registered(service, "stranger@example.com")
    here = service.authenticate_with_password("caller@example.com", PASSWORD)
    stranger = service.authenticate_with_password("stranger@example.com", PASSWORD)
    assert _change(client, here, stranger.refresh_token).status_code == 204
    assert _refresh_status(client, here) == 401
    assert _refresh_status(client, stranger) == 200


# --- verification needs the password (AZ-04, Q8) -----------------------------------------------


def test_verification_with_a_wrong_password_leaves_the_account_unverified(
    client: TestClient, auth_runtime  # noqa: F811
) -> None:
    _, service = auth_runtime
    registered = service.register(
        "clicker@example.com", PASSWORD, "User", accept_terms=True, accept_privacy=True
    )
    token = registered.dev_verification_token
    wrong = client.post(f"{API}/verify-email", json={"token": token, "password": "Wrong1234"})
    assert wrong.status_code == 401
    assert wrong.json()["error"]["code"] == "INVALID_CREDENTIALS"
    with service.db_session_manager.session_scope() as session:
        assert session.get(schema.User, registered.user.id).email_verified is False

    right = client.post(f"{API}/verify-email", json={"token": token, "password": PASSWORD})
    data = right.json()["data"]
    assert data["verified"] is True and data["user"]["id"] == str(registered.user.id)
    assert client.post(f"{API}/refresh", json={"refresh_token": data["refresh_token"]}).is_success


def test_a_google_created_account_verifies_with_the_token_alone_and_gets_no_session(
    client: TestClient, auth_runtime  # noqa: F811
) -> None:
    _, service = auth_runtime
    google = service.authenticate_with_google_id_token(
        "google-external-token", accept_terms=True, accept_privacy=True
    ).user
    assert google.email_verified is False  # not a Gmail or Workspace address
    token = service.resend_verification(google.email)
    response = client.post(f"{API}/verify-email", json={"token": token})
    assert response.status_code == 200
    assert response.json()["data"] == {"verified": True, "email": google.email}
