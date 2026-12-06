"""Delete a deleted account's PostHog person and events (PRIV-01).

Account deletion writes an ``analytics_deletion_jobs`` row in its own transaction
(``enqueue_analytics_deletion``) and never waits for PostHog. The notification worker runs
``AnalyticsDeletionProcessor.process`` on every pass: it calls PostHog's bulk person delete with
``delete_events`` for the account id (sign-in merges the install id into that person, so events
sent before sign-in go too) and retries failures with backoff. PostHog removes the person at once
and deletes events later on its own schedule. A person PostHog does not know counts as done.

The personal API key needs only the person write scope. Until POSTHOG_API_HOST,
POSTHOG_PROJECT_ID and POSTHOG_PERSONAL_API_KEY are all set, jobs wait and nothing is logged per
job. Logs carry the job id and an error code, never the account id.
"""

from __future__ import annotations

import threading
from collections.abc import Callable
from datetime import UTC, datetime, timedelta
from uuid import UUID

import httpx
from sqlalchemy import and_, or_, select
from sqlalchemy.dialects.postgresql import insert
from structlog import get_logger

from app.core.config import Settings
from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager

logger = get_logger(__name__)

MAX_ATTEMPTS = 8
# Delay before attempts 2..8: 5 min, 30 min, 2 h, 6 h, 12 h, 24 h, 24 h (about 3 days in total).
RETRY_DELAYS = (300, 1800, 7200, 21600, 43200, 86400, 86400)
LEASE_TIME = timedelta(minutes=5)
MAX_JOBS_PER_PASS = 20
REQUEST_TIMEOUT = httpx.Timeout(10.0, connect=3.0)


class AnalyticsDeletionError(RuntimeError):
    def __init__(self, code: str) -> None:
        super().__init__(code)
        self.code = code


def enqueue_analytics_deletion(session, distinct_id: str) -> None:
    """Record the deletion inside the caller's transaction; a repeat is a no-op."""
    session.execute(
        insert(schema.AnalyticsDeletionJob)
        .values(distinct_id=distinct_id)
        .on_conflict_do_nothing(index_elements=["distinct_id"])
    )


class PostHogPersonDeleter:
    def __init__(
        self, *, api_host: str, project_id: str, api_key: str, client: httpx.Client | None = None
    ) -> None:
        self._url = f"{api_host.rstrip('/')}/api/projects/{project_id}/persons/bulk_delete/"
        self._api_key = api_key
        self._client = client

    def delete(self, distinct_id: str) -> None:
        """Delete the person and their events; raises ``AnalyticsDeletionError`` to retry."""
        post = self._client.post if self._client is not None else httpx.post
        try:
            response = post(
                self._url,
                json={"distinct_ids": [distinct_id], "delete_events": True},
                headers={"Authorization": f"Bearer {self._api_key}"},
                timeout=REQUEST_TIMEOUT,
            )
        except httpx.HTTPError as exc:
            raise AnalyticsDeletionError(type(exc).__name__) from exc
        if response.status_code not in (200, 202):
            raise AnalyticsDeletionError(f"HTTP_{response.status_code}")
        try:
            body = response.json()
        except ValueError:
            body = {}
        if isinstance(body, dict) and body.get("deletion_errors"):
            raise AnalyticsDeletionError("DELETION_ERRORS")


def build_person_deleter(settings: Settings) -> PostHogPersonDeleter | None:
    host = settings.posthog_api_host.strip()
    project_id = settings.posthog_project_id.strip()
    key = settings.posthog_personal_api_key.strip()
    if not (host and project_id and key):
        return None
    return PostHogPersonDeleter(api_host=host, project_id=project_id, api_key=key)


class AnalyticsDeletionProcessor:
    def __init__(
        self,
        manager: DatabaseSessionManager,
        deleter: PostHogPersonDeleter,
        *,
        alert: Callable[[str], object] | None = None,
    ) -> None:
        self.manager = manager
        self.deleter = deleter
        self.alert = alert

    def process(self, now: datetime, stop_event: threading.Event | None = None) -> int:
        done = 0
        for job_id, distinct_id in self._claim(now):
            if stop_event is not None and stop_event.is_set():
                self._release(job_id)
                continue
            try:
                self.deleter.delete(distinct_id)
            except AnalyticsDeletionError as exc:
                self._fail(job_id, exc.code)
                continue
            except Exception as exc:  # never crash the worker
                self._fail(job_id, type(exc).__name__)
                continue
            self._finish(job_id)
            done += 1
        return done

    def _claim(self, now: datetime) -> list[tuple[UUID, str]]:
        job = schema.AnalyticsDeletionJob
        with self.manager.session_scope() as session:
            rows = session.scalars(
                select(job)
                .where(
                    job.attempts < MAX_ATTEMPTS,
                    or_(
                        and_(job.status == "pending", job.next_attempt_at <= now),
                        and_(job.status == "deleting", job.lease_until <= now),
                    ),
                )
                .order_by(job.next_attempt_at, job.id)
                .limit(MAX_JOBS_PER_PASS)
                .with_for_update(skip_locked=True)
            ).all()
            for row in rows:
                row.status = "deleting"
                row.lease_until = now + LEASE_TIME
                row.attempts += 1
            return [(row.id, row.distinct_id) for row in rows]

    def _finish(self, job_id: UUID) -> None:
        with self.manager.session_scope() as session:
            row = session.get(schema.AnalyticsDeletionJob, job_id)
            if row is not None:
                row.status = "done"
                row.completed_at = datetime.now(UTC)
                row.lease_until = None
                row.last_error_code = None

    def _release(self, job_id: UUID) -> None:
        with self.manager.session_scope() as session:
            row = session.get(schema.AnalyticsDeletionJob, job_id)
            if row is not None and row.status == "deleting":
                row.status = "pending"
                row.lease_until = None
                row.attempts = max(0, row.attempts - 1)

    def _fail(self, job_id: UUID, error_code: str) -> None:
        with self.manager.session_scope() as session:
            row = session.get(schema.AnalyticsDeletionJob, job_id)
            if row is None:
                return
            row.lease_until = None
            row.last_error_code = error_code
            if row.attempts < MAX_ATTEMPTS:
                row.status = "pending"
                row.next_attempt_at = datetime.now(UTC) + timedelta(
                    seconds=RETRY_DELAYS[row.attempts - 1]
                )
                logger.warning(
                    "analytics_deletion_retry",
                    job_id=str(job_id),
                    attempts=row.attempts,
                    error_code=error_code,
                )
                return
            row.status = "failed"
        logger.error("analytics_deletion_failed", job_id=str(job_id), error_code=error_code)
        if self.alert is not None:
            try:
                self.alert(
                    "PostHog person deletion gave up after "
                    f"{MAX_ATTEMPTS} attempts ({error_code}). The job is kept in "
                    "analytics_deletion_jobs (status failed); see docs/DATABASE.md."
                )
            except Exception as exc:
                logger.warning("analytics_deletion_alert_failed", error_type=type(exc).__name__)
