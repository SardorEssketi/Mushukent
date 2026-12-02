"""Forum topics (ADR-0026): topics, topic photos, and forum replies as comments.

Adds ``forum_topics`` and ``forum_topic_photos``, a fourth comment target
``comments.forum_topic_id``
and the ``forum_topic`` value for report targets, notification targets and publication operations.

PostgreSQL cannot use an enum value added by ``ALTER TYPE ... ADD VALUE`` in the transaction that
added it. The upgrade never uses ``'forum_topic'`` of ``report_target_type`` at all; the value is
added in its own autocommit block after the transactional part, together with the comment indexes,
which are built CONCURRENTLY so writes to ``comments`` are not blocked (as in 0035).

The downgrade cannot drop an enum value, so it rebuilds ``report_target_type`` without it after
deleting every forum row (reports, notifications, publication operations, comments, topics).
Never run the downgrade against production.

Revision ID: 20261202_0038
Revises: 20261125_0037
"""

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision = "20261202_0038"
down_revision = "20261125_0037"
branch_labels = None
depends_on = None

CATEGORIES = ("health", "food_care", "behavior", "street_cats", "about_app")
OLD_TARGETS = "'post', 'lost_pet', 'adoption_post'"
NEW_TARGETS = "'post', 'lost_pet', 'adoption_post', 'forum_topic'"
OLD_REPORT_TARGETS = "'post', 'comment', 'user', 'cat', 'lost_pet', 'adoption_post'"


def upgrade() -> None:
    op.create_table(
        "forum_topics",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "user_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column("category", sa.Text(), nullable=False),
        sa.Column("title", sa.Text(), nullable=False),
        sa.Column("body", sa.Text(), nullable=False),
        sa.Column("is_pinned", sa.Boolean(), nullable=False, server_default=sa.text("false")),
        sa.Column("pinned_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("reply_count", sa.Integer(), nullable=False, server_default=sa.text("0")),
        sa.Column(
            "last_activity_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column("edited_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "deleted_by_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column("deleted_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "category IN (" + ", ".join(f"'{value}'" for value in CATEGORIES) + ")",
            name="forum_topics_category_valid",
        ),
        sa.CheckConstraint(
            "char_length(title) BETWEEN 1 AND 120", name="forum_topics_title_length"
        ),
        sa.CheckConstraint("char_length(body) BETWEEN 1 AND 5000", name="forum_topics_body_length"),
        sa.CheckConstraint("reply_count >= 0", name="forum_topics_reply_count_non_negative"),
    )
    op.create_index(
        "idx_forum_topics_list",
        "forum_topics",
        [sa.text("is_pinned DESC"), sa.text("last_activity_at DESC"), sa.text("id DESC")],
        postgresql_where=sa.text("deleted_at IS NULL"),
    )
    op.create_index(
        "idx_forum_topics_category_list",
        "forum_topics",
        [
            "category",
            sa.text("is_pinned DESC"),
            sa.text("last_activity_at DESC"),
            sa.text("id DESC"),
        ],
        postgresql_where=sa.text("deleted_at IS NULL"),
    )
    op.create_index(
        "idx_forum_topics_user_id_created_at", "forum_topics", ["user_id", "created_at"]
    )
    op.create_index("idx_forum_topics_deleted_by_id", "forum_topics", ["deleted_by_id"])

    op.create_table(
        "forum_topic_photos",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "topic_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("forum_topics.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("photo_url", sa.Text(), nullable=False),
        sa.Column("thumb_url", sa.Text(), nullable=True),
        sa.Column("position", sa.Integer(), nullable=False, server_default=sa.text("0")),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.CheckConstraint("position >= 0", name="forum_topic_photo_position_non_negative"),
    )
    op.create_index(
        "idx_forum_topic_photos_topic_id_position",
        "forum_topic_photos",
        ["topic_id", "position"],
    )

    # A new nullable column is a catalog-only change; existing rows keep a NULL forum target.
    op.add_column(
        "comments",
        sa.Column("forum_topic_id", postgresql.UUID(as_uuid=True), nullable=True),
    )
    op.create_foreign_key(
        "fk_comments_forum_topic_id_forum_topics",
        "comments",
        "forum_topics",
        ["forum_topic_id"],
        ["id"],
        ondelete="CASCADE",
    )
    op.drop_constraint("comments_exactly_one_target", "comments", type_="check")
    op.create_check_constraint(
        "comments_exactly_one_target",
        "comments",
        "((post_id IS NOT NULL)::int + "
        "(lost_pet_id IS NOT NULL)::int + "
        "(adoption_post_id IS NOT NULL)::int + "
        "(forum_topic_id IS NOT NULL)::int) = 1",
    )

    for table, name in (
        ("notifications", "notifications_target_kind_valid"),
        ("publication_operations", "publication_operation_kind"),
    ):
        op.drop_constraint(name, table, type_="check")
        op.create_check_constraint(name, table, f"target_kind IN ({NEW_TARGETS})")

    # Outside the transaction above: the enum value is committed on its own and is not used here.
    with op.get_context().autocommit_block():
        op.execute("ALTER TYPE report_target_type ADD VALUE IF NOT EXISTS 'forum_topic'")
        op.execute(
            "CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_comments_forum_topic_id "
            "ON comments (forum_topic_id)"
        )
        op.execute(
            "CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_comments_forum_topic_visible "
            "ON comments (forum_topic_id, user_id) WHERE deleted_at IS NULL"
        )


def downgrade() -> None:
    # Forum rows first, so the restored constraints and enum hold for what is left.
    op.execute("DELETE FROM reports WHERE target_type::text = 'forum_topic'")
    op.execute(
        "DELETE FROM notification_push_jobs WHERE target_kind = 'forum_topic' "
        "OR notification_id IN (SELECT id FROM notifications WHERE target_kind = 'forum_topic')"
    )
    op.execute("DELETE FROM notifications WHERE target_kind = 'forum_topic'")
    op.execute("DELETE FROM publication_operations WHERE target_kind = 'forum_topic'")
    op.execute("DELETE FROM comments WHERE forum_topic_id IS NOT NULL")

    for table, name in (
        ("notifications", "notifications_target_kind_valid"),
        ("publication_operations", "publication_operation_kind"),
    ):
        op.drop_constraint(name, table, type_="check")
        op.create_check_constraint(name, table, f"target_kind IN ({OLD_TARGETS})")

    op.drop_constraint("comments_exactly_one_target", "comments", type_="check")
    op.create_check_constraint(
        "comments_exactly_one_target",
        "comments",
        "((post_id IS NOT NULL)::int + "
        "(lost_pet_id IS NOT NULL)::int + "
        "(adoption_post_id IS NOT NULL)::int) = 1",
    )
    op.drop_index("idx_comments_forum_topic_visible", table_name="comments")
    op.drop_index("idx_comments_forum_topic_id", table_name="comments")
    op.drop_constraint("fk_comments_forum_topic_id_forum_topics", "comments", type_="foreignkey")
    op.drop_column("comments", "forum_topic_id")

    op.drop_table("forum_topic_photos")
    op.drop_table("forum_topics")

    # An enum value cannot be dropped: rebuild the type without 'forum_topic' (as 0014 did).
    op.execute("ALTER TYPE report_target_type RENAME TO report_target_type_old")
    op.execute(f"CREATE TYPE report_target_type AS ENUM ({OLD_REPORT_TARGETS})")
    op.execute(
        "ALTER TABLE reports ALTER COLUMN target_type TYPE report_target_type "
        "USING target_type::text::report_target_type"
    )
    op.execute("DROP TYPE report_target_type_old")
