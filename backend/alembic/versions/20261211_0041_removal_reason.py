"""Removal reason on "publication removed" notices (QA P9).

A nullable ``notifications.removal_reason`` holds the category a moderator chose when removing a
publication (child_safety, inappropriate, harassment, spam, other). Older notices and removals by
older moderator clients have none, and the app shows the generic text.

Additive: a nullable column the previous release ignores, so a backend rollback needs no
downgrade. The downgrade drops the column (stored reasons are lost).

Revision ID: 20261211_0041
Revises: 20261208_0040
"""

import sqlalchemy as sa

from alembic import op

revision = "20261211_0041"
down_revision = "20261208_0040"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("notifications", sa.Column("removal_reason", sa.Text(), nullable=True))
    op.create_check_constraint(
        "notifications_removal_reason_valid",
        "notifications",
        "removal_reason IS NULL OR (kind = 'publication_removed' AND removal_reason IN "
        "('child_safety', 'inappropriate', 'harassment', 'spam', 'other'))",
    )


def downgrade() -> None:
    op.drop_constraint("notifications_removal_reason_valid", "notifications", type_="check")
    op.drop_column("notifications", "removal_reason")
