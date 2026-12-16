"""Friends: friend requests, friendships and their notifications (docs/FRIENDS.md).

``friend_requests`` keeps one row per request. Only one request per direction can be pending
(partial unique index); answered and cancelled rows stay, so the per-sender limits also count a
request that was cancelled and sent again. ``friendships`` stores each pair once with the smaller
user id first. Both are deleted with the account (explicitly: a deleted account is a tombstone row,
so ``ON DELETE CASCADE`` does not fire).

Notifications get the kinds ``friend_request``, ``friend_accepted`` and ``friend_post`` and the
target kind ``user`` (a request and an acceptance point at the other person's profile), and
``notification_preferences.friend_posts_enabled`` (default on) switches friend post notices off.

Additive: two new tables, one column with a default and wider CHECK lists, all ignored by the
previous release, so a backend rollback needs no downgrade. The downgrade removes the new
notifications and their push jobs first (they cannot satisfy the old CHECKs), then the column and
the tables (all friendships and requests are lost).

Revision ID: 20261216_0043
Revises: 20261211_0041
"""

import sqlalchemy as sa
from sqlalchemy.dialects import postgresql

from alembic import op

revision = "20261216_0043"
down_revision = "20261211_0041"
branch_labels = None
depends_on = None

OLD_KINDS = "kind IN ('comment', 'reply', 'nearby_lost_pet', 'publication_removed')"
NEW_KINDS = (
    "kind IN ('comment', 'reply', 'nearby_lost_pet', 'publication_removed', "
    "'friend_request', 'friend_accepted', 'friend_post')"
)
OLD_TARGETS = "target_kind IN ('post', 'lost_pet', 'adoption_post', 'forum_topic')"
NEW_TARGETS = "target_kind IN ('post', 'lost_pet', 'adoption_post', 'forum_topic', 'user')"
FRIEND_KINDS = "('friend_request', 'friend_accepted', 'friend_post')"


def upgrade() -> None:
    op.create_table(
        "friend_requests",
        sa.Column(
            "id",
            postgresql.UUID(as_uuid=True),
            primary_key=True,
            server_default=sa.text("gen_random_uuid()"),
        ),
        sa.Column(
            "sender_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "recipient_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("status", sa.Text(), nullable=False, server_default=sa.text("'pending'")),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.Column("responded_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "status IN ('pending', 'accepted', 'declined', 'cancelled')",
            name="friend_requests_status_valid",
        ),
        sa.CheckConstraint("sender_id <> recipient_id", name="friend_requests_not_self"),
    )
    op.create_index(
        "uq_friend_requests_pending_pair",
        "friend_requests",
        ["sender_id", "recipient_id"],
        unique=True,
        postgresql_where=sa.text("status = 'pending'"),
    )
    op.create_index(
        "idx_friend_requests_recipient_pending",
        "friend_requests",
        ["recipient_id", sa.text("created_at DESC")],
        postgresql_where=sa.text("status = 'pending'"),
    )
    op.create_index(
        "idx_friend_requests_sender_created",
        "friend_requests",
        ["sender_id", sa.text("created_at DESC")],
    )

    op.create_table(
        "friendships",
        sa.Column(
            "user_low_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column(
            "user_high_id",
            postgresql.UUID(as_uuid=True),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            nullable=False,
            server_default=sa.text("now()"),
        ),
        sa.CheckConstraint("user_low_id < user_high_id", name="friendships_ordered_pair"),
    )
    op.create_index("idx_friendships_user_high_id", "friendships", ["user_high_id"])

    op.add_column(
        "notification_preferences",
        sa.Column(
            "friend_posts_enabled", sa.Boolean(), nullable=False, server_default=sa.text("true")
        ),
    )
    op.drop_constraint("notifications_kind_valid", "notifications", type_="check")
    op.create_check_constraint("notifications_kind_valid", "notifications", NEW_KINDS)
    op.drop_constraint("notifications_target_kind_valid", "notifications", type_="check")
    op.create_check_constraint("notifications_target_kind_valid", "notifications", NEW_TARGETS)


def downgrade() -> None:
    # Rows of the new kinds cannot satisfy the old constraints, and old code has no push copy for
    # them: remove their push jobs explicitly, then the notifications.
    op.execute(
        f"DELETE FROM notification_push_jobs WHERE kind IN {FRIEND_KINDS} "
        "OR target_kind = 'user' "
        f"OR notification_id IN (SELECT id FROM notifications WHERE kind IN {FRIEND_KINDS})"
    )
    op.execute(f"DELETE FROM notifications WHERE kind IN {FRIEND_KINDS} OR target_kind = 'user'")
    op.drop_constraint("notifications_target_kind_valid", "notifications", type_="check")
    op.create_check_constraint("notifications_target_kind_valid", "notifications", OLD_TARGETS)
    op.drop_constraint("notifications_kind_valid", "notifications", type_="check")
    op.create_check_constraint("notifications_kind_valid", "notifications", OLD_KINDS)
    op.drop_column("notification_preferences", "friend_posts_enabled")

    op.drop_index("idx_friendships_user_high_id", table_name="friendships")
    op.drop_table("friendships")
    op.drop_index("idx_friend_requests_sender_created", table_name="friend_requests")
    op.drop_index("idx_friend_requests_recipient_pending", table_name="friend_requests")
    op.drop_index("uq_friend_requests_pending_pair", table_name="friend_requests")
    op.drop_table("friend_requests")
