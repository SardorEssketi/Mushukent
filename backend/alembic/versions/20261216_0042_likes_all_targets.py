"""Likes on lost-pet posts, adoption posts, Forum topics and comments.

Four new tables shaped exactly like ``likes`` (UUID id, target FK ``ON DELETE CASCADE``, user FK
``ON DELETE CASCADE``, unique (target, user), one index per FK): ``lost_pet_likes``,
``adoption_post_likes``, ``forum_topic_likes`` and ``comment_likes`` (comments include Forum
replies). ``lost_pets``, ``adoption_posts``, ``forum_topics`` and ``comments`` get a denormalized
``like_count INTEGER NOT NULL DEFAULT 0`` with a ``>= 0`` check, kept in step with each like
write like ``posts.like_count``. The existing ``likes`` table is not touched and no data moves.

Rollout: additive. Adding a NOT NULL column with a constant default does not rewrite the table
(PostgreSQL 11+); each check constraint scans its table once. The previous release ignores the new
tables and columns, so a backend rollback needs no downgrade. The downgrade drops the tables and
columns, so likes on these targets are lost.

Revision ID: 20261216_0042
Revises: 20261211_0041
"""

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision = "20261216_0042"
down_revision = "20261211_0041"
branch_labels = None
depends_on = None

# (like table, target FK column, target table)
LIKE_TABLES = (
    ("lost_pet_likes", "lost_pet_id", "lost_pets"),
    ("adoption_post_likes", "adoption_post_id", "adoption_posts"),
    ("forum_topic_likes", "forum_topic_id", "forum_topics"),
    ("comment_likes", "comment_id", "comments"),
)


def upgrade() -> None:
    for _, _, target in LIKE_TABLES:
        op.add_column(
            target,
            sa.Column("like_count", sa.Integer(), nullable=False, server_default=sa.text("0")),
        )
        op.create_check_constraint(f"{target}_like_count_non_negative", target, "like_count >= 0")

    for table, fk, target in LIKE_TABLES:
        op.create_table(
            table,
            sa.Column(
                "id",
                postgresql.UUID(as_uuid=True),
                primary_key=True,
                server_default=sa.text("gen_random_uuid()"),
            ),
            sa.Column(fk, postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column("user_id", postgresql.UUID(as_uuid=True), nullable=False),
            sa.Column(
                "created_at",
                sa.DateTime(timezone=True),
                nullable=False,
                server_default=sa.text("now()"),
            ),
            sa.ForeignKeyConstraint([fk], [f"{target}.id"], ondelete="CASCADE"),
            sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
            sa.UniqueConstraint(fk, "user_id", name=f"uq_{table}_{fk}_user_id"),
        )
        op.create_index(f"idx_{table}_{fk}", table, [fk])
        op.create_index(f"idx_{table}_user_id", table, ["user_id"])


def downgrade() -> None:
    for table, fk, _ in reversed(LIKE_TABLES):
        op.drop_index(f"idx_{table}_user_id", table_name=table)
        op.drop_index(f"idx_{table}_{fk}", table_name=table)
        op.drop_table(table)

    for _, _, target in reversed(LIKE_TABLES):
        op.drop_constraint(f"{target}_like_count_non_negative", target, type_="check")
        op.drop_column(target, "like_count")
