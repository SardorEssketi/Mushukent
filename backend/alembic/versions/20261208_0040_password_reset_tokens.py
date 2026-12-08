"""Password reset tokens (audit batch 3, RET-03 / AZ-04, ADR-0029).

One row per reset email: the SHA-256 of an opaque single-use token, its expiry and the time it was
used. A Google-only account that asks for a reset gets a "sign in with Google" email and a row
that is never usable (``used_at = created_at``), so one count covers the daily email cap. Rows are
deleted on account deletion and when they are older than 24 hours.

Additive: a new, empty table the previous release ignores, so a backend rollback needs no
downgrade. The downgrade drops the table (outstanding reset links stop working).

Revision ID: 20261208_0040
Revises: 20261206_0039
"""

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision = "20261208_0040"
down_revision = "20261206_0039"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "password_reset_tokens",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "user_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("token_hash", sa.Text(), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("used_at", sa.DateTime(timezone=True), nullable=True),
        sa.UniqueConstraint("token_hash", name="uq_password_reset_tokens_token_hash"),
    )
    op.create_index(
        "idx_password_reset_tokens_user_created",
        "password_reset_tokens",
        ["user_id", sa.text("created_at DESC")],
    )
    op.create_index("idx_password_reset_tokens_created", "password_reset_tokens", ["created_at"])


def downgrade() -> None:
    op.drop_index("idx_password_reset_tokens_created", table_name="password_reset_tokens")
    op.drop_index("idx_password_reset_tokens_user_created", table_name="password_reset_tokens")
    op.drop_table("password_reset_tokens")
