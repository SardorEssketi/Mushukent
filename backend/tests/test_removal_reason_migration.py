# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Migration 20261211_0041 (QA P9): the removal reason on "publication removed" notices.

Upgrades from 0040 with an existing notice, checks that it keeps a null reason, that a known
reason is accepted only on a removal notice and an unknown one never, then downgrades and upgrades
again. Uses a scratch database like ``test_forum_migration``.
"""

from __future__ import annotations

from uuid import uuid4

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.exc import IntegrityError

from tests.test_forum_migration import (  # noqa: F401 (fixture)
    _alembic,
    scratch_database_url,
)

BATCH3 = "20261208_0040"
REASON = "20261211_0041"


def _insert_notice(connection, user_id: str, kind: str, reason: str | None = None) -> None:
    columns = "recipient_id, kind, target_kind, target_id, event_key"
    values = ":user, :kind, 'post', :target, :key"
    if reason is not None:
        columns += ", removal_reason"
        values += ", :reason"
    connection.execute(
        text(f"INSERT INTO notifications ({columns}) VALUES ({values})"),
        {
            "user": user_id,
            "kind": kind,
            "target": str(uuid4()),
            "key": f"test:{uuid4()}",
            "reason": reason,
        },
    )


def test_removal_reason_migration_round_trips(
    scratch_database_url: str,
) -> None:  # noqa: F811
    _alembic(scratch_database_url, "upgrade", BATCH3)
    engine = create_engine(scratch_database_url)
    try:
        with engine.begin() as connection:
            user_id = str(
                connection.execute(
                    text("INSERT INTO users (email) VALUES ('owner@example.com') RETURNING id")
                ).scalar_one()
            )
            _insert_notice(connection, user_id, "publication_removed")

        _alembic(scratch_database_url, "upgrade", REASON)
        with engine.begin() as connection:
            assert connection.execute(
                text("SELECT removal_reason FROM notifications")
            ).scalars().all() == [None]
            _insert_notice(connection, user_id, "publication_removed", "spam")

        for kind, reason in (("publication_removed", "rude"), ("comment", "spam")):
            with pytest.raises(IntegrityError):
                with engine.begin() as connection:
                    _insert_notice(connection, user_id, kind, reason)

        _alembic(scratch_database_url, "downgrade", BATCH3)
        with engine.begin() as connection:
            columns = (
                connection.execute(
                    text(
                        "SELECT column_name FROM information_schema.columns "
                        "WHERE table_name = 'notifications'"
                    )
                )
                .scalars()
                .all()
            )
            assert "removal_reason" not in columns
            assert connection.execute(text("SELECT count(*) FROM notifications")).scalar_one() == 2
        _alembic(scratch_database_url, "upgrade", REASON)
    finally:
        engine.dispose()
