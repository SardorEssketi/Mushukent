"""AZ-04 (ADR-0029): the Gmail or Workspace owner of an address may take over an unverified password
registration that never signed in and owns nothing. Anything else keeps the 409."""

from __future__ import annotations

from datetime import UTC, datetime

import pytest
from fastapi import HTTPException
from fastapi.testclient import TestClient
from sqlalchemy import select

from app.features.auth.application.schemas import CURRENT_PRIVACY_VERSION
from app.infrastructure.db.models import schema
from tests.test_auth import (  # noqa: F401 (fixtures)
    auth_runtime,
    client,
)

SQUATTER_PASSWORD = "Squatter123"


def _squat(service, email: str):
    return service.register(
        email, SQUATTER_PASSWORD, "Squatter", accept_terms=True, accept_privacy=True
    ).user


def _google(client: TestClient, token: str, *, legal: bool = True):
    body = {"id_token": token}
    if legal:
        body |= {"accept_terms": True, "accept_privacy": True}
    return client.post("/api/v1/auth/google", json=body)


@pytest.mark.parametrize(
    ("email", "token", "subject"),
    [
        ("google-user@gmail.com", "google-id-token", "google-subject"),
        ("workspace-user@workspace.example", "google-workspace-token", "workspace-google-subject"),
    ],
)
def test_the_google_owner_claims_a_squatted_unverified_account(
    client: TestClient, auth_runtime, email, token, subject  # noqa: F811
) -> None:
    _, service = auth_runtime
    squatted = _squat(service, email)
    with service.db_session_manager.session_scope() as session:
        session.add(
            schema.PasswordResetToken(
                user_id=squatted.id, token_hash="h", expires_at=datetime.now(UTC)
            )
        )

    response = _google(client, token)
    assert response.status_code == 200, response.text
    data = response.json()["data"]
    assert data["user"]["id"] == str(squatted.id)
    assert data["user"]["name"] == "Google User"
    assert client.post("/api/v1/auth/refresh", json={"refresh_token": data["refresh_token"]})

    with service.db_session_manager.session_scope() as session:
        row = session.get(schema.User, squatted.id)
        assert row.google_subject == subject
        assert row.password_hash is None
        assert row.email_verified is True
        assert row.accepted_privacy_version == CURRENT_PRIVACY_VERSION
        assert row.last_login_at is not None
        assert session.scalars(select(schema.PasswordResetToken)).all() == []
        assert len(session.scalars(select(schema.User)).all()) == 1
    with pytest.raises(HTTPException) as excinfo:
        service.authenticate_with_password(email, SQUATTER_PASSWORD)
    assert excinfo.value.detail["error"]["code"] == "INVALID_CREDENTIALS"


def test_a_claim_needs_the_legal_acceptance(client: TestClient, auth_runtime) -> None:  # noqa: F811
    _, service = auth_runtime
    squatted = _squat(service, "google-user@gmail.com")
    response = _google(client, "google-id-token", legal=False)
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "LEGAL_ACCEPTANCE_REQUIRED"
    with service.db_session_manager.session_scope() as session:
        assert session.get(schema.User, squatted.id).google_subject is None


@pytest.mark.parametrize("state", ["signed_in_before", "has_content"])
def test_a_used_unverified_account_is_not_claimed(
    client: TestClient, auth_runtime, state  # noqa: F811
) -> None:
    _, service = auth_runtime
    squatted = _squat(service, "google-user@gmail.com")
    with service.db_session_manager.session_scope() as session:
        if state == "signed_in_before":
            session.get(schema.User, squatted.id).last_login_at = datetime.now(UTC)
        else:
            session.add(schema.Feedback(user_id=squatted.id, category="bug", message="Hello there"))

    response = _google(client, "google-id-token")
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "GOOGLE_ACCOUNT_UNVERIFIED"
    with service.db_session_manager.session_scope() as session:
        row = session.get(schema.User, squatted.id)
        assert row.google_subject is None and row.password_hash is not None


def test_a_verified_password_account_still_links_as_before(
    client: TestClient, auth_runtime  # noqa: F811
) -> None:
    _, service = auth_runtime
    registered = service.register(
        "google-user@gmail.com", "Original123", "Owner", accept_terms=True, accept_privacy=True
    )
    service.verify_email(registered.dev_verification_token, "Original123")
    response = _google(client, "google-id-token")
    assert response.status_code == 200
    assert response.json()["data"]["user"]["name"] == "Owner"  # a linked account keeps its name
    with service.db_session_manager.session_scope() as session:
        assert session.get(schema.User, registered.user.id).password_hash is not None
