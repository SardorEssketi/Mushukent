"""Migration 20261206_0039 (audit batch 2) on data written by the previous release.

Seeds an active account, a suspended account and a deletion tombstone (with a Google link,
feedback and contact views in both directions) at 0038, upgrades, and checks the backfills:
suspension state, the PostHog deletion job, the Google link, feedback and contact views. Then
downgrades and upgrades again. Uses a scratch database like ``test_forum_migration``.
"""

from __future__ import annotations

from sqlalchemy import create_engine, text

from tests.test_forum_migration import (  # noqa: F401 (fixture)
    FORUM,
    _alembic,
    scratch_database_url,
)

BATCH2 = "20261206_0039"


def _user(connection, email: str, *, active: bool = True, google: str | None = None) -> str:
    return str(
        connection.execute(
            text(
                "INSERT INTO users (email, is_active, google_subject) "
                "VALUES (:email, :active, :google) RETURNING id"
            ),
            {"email": email, "active": active, "google": google},
        ).scalar_one()
    )


def _lost_pet(connection, owner: str | None) -> str:
    return str(
        connection.execute(
            text(
                "INSERT INTO lost_pets (user_id, pet_name, owner_phone_number, last_seen_location) "
                "VALUES (:owner, 'Rex', '+998901234567', "
                "ST_SetSRID(ST_MakePoint(69.25, 41.3), 4326)) RETURNING id"
            ),
            {"owner": owner},
        ).scalar_one()
    )


def _reveal(connection, viewer: str, post: str, owner: str | None) -> None:
    connection.execute(
        text(
            "INSERT INTO contact_reveals (user_id, post_kind, post_id, owner_id, mode) "
            "VALUES (:viewer, 'lost_pet', :post, :owner, 'explicit')"
        ),
        {"viewer": viewer, "post": post, "owner": owner},
    )


def test_batch2_migration_backfills_and_round_trips(
    scratch_database_url: str,
) -> None:  # noqa: F811
    _alembic(scratch_database_url, "upgrade", FORUM)
    engine = create_engine(scratch_database_url)
    try:
        with engine.begin() as connection:
            active = _user(connection, "active@example.com")
            suspended = _user(connection, "suspended@example.com", active=False)
            tombstone_id = _user(connection, "placeholder@example.com", active=False, google="g-1")
            connection.execute(
                text("UPDATE users SET email = :email WHERE id = :id"),
                {"email": f"deleted+{tombstone_id}@mushukistan.invalid", "id": tombstone_id},
            )
            active_pet = _lost_pet(connection, active)
            orphan_pet = _lost_pet(connection, None)  # the tombstone's, owner cleared at deletion
            _reveal(connection, tombstone_id, active_pet, active)  # the deleted user viewed
            _reveal(connection, active, orphan_pet, None)  # someone viewed the deleted user's
            _reveal(connection, suspended, active_pet, active)  # unrelated: kept
            connection.execute(
                text(
                    "INSERT INTO feedback (user_id, category, message) "
                    "VALUES (:id, 'bug', 'Something is broken here')"
                ),
                {"id": tombstone_id},
            )

        _alembic(scratch_database_url, "upgrade", BATCH2)

        with engine.begin() as connection:
            states = dict(
                connection.execute(
                    text("SELECT id::text, suspended_at IS NOT NULL FROM users")
                ).all()
            )
            assert states == {active: False, suspended: True, tombstone_id: False}
            assert (
                connection.execute(
                    text("SELECT google_subject FROM users WHERE id = :id"), {"id": tombstone_id}
                ).scalar_one()
                is None
            )
            assert connection.execute(
                text("SELECT distinct_id FROM analytics_deletion_jobs")
            ).scalars().all() == [tombstone_id]
            assert connection.execute(
                text("SELECT user_id::text FROM contact_reveals")
            ).scalars().all() == [suspended]
            assert connection.execute(text("SELECT user_id, message FROM feedback")).one() == (
                None,
                "Something is broken here",
            )
            assert (
                connection.execute(text("SELECT DISTINCT action FROM media_deletion_jobs"))
                .scalars()
                .all()
                == []
            )
            connection.execute(
                text("INSERT INTO media_deletion_jobs (object_key, reason) VALUES ('k', 'r')")
            )
            assert (
                connection.execute(text("SELECT action FROM media_deletion_jobs")).scalar_one()
                == "delete"
            )

        _alembic(scratch_database_url, "downgrade", FORUM)
        _alembic(scratch_database_url, "upgrade", BATCH2)
        with engine.begin() as connection:
            assert (
                connection.execute(
                    text("SELECT count(*) FROM users WHERE suspended_at IS NOT NULL")
                ).scalar_one()
                == 1
            )
    finally:
        engine.dispose()
