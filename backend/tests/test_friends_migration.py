# ruff: noqa: F811
# Pytest fixture imports intentionally share names with fixture parameters.
"""Migration 20261216_0043 (friends): tables, the preference column and the notification CHECKs.

Upgrades from 0041 with an existing notice, checks the new defaults and constraints, then
downgrades (friend notices and their push jobs go first) and upgrades again. Uses a scratch
database like ``test_forum_migration``.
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

BEFORE = "20261216_0042"
FRIENDS = "20261216_0043"


def _user(connection, email: str) -> str:
    return str(
        connection.execute(
            text("INSERT INTO users (email) VALUES (:email) RETURNING id"), {"email": email}
        ).scalar_one()
    )


def _notice(connection, user_id: str, kind: str, target_kind: str = "post") -> None:
    connection.execute(
        text(
            "INSERT INTO notifications (recipient_id, kind, target_kind, target_id, event_key) "
            "VALUES (:user, :kind, :target_kind, :target, :key)"
        ),
        {
            "user": user_id,
            "kind": kind,
            "target_kind": target_kind,
            "target": str(uuid4()),
            "key": f"test:{uuid4()}",
        },
    )


def _tables(connection) -> set[str]:
    return set(
        connection.execute(
            text("SELECT tablename FROM pg_tables WHERE schemaname = 'public'")
        ).scalars()
    )


def test_friends_migration_round_trips(scratch_database_url: str) -> None:
    _alembic(scratch_database_url, "upgrade", BEFORE)
    engine = create_engine(scratch_database_url)
    try:
        with engine.begin() as connection:
            alice = _user(connection, "alice@example.com")
            bob = _user(connection, "bob@example.com")
            _notice(connection, alice, "comment")
            connection.execute(
                text("INSERT INTO notification_preferences (user_id) VALUES (:user)"),
                {"user": alice},
            )

        _alembic(scratch_database_url, "upgrade", FRIENDS)
        with engine.begin() as connection:
            assert {"friend_requests", "friendships"} <= _tables(connection)
            assert (
                connection.execute(
                    text("SELECT friend_posts_enabled FROM notification_preferences")
                ).scalar_one()
                is True
            )
            low, high = sorted([alice, bob])
            connection.execute(
                text("INSERT INTO friendships (user_low_id, user_high_id) VALUES (:low, :high)"),
                {"low": low, "high": high},
            )
            connection.execute(
                text("INSERT INTO friend_requests (sender_id, recipient_id) VALUES (:a, :b)"),
                {"a": alice, "b": bob},
            )
            for kind in ("friend_request", "friend_accepted"):
                _notice(connection, bob, kind, "user")
            _notice(connection, bob, "friend_post")

        bad_rows = (
            # A second pending request in the same direction.
            ("INSERT INTO friend_requests (sender_id, recipient_id) VALUES (:a, :b)", {}),
            ("INSERT INTO friend_requests (sender_id, recipient_id) VALUES (:a, :a)", {}),
            (
                "INSERT INTO friend_requests (sender_id, recipient_id, status) "
                "VALUES (:b, :a, 'maybe')",
                {},
            ),
            ("INSERT INTO friendships (user_low_id, user_high_id) VALUES (:high, :low)", {}),
        )
        for statement, _ in bad_rows:
            with pytest.raises(IntegrityError):
                with engine.begin() as connection:
                    connection.execute(
                        text(statement), {"a": alice, "b": bob, "low": low, "high": high}
                    )
        with pytest.raises(IntegrityError):
            with engine.begin() as connection:
                _notice(connection, bob, "friend_party")

        _alembic(scratch_database_url, "downgrade", BEFORE)
        with engine.begin() as connection:
            assert not {"friend_requests", "friendships"} & _tables(connection)
            assert connection.execute(text("SELECT kind FROM notifications")).scalars().all() == [
                "comment"
            ]
        with pytest.raises(IntegrityError):
            with engine.begin() as connection:
                _notice(connection, bob, "friend_post")
        _alembic(scratch_database_url, "upgrade", FRIENDS)
    finally:
        engine.dispose()
