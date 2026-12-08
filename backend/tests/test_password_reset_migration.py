"""Migration 20261208_0040 (audit batch 3): the password reset token table.

Upgrades from 0039, checks the table, its unique token hash and the cascade on user removal, then
downgrades and upgrades again. Uses a scratch database like ``test_forum_migration``.
"""

from __future__ import annotations

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.exc import IntegrityError

from tests.test_forum_migration import (  # noqa: F401 (fixture)
    _alembic,
    scratch_database_url,
)

BATCH2 = "20261206_0039"
BATCH3 = "20261208_0040"


def _insert_token(connection, user_id: str, token_hash: str) -> None:
    connection.execute(
        text(
            "INSERT INTO password_reset_tokens (user_id, token_hash, expires_at) "
            "VALUES (:user, :hash, now() + interval '1 hour')"
        ),
        {"user": user_id, "hash": token_hash},
    )


def test_password_reset_migration_round_trips(
    scratch_database_url: str,
) -> None:  # noqa: F811
    _alembic(scratch_database_url, "upgrade", BATCH2)
    _alembic(scratch_database_url, "upgrade", BATCH3)
    engine = create_engine(scratch_database_url)
    try:
        with engine.begin() as connection:
            user_id = str(
                connection.execute(
                    text("INSERT INTO users (email) VALUES ('reset@example.com') RETURNING id")
                ).scalar_one()
            )
            _insert_token(connection, user_id, "hash-1")
            row = connection.execute(
                text("SELECT created_at IS NOT NULL, used_at FROM password_reset_tokens")
            ).one()
            assert row == (True, None)

        with pytest.raises(IntegrityError):
            with engine.begin() as connection:
                _insert_token(connection, user_id, "hash-1")

        with engine.begin() as connection:
            connection.execute(text("DELETE FROM users WHERE id = :id"), {"id": user_id})
            assert (
                connection.execute(text("SELECT count(*) FROM password_reset_tokens")).scalar_one()
                == 0
            )

        _alembic(scratch_database_url, "downgrade", BATCH2)
        with engine.begin() as connection:
            assert (
                connection.execute(
                    text("SELECT to_regclass('public.password_reset_tokens')")
                ).scalar_one()
                is None
            )
        _alembic(scratch_database_url, "upgrade", BATCH3)
    finally:
        engine.dispose()
