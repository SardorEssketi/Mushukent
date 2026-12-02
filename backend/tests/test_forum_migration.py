"""Migration 20261202_0038 (Forum): upgrade -> downgrade -> upgrade with forum rows present.

Runs Alembic in a subprocess against a scratch database created next to the integration test
database (same local server, name ending in ``_forum_migration_test``), and drops it afterwards.
It checks the two PostgreSQL enum points of the migration: ``'forum_topic'`` is added to
``report_target_type`` outside the migration transaction, and the downgrade rebuilds the type
without it (an enum value cannot be dropped).
"""

from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url
from sqlalchemy.exc import IntegrityError

BACKEND_DIR = Path(__file__).resolve().parents[1]
PREVIOUS = "20261125_0037"
FORUM = "20261202_0038"


def _alembic(url: str, *args: str) -> None:
    env = {**os.environ, "DATABASE_URL": url, "APP_ENV": "test"}
    result = subprocess.run(
        [sys.executable, "-m", "alembic", *args],
        cwd=BACKEND_DIR,
        env=env,
        capture_output=True,
        text=True,
        timeout=600,
    )
    assert result.returncode == 0, result.stderr[-4000:]


@pytest.fixture
def scratch_database_url(integration_database_url: str):
    base = make_url(integration_database_url)
    name = f"{base.database}_forum_migration_test"
    admin = create_engine(base, isolation_level="AUTOCOMMIT")
    with admin.connect() as connection:
        connection.execute(text(f'DROP DATABASE IF EXISTS "{name}"'))
        connection.execute(text(f'CREATE DATABASE "{name}"'))
    url = base.set(database=name).render_as_string(hide_password=False)
    try:
        yield url
    finally:
        with admin.connect() as connection:
            connection.execute(text(f'DROP DATABASE IF EXISTS "{name}" WITH (FORCE)'))
        admin.dispose()


def _enum_values(connection) -> list[str]:
    return list(
        connection.execute(
            text("SELECT unnest(enum_range(NULL::report_target_type))::text")
        ).scalars()
    )


def test_forum_migration_round_trip_with_forum_rows(scratch_database_url: str) -> None:
    _alembic(scratch_database_url, "upgrade", FORUM)
    engine = create_engine(scratch_database_url)
    try:
        with engine.begin() as connection:
            assert "forum_topic" in _enum_values(connection)
            topic_id = connection.execute(
                text(
                    "INSERT INTO forum_topics (category, title, body) "
                    "VALUES ('health', 'Title', 'Body') RETURNING id"
                )
            ).scalar_one()
            connection.execute(
                text("INSERT INTO forum_topic_photos (topic_id, photo_url) VALUES (:id, 'u')"),
                {"id": topic_id},
            )
            connection.execute(
                text("INSERT INTO comments (forum_topic_id, content) VALUES (:id, 'reply')"),
                {"id": topic_id},
            )
            connection.execute(
                text("INSERT INTO reports (target_type, target_id) VALUES ('forum_topic', :id)"),
                {"id": topic_id},
            )
            # A comment still needs exactly one target.
            with pytest.raises(IntegrityError):
                with connection.begin_nested():
                    connection.execute(text("INSERT INTO comments (content) VALUES ('none')"))
            with pytest.raises(IntegrityError):
                with connection.begin_nested():
                    connection.execute(
                        text(
                            "INSERT INTO forum_topics (category, title, body) "
                            "VALUES ('selling', 'Title', 'Body')"
                        )
                    )

        _alembic(scratch_database_url, "downgrade", PREVIOUS)
        with engine.begin() as connection:
            assert "forum_topic" not in _enum_values(connection)
            assert connection.execute(text("SELECT to_regclass('forum_topics')")).scalar() is None
            assert connection.execute(text("SELECT count(*) FROM reports")).scalar_one() == 0
            columns = connection.execute(
                text(
                    "SELECT column_name FROM information_schema.columns "
                    "WHERE table_name = 'comments' AND column_name = 'forum_topic_id'"
                )
            ).all()
            assert columns == []

        _alembic(scratch_database_url, "upgrade", "head")
        with engine.begin() as connection:
            assert "forum_topic" in _enum_values(connection)
            indexes = set(
                connection.execute(
                    text("SELECT indexname FROM pg_indexes WHERE tablename = 'comments'")
                ).scalars()
            )
            assert {"idx_comments_forum_topic_id", "idx_comments_forum_topic_visible"} <= indexes
    finally:
        engine.dispose()
