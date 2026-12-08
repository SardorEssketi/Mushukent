"""PRIV-01: account deletion also clears the Google link, the contact-view records in both
directions and the feedback link, and queues the PostHog person deletion, which the worker
performs with retries."""

from __future__ import annotations

import json
import threading
from datetime import UTC, datetime, timedelta

import httpx
import pytest
from fastapi.testclient import TestClient
from geoalchemy2 import WKTElement
from sqlalchemy import select

from app.core.config import Settings
from app.infrastructure.analytics_deletion import (
    MAX_ATTEMPTS,
    AnalyticsDeletionError,
    AnalyticsDeletionProcessor,
    PostHogPersonDeleter,
    build_person_deleter,
    enqueue_analytics_deletion,
)
from app.infrastructure.db.models import schema
from tests.test_users import (  # noqa: F401 (fixtures)
    _create_user_with_token,
    client,
    users_runtime,
)


def _lost_pet(session, owner_id):
    pet = schema.LostPet(
        user_id=owner_id,
        pet_name="Rex",
        owner_phone_number="+998901234567",
        owner_phone_publication_consent=True,
        last_seen_location=WKTElement("POINT(69.25 41.3)", srid=4326),
    )
    session.add(pet)
    session.flush()
    return pet


def _adoption(session, owner_id):
    post = schema.AdoptionPost(
        user_id=owner_id,
        pet_name="Murka",
        owner_phone_number="+998901234567",
        owner_phone_publication_consent=True,
    )
    session.add(post)
    session.flush()
    return post


def _reveal(session, viewer_id, kind, post, owner_id) -> None:
    session.add(
        schema.ContactReveal(
            user_id=viewer_id, post_kind=kind, post_id=post.id, owner_id=owner_id, mode="explicit"
        )
    )


def test_account_deletion_clears_google_contact_views_and_feedback_link(
    client: TestClient, users_runtime  # noqa: F811
) -> None:
    manager = users_runtime.db_session_manager
    leaving, token = _create_user_with_token(
        manager, users_runtime.token_service, email="leaving@example.com"
    )
    stays, _ = _create_user_with_token(
        manager, users_runtime.token_service, email="stays@example.com"
    )
    third, _ = _create_user_with_token(
        manager, users_runtime.token_service, email="third@example.com"
    )
    with manager.session_scope() as session:
        session.get(schema.User, leaving.id).google_subject = "google-sub-123"
        own_lost = _lost_pet(session, leaving.id)
        own_adoption = _adoption(session, leaving.id)
        other_lost = _lost_pet(session, stays.id)
        _reveal(session, leaving.id, "lost_pet", other_lost, stays.id)  # leaving viewed stays
        _reveal(session, stays.id, "lost_pet", own_lost, leaving.id)  # stays viewed leaving
        _reveal(session, stays.id, "adoption", own_adoption, leaving.id)
        _reveal(session, third.id, "lost_pet", other_lost, stays.id)  # unrelated: kept
        session.add(
            schema.Feedback(user_id=leaving.id, category="bug", message="The map is slow today")
        )

    response = client.delete("/api/v1/users/me", headers={"Authorization": f"Bearer {token}"})
    assert response.status_code == 204, response.text

    with manager.session_scope() as session:
        row = session.get(schema.User, leaving.id)
        assert row.google_subject is None
        reveals = session.execute(
            select(schema.ContactReveal.user_id, schema.ContactReveal.post_id)
        ).all()
        assert reveals == [(third.id, other_lost.id)]
        feedback = session.scalars(select(schema.Feedback)).one()
        assert feedback.user_id is None and feedback.message == "The map is slow today"
        job = session.scalars(select(schema.AnalyticsDeletionJob)).one()
        assert (job.distinct_id, job.status) == (str(leaving.id), "pending")
        # The Google account is free for a new, empty account.
        session.add(schema.User(email="new@example.com", google_subject="google-sub-123"))
        session.flush()


# --------------------------------------------------------------------------- the worker


class FakeDeleter:
    def __init__(self, errors: list[str] | None = None) -> None:
        self.errors = list(errors or [])
        self.deleted: list[str] = []

    def delete(self, distinct_id: str) -> None:
        if self.errors:
            raise AnalyticsDeletionError(self.errors.pop(0))
        self.deleted.append(distinct_id)


def _job(manager, distinct_id="acct-1") -> schema.AnalyticsDeletionJob:
    with manager.session_scope() as session:
        row = session.scalars(
            select(schema.AnalyticsDeletionJob).where(
                schema.AnalyticsDeletionJob.distinct_id == distinct_id
            )
        ).one()
        session.expunge(row)
        return row


def test_the_worker_deletes_the_person_and_a_repeat_enqueue_is_a_no_op(db_session_manager):
    with db_session_manager.session_scope() as session:
        enqueue_analytics_deletion(session, "acct-1")
        enqueue_analytics_deletion(session, "acct-1")
    deleter = FakeDeleter()
    processor = AnalyticsDeletionProcessor(db_session_manager, deleter)

    assert processor.process(datetime.now(UTC)) == 1
    assert deleter.deleted == ["acct-1"]
    job = _job(db_session_manager)
    assert (job.status, job.attempts, job.completed_at is not None) == ("done", 1, True)
    assert processor.process(datetime.now(UTC) + timedelta(days=1)) == 0


def test_failures_are_retried_with_backoff_then_given_up_with_an_alert(db_session_manager):
    with db_session_manager.session_scope() as session:
        enqueue_analytics_deletion(session, "acct-1")
    alerts: list[str] = []
    deleter = FakeDeleter(errors=["HTTP_503"] * MAX_ATTEMPTS)
    processor = AnalyticsDeletionProcessor(db_session_manager, deleter, alert=alerts.append)

    processor.process(datetime.now(UTC))
    job = _job(db_session_manager)
    assert (job.status, job.last_error_code, job.attempts) == ("pending", "HTTP_503", 1)
    assert job.next_attempt_at > datetime.now(UTC) + timedelta(minutes=4)
    assert processor.process(datetime.now(UTC) + timedelta(minutes=1)) == 0  # not due yet

    later = datetime.now(UTC)
    for _ in range(MAX_ATTEMPTS - 1):
        later += timedelta(days=2)
        processor.process(later)
    job = _job(db_session_manager)
    assert (job.status, job.attempts) == ("failed", MAX_ATTEMPTS)
    assert len(alerts) == 1 and "acct-1" not in alerts[0]  # no account id in the alert
    assert deleter.deleted == []


def test_a_stopping_worker_puts_the_job_back_without_spending_an_attempt(db_session_manager):
    with db_session_manager.session_scope() as session:
        enqueue_analytics_deletion(session, "acct-1")
    stop = threading.Event()
    stop.set()
    deleter = FakeDeleter()
    AnalyticsDeletionProcessor(db_session_manager, deleter).process(datetime.now(UTC), stop)
    job = _job(db_session_manager)
    assert (job.status, job.attempts, deleter.deleted) == ("pending", 0, [])


# --------------------------------------------------------------------------- the PostHog call


def _deleter(handler) -> PostHogPersonDeleter:
    return PostHogPersonDeleter(
        api_host="https://eu.posthog.com/",
        project_id="12345",
        api_key="phx_personal",
        client=httpx.Client(transport=httpx.MockTransport(handler)),
    )


def test_the_request_deletes_the_person_and_events_by_distinct_id() -> None:
    seen: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        seen.append(request)
        return httpx.Response(202, json={"persons_found": 1, "persons_queued_for_deletion": 1})

    _deleter(handler).delete("acct-1")
    request = seen[0]
    assert request.method == "POST"
    assert str(request.url) == "https://eu.posthog.com/api/projects/12345/persons/bulk_delete/"
    assert request.headers["Authorization"] == "Bearer phx_personal"
    assert json.loads(request.read()) == {"distinct_ids": ["acct-1"], "delete_events": True}


def test_an_unknown_person_counts_as_deleted() -> None:
    _deleter(lambda _: httpx.Response(202, json={"persons_found": 0})).delete("acct-1")


@pytest.mark.parametrize(
    ("response", "code"),
    [
        (httpx.Response(401, json={"detail": "bad key"}), "HTTP_401"),
        (httpx.Response(429, json={}), "HTTP_429"),
        (
            httpx.Response(202, json={"deletion_errors": [{"person_uuid": "x", "step": "e"}]}),
            "DELETION_ERRORS",
        ),
    ],
)
def test_errors_are_reported_as_codes(response, code) -> None:
    with pytest.raises(AnalyticsDeletionError) as error:
        _deleter(lambda _: response).delete("acct-1")
    assert error.value.code == code


def test_the_deleter_needs_all_three_settings() -> None:
    assert build_person_deleter(Settings(POSTHOG_API_HOST="https://eu.posthog.com")) is None
    assert (
        build_person_deleter(
            Settings(
                POSTHOG_API_HOST="https://eu.posthog.com",
                POSTHOG_PROJECT_ID="1",
                POSTHOG_PERSONAL_API_KEY="k",
            )
        )
        is not None
    )


def test_account_deletion_removes_password_reset_records(
    client: TestClient, users_runtime  # noqa: F811
) -> None:
    manager = users_runtime.db_session_manager
    leaving, token = _create_user_with_token(
        manager, users_runtime.token_service, email="reset-leaving@example.com"
    )
    with manager.session_scope() as session:
        session.add(
            schema.PasswordResetToken(
                user_id=leaving.id,
                token_hash="reset-hash",
                expires_at=datetime.now(UTC) + timedelta(hours=1),
            )
        )
    response = client.delete("/api/v1/users/me", headers={"Authorization": f"Bearer {token}"})
    assert response.status_code == 204, response.text
    with manager.session_scope() as session:
        assert session.scalars(select(schema.PasswordResetToken)).all() == []
