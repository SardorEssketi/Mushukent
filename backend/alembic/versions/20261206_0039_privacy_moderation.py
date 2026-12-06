"""Privacy and moderation (audit batch 2): suspension state, trashed media, analytics deletion.

- ``users.suspended_at`` (SEC-06): a suspended account was the same state as a deleted one
  (``is_active = false``). Inactive accounts that are not deletion tombstones (tombstones have the
  ``deleted+<id>@mushukistan.invalid`` email) are marked suspended now.
- ``media_deletion_jobs.action`` (SEC-04, ADR-0028): ``delete`` (every existing job: account
  deletion), ``trash`` (move a deleted publication's photo to the private trash bucket and purge
  the CDN) and ``purge_trash`` (delete the trash copy 7 days later).
- ``analytics_deletion_jobs`` (PRIV-01): one job per deleted account to delete its PostHog person
  and events; accounts deleted before this revision get theirs here.
- PRIV-01 for accounts deleted before this revision, as account deletion now does: the Google link
  is cleared, contact-view records in both directions are deleted (the views of a deleted
  account's lost-pet and rehoming posts: those posts lost their owner at deletion, and only
  deletion clears an owner), and feedback is unlinked (its text stays).

Additive for the application: the previous release ignores the new column, table and values (it
would treat a ``trash`` job as a plain delete, which skips the 7-day grace but exposes nothing).
The PRIV-01 backfill deletes rows and cannot be undone; the downgrade only drops the new schema.

Revision ID: 20261206_0039
Revises: 20261202_0038
"""

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision = "20261206_0039"
down_revision = "20261202_0038"
branch_labels = None
depends_on = None

TOMBSTONE = "users.email LIKE 'deleted+%@mushukistan.invalid' AND users.is_active = false"


def upgrade() -> None:
    op.add_column("users", sa.Column("suspended_at", sa.DateTime(timezone=True), nullable=True))
    op.execute(
        "UPDATE users SET suspended_at = now() "
        "WHERE is_active = false AND email NOT LIKE 'deleted+%@mushukistan.invalid'"
    )
    # Every public read checks "author not suspended" (AZ-03); suspended accounts are few.
    op.create_index(
        "idx_users_suspended",
        "users",
        ["id"],
        postgresql_where=sa.text("suspended_at IS NOT NULL"),
    )

    op.add_column(
        "media_deletion_jobs",
        sa.Column("action", sa.Text(), nullable=False, server_default=sa.text("'delete'")),
    )
    op.create_check_constraint(
        "media_deletion_jobs_action_valid",
        "media_deletion_jobs",
        "action IN ('delete', 'trash', 'purge_trash')",
    )

    op.create_table(
        "analytics_deletion_jobs",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column("distinct_id", sa.Text(), nullable=False),
        sa.Column("status", sa.Text(), nullable=False, server_default=sa.text("'pending'")),
        sa.Column("attempts", sa.Integer(), nullable=False, server_default=sa.text("0")),
        sa.Column(
            "next_attempt_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column("lease_until", sa.DateTime(timezone=True), nullable=True),
        sa.Column("completed_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("last_error_code", sa.Text(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.UniqueConstraint("distinct_id", name="uq_analytics_deletion_jobs_distinct_id"),
        sa.CheckConstraint(
            "status IN ('pending', 'deleting', 'done', 'failed')",
            name="analytics_deletion_jobs_status_valid",
        ),
        sa.CheckConstraint("attempts >= 0", name="analytics_deletion_jobs_attempts_valid"),
    )
    op.create_index(
        "idx_analytics_deletion_jobs_due",
        "analytics_deletion_jobs",
        ["next_attempt_at"],
        postgresql_where=sa.text("status IN ('pending', 'deleting')"),
    )

    # PRIV-01 for accounts deleted earlier.
    op.execute(
        "INSERT INTO analytics_deletion_jobs (distinct_id) "
        f"SELECT users.id::text FROM users WHERE {TOMBSTONE} "
        "ON CONFLICT (distinct_id) DO NOTHING"
    )
    op.execute(f"UPDATE users SET google_subject = NULL WHERE {TOMBSTONE}")
    op.execute(
        "UPDATE feedback SET user_id = NULL FROM users "
        f"WHERE feedback.user_id = users.id AND {TOMBSTONE}"
    )
    op.execute(
        "DELETE FROM contact_reveals USING users "
        "WHERE (contact_reveals.user_id = users.id OR contact_reveals.owner_id = users.id) "
        f"AND {TOMBSTONE}"
    )
    op.execute(
        "DELETE FROM contact_reveals WHERE "
        "(post_kind = 'lost_pet' AND post_id IN (SELECT id FROM lost_pets WHERE user_id IS NULL)) "
        "OR (post_kind = 'adoption' "
        "AND post_id IN (SELECT id FROM adoption_posts WHERE user_id IS NULL))"
    )


def downgrade() -> None:
    op.drop_index("idx_analytics_deletion_jobs_due", table_name="analytics_deletion_jobs")
    op.drop_table("analytics_deletion_jobs")
    op.drop_constraint("media_deletion_jobs_action_valid", "media_deletion_jobs", type_="check")
    op.drop_column("media_deletion_jobs", "action")
    op.drop_index("idx_users_suspended", table_name="users")
    op.drop_column("users", "suspended_at")
