from __future__ import annotations

from datetime import datetime
from uuid import UUID

from geoalchemy2 import Geometry
from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Computed,
    DateTime,
    ForeignKey,
    Index,
    Integer,
    SmallInteger,
    Text,
    UniqueConstraint,
    text,
)
from sqlalchemy.dialects.postgresql import DOUBLE_PRECISION, ENUM, JSONB
from sqlalchemy.dialects.postgresql import UUID as PGUUID
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.infrastructure.db.base import Base
from app.infrastructure.db.enums import (
    CatStatus,
    ForumCategory,
    LeaderboardType,
    PlaceCategory,
    PlaceSource,
    PostKind,
    ReportStatus,
    ReportTargetType,
)
from app.infrastructure.db.mixins import (
    CreatedAtMixin,
    SoftDeleteMixin,
    TimestampMixin,
    UUIDPrimaryKeyMixin,
)

cat_status_enum = ENUM(
    CatStatus.HEALTHY.value,
    CatStatus.INJURED.value,
    CatStatus.NEEDS_HELP.value,
    CatStatus.ADOPTED.value,
    CatStatus.UNKNOWN.value,
    CatStatus.FEED.value,
    name="cat_status",
)

post_kind_enum = ENUM(
    PostKind.OBSERVATION.value,
    PostKind.NEEDS_HELP.value,
    name="post_kind",
)

report_target_type_enum = ENUM(
    ReportTargetType.POST.value,
    ReportTargetType.COMMENT.value,
    ReportTargetType.USER.value,
    ReportTargetType.CAT.value,
    ReportTargetType.LOST_PET.value,
    ReportTargetType.ADOPTION_POST.value,
    ReportTargetType.FORUM_TOPIC.value,
    name="report_target_type",
)

report_status_enum = ENUM(
    ReportStatus.OPEN.value,
    ReportStatus.RESOLVED.value,
    ReportStatus.DISMISSED.value,
    name="report_status",
)

leaderboard_type_enum = ENUM(
    LeaderboardType.MOST_ACTIVE.value,
    LeaderboardType.MOST_POPULAR.value,
    LeaderboardType.TOP_HELPERS.value,
    name="leaderboard_type",
)

place_category_enum = ENUM(
    PlaceCategory.PET_SHOP.value,
    PlaceCategory.VETERINARY.value,
    PlaceCategory.VETERINARY_PHARMACY.value,
    PlaceCategory.SHELTER.value,
    name="place_category",
)

place_source_enum = ENUM(
    PlaceSource.OSM.value,
    PlaceSource.MANUAL.value,
    name="place_source",
)


class PublicationOperation(Base):
    __tablename__ = "publication_operations"
    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    key: Mapped[UUID] = mapped_column(PGUUID(as_uuid=True), primary_key=True)
    target_kind: Mapped[str] = mapped_column(Text, nullable=False)
    fingerprint: Mapped[str] = mapped_column(Text, nullable=False)
    target_id: Mapped[UUID] = mapped_column(PGUUID(as_uuid=True), nullable=False)
    owner_token: Mapped[UUID] = mapped_column(PGUUID(as_uuid=True), nullable=False)
    state: Mapped[str] = mapped_column(Text, nullable=False)
    lease_expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    media_keys: Mapped[list] = mapped_column(
        JSONB, nullable=False, default=list, server_default=text("'[]'::jsonb")
    )
    __table_args__ = (
        CheckConstraint(
            "state IN ('pending', 'completed', 'failed')", name="publication_operation_state"
        ),
        CheckConstraint(
            "target_kind IN ('post', 'lost_pet', 'adoption_post', 'forum_topic')",
            name="publication_operation_kind",
        ),
    )


class User(UUIDPrimaryKeyMixin, Base):
    __tablename__ = "users"

    email: Mapped[str] = mapped_column(Text, nullable=False, unique=True)
    email_verified: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=False,
        server_default=text("false"),
    )
    password_hash: Mapped[str | None] = mapped_column(Text, nullable=True)
    google_subject: Mapped[str | None] = mapped_column(Text, nullable=True, unique=True)
    legacy_google_unbound: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    name: Mapped[str | None] = mapped_column(Text, nullable=True)
    avatar_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    phone_number: Mapped[str | None] = mapped_column(Text, nullable=True)
    telegram_username: Mapped[str | None] = mapped_column(Text, nullable=True)
    preferred_language: Mapped[str] = mapped_column(
        Text,
        nullable=False,
        default="en",
        server_default=text("'en'"),
    )
    allow_public_activity_view: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
        server_default=text("true"),
    )
    bio: Mapped[str | None] = mapped_column(Text, nullable=True)
    accepted_terms_version: Mapped[str | None] = mapped_column(Text, nullable=True)
    accepted_privacy_version: Mapped[str | None] = mapped_column(Text, nullable=True)
    accepted_legal_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    is_active: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
        server_default=text("true"),
    )
    is_moderator: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=False,
        server_default=text("false"),
    )
    # Set while a moderator has suspended the account (SEC-06). A suspended account is also
    # inactive; an inactive account without it is a deletion tombstone. Suspension hides the
    # user's content everywhere until it is lifted (AZ-03).
    suspended_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    registered_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=text("now()"),
    )
    last_login_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_active_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    created_cats: Mapped[list["Cat"]] = relationship(
        back_populates="creator",
        foreign_keys="Cat.created_by",
        passive_deletes=True,
    )
    posts: Mapped[list["Post"]] = relationship(back_populates="author", passive_deletes=True)
    comments: Mapped[list["Comment"]] = relationship(
        back_populates="author",
        foreign_keys="Comment.user_id",
        passive_deletes=True,
    )
    likes: Mapped[list["Like"]] = relationship(back_populates="user", passive_deletes=True)
    reports_created: Mapped[list["Report"]] = relationship(
        back_populates="reporter",
        foreign_keys="Report.reporter_id",
        passive_deletes=True,
    )
    reports_handled: Mapped[list["Report"]] = relationship(
        back_populates="handler",
        foreign_keys="Report.handled_by",
        passive_deletes=True,
    )
    lost_pets: Mapped[list["LostPet"]] = relationship(
        back_populates="author",
        foreign_keys="LostPet.user_id",
        passive_deletes=True,
    )
    forum_topics: Mapped[list["ForumTopic"]] = relationship(
        back_populates="author",
        passive_deletes=True,
        foreign_keys="ForumTopic.user_id",
    )
    adoption_posts: Mapped[list["AdoptionPost"]] = relationship(
        back_populates="author",
        foreign_keys="AdoptionPost.user_id",
        passive_deletes=True,
    )
    refresh_sessions: Mapped[list["AuthRefreshSession"]] = relationship(
        back_populates="user",
        cascade="all, delete-orphan",
        passive_deletes=True,
    )

    __table_args__ = (
        Index(
            "idx_users_suspended",
            "id",
            postgresql_where=text("suspended_at IS NOT NULL"),
        ),
        CheckConstraint(
            "preferred_language IN ('en', 'uz', 'ru')",
            name="preferred_language_supported",
        ),
        Index(
            "uq_users_email_normalized",
            text("lower(trim(email))"),
            unique=True,
        ),
        Index("idx_users_registered_at", "registered_at"),
        Index(
            "idx_users_active_last_activity",
            "last_active_at",
            postgresql_where=text("is_active = true AND last_active_at IS NOT NULL"),
        ),
    )


class AuthRefreshSession(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "auth_refresh_sessions"

    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    token_hash: Mapped[str] = mapped_column(Text, nullable=False, unique=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    revoked_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    user: Mapped["User"] = relationship(back_populates="refresh_sessions")

    __table_args__ = (
        Index("idx_auth_refresh_sessions_user_id", "user_id"),
        Index("idx_auth_refresh_sessions_token_hash", "token_hash"),
        Index("idx_auth_refresh_sessions_expires_at", "expires_at"),
    )


class PasswordResetToken(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """One password reset email (RET-03, ADR-0029): the SHA-256 of a single-use token.

    A Google-only account's "sign in with Google" email gets a row that is never usable
    (``used_at = created_at``), so the daily email cap counts rows. Deleted on account deletion
    and after 24 hours.
    """

    __tablename__ = "password_reset_tokens"

    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    token_hash: Mapped[str] = mapped_column(Text, nullable=False)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    __table_args__ = (
        UniqueConstraint("token_hash", name="uq_password_reset_tokens_token_hash"),
        Index("idx_password_reset_tokens_user_created", "user_id", text("created_at DESC")),
        Index("idx_password_reset_tokens_created", "created_at"),
    )


class Cat(UUIDPrimaryKeyMixin, TimestampMixin, SoftDeleteMixin, Base):
    __tablename__ = "cats"

    name: Mapped[str | None] = mapped_column(Text, nullable=True)
    status: Mapped[CatStatus] = mapped_column(
        cat_status_enum,
        nullable=False,
        server_default=text("'unknown'"),
    )
    approximate_age_smallyears: Mapped[int | None] = mapped_column(SmallInteger, nullable=True)
    created_by: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    first_seen_at: Mapped[datetime | None] = mapped_column(nullable=True)
    last_seen_at: Mapped[datetime | None] = mapped_column(nullable=True)
    cover_photo_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    canonical_location: Mapped[object | None] = mapped_column(
        Geometry(geometry_type="POINT", srid=4326, spatial_index=False),
        nullable=True,
    )
    total_observations: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    total_contributors: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    total_likes: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    is_active: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
        server_default=text("true"),
    )
    merged_into: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("cats.id", ondelete="SET NULL"),
        nullable=True,
    )

    creator: Mapped["User | None"] = relationship(back_populates="created_cats")
    merged_target: Mapped["Cat | None"] = relationship(
        remote_side="Cat.id",
        foreign_keys="Cat.merged_into",
    )
    posts: Mapped[list["Post"]] = relationship(back_populates="cat", passive_deletes=True)

    __table_args__ = (
        CheckConstraint(
            "approximate_age_smallyears IS NULL OR approximate_age_smallyears BETWEEN 0 AND 60",
            name="approximate_age_smallyears_range",
        ),
        CheckConstraint("merged_into IS NULL OR merged_into <> id", name="merged_into_not_self"),
        CheckConstraint("total_observations >= 0", name="total_observations_non_negative"),
        CheckConstraint("total_contributors >= 0", name="total_contributors_non_negative"),
        CheckConstraint("total_likes >= 0", name="total_likes_non_negative"),
        Index("cats_canonical_location_gist", "canonical_location", postgresql_using="gist"),
        Index("idx_cats_created_at", "created_at"),
    )


class Post(UUIDPrimaryKeyMixin, TimestampMixin, SoftDeleteMixin, Base):
    __tablename__ = "posts"

    cat_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("cats.id", ondelete="CASCADE"),
        nullable=False,
    )
    user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    photo_url: Mapped[str] = mapped_column(Text, nullable=False)
    thumb_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    location: Mapped[object] = mapped_column(
        Geometry(geometry_type="POINT", srid=4326, spatial_index=False),
        nullable=True,
    )
    latitude: Mapped[float | None] = mapped_column(
        DOUBLE_PRECISION,
        Computed("ST_Y(location::geometry)", persisted=True),
    )
    longitude: Mapped[float | None] = mapped_column(
        DOUBLE_PRECISION,
        Computed("ST_X(location::geometry)", persisted=True),
    )
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    kind: Mapped[PostKind] = mapped_column(
        post_kind_enum,
        nullable=False,
        server_default=text("'observation'"),
    )
    status: Mapped[CatStatus | None] = mapped_column(cat_status_enum, nullable=True)
    is_public: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
        server_default=text("true"),
    )
    like_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    comment_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    view_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )

    cat: Mapped["Cat"] = relationship(back_populates="posts")
    author: Mapped["User | None"] = relationship(back_populates="posts")
    photos: Mapped[list["PostPhoto"]] = relationship(
        back_populates="post",
        cascade="all, delete-orphan",
        passive_deletes=True,
        order_by="PostPhoto.position",
    )
    comments: Mapped[list["Comment"]] = relationship(back_populates="post", passive_deletes=True)
    likes: Mapped[list["Like"]] = relationship(back_populates="post", passive_deletes=True)
    history: Mapped[list["PostHistory"]] = relationship(
        back_populates="post",
        passive_deletes=True,
        order_by="PostHistory.created_at.desc()",
    )

    __table_args__ = (
        CheckConstraint("like_count >= 0", name="like_count_non_negative"),
        CheckConstraint("comment_count >= 0", name="comment_count_non_negative"),
        CheckConstraint("view_count >= 0", name="view_count_non_negative"),
        Index("posts_location_gist", "location", postgresql_using="gist"),
        # Map pins: newest public post per cat (migration 20261114_0033).
        Index(
            "idx_posts_cat_public_latest",
            "cat_id",
            text("created_at DESC"),
            text("id DESC"),
            postgresql_where=text("deleted_at IS NULL AND is_public IS true"),
        ),
        # Popular feed order (migration 20261114_0034).
        Index(
            "idx_posts_popular",
            text("like_count DESC"),
            text("created_at DESC"),
            text("id DESC"),
            postgresql_where=text("deleted_at IS NULL"),
        ),
        # Nearest-first `nearby` feed (KNN on geography; migration 20261114_0032).
        Index(
            "idx_posts_location_geography_knn",
            text("geography(location)"),
            postgresql_using="gist",
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_posts_created_at", "created_at"),
        Index(
            "idx_posts_active_created_at",
            "created_at",
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_posts_user_id", "user_id"),
        Index("idx_posts_cat_id", "cat_id"),
        Index("idx_posts_kind", "kind"),
    )


class PostPhoto(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "post_photos"

    post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("posts.id", ondelete="CASCADE"),
        nullable=False,
    )
    photo_url: Mapped[str] = mapped_column(Text, nullable=False)
    thumb_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    position: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )

    post: Mapped["Post"] = relationship(back_populates="photos")

    __table_args__ = (
        CheckConstraint("position >= 0", name="post_photo_position_non_negative"),
        Index("idx_post_photos_post_id_position", "post_id", "position"),
    )


class PostHistory(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "post_history"

    post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("posts.id", ondelete="CASCADE"),
        nullable=False,
    )
    actor_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    action: Mapped[str] = mapped_column(Text, nullable=False)
    before: Mapped[dict] = mapped_column(JSONB, nullable=False)
    after: Mapped[dict] = mapped_column(JSONB, nullable=False)

    post: Mapped["Post"] = relationship(back_populates="history")
    actor: Mapped["User | None"] = relationship(foreign_keys=[actor_id])

    __table_args__ = (
        CheckConstraint("action IN ('edited', 'deleted')", name="post_history_action_valid"),
        Index("idx_post_history_post_id_created_at", "post_id", "created_at"),
        Index("idx_post_history_actor_id", "actor_id"),
    )


class Comment(UUIDPrimaryKeyMixin, TimestampMixin, SoftDeleteMixin, Base):
    __tablename__ = "comments"

    post_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("posts.id", ondelete="CASCADE"),
        nullable=True,
    )
    lost_pet_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("lost_pets.id", ondelete="CASCADE"),
        nullable=True,
    )
    adoption_post_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("adoption_posts.id", ondelete="CASCADE"),
        nullable=True,
    )
    forum_topic_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("forum_topics.id", ondelete="CASCADE"),
        nullable=True,
    )
    parent_comment_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("comments.id", ondelete="CASCADE"),
        nullable=True,
    )
    user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    edited_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True),
        nullable=True,
    )
    deleted_by_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    content: Mapped[str] = mapped_column(Text, nullable=False)
    # Global like count (likes table of this target), maintained with each like write.
    like_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )

    post: Mapped["Post"] = relationship(back_populates="comments")
    lost_pet: Mapped["LostPet | None"] = relationship(back_populates="comments")
    adoption_post: Mapped["AdoptionPost | None"] = relationship(back_populates="comments")
    forum_topic: Mapped["ForumTopic | None"] = relationship(back_populates="comments")
    author: Mapped["User | None"] = relationship(
        back_populates="comments",
        foreign_keys=[user_id],
    )
    deleted_by: Mapped["User | None"] = relationship(foreign_keys=[deleted_by_id])

    __table_args__ = (
        CheckConstraint(
            "((post_id IS NOT NULL)::int + "
            "(lost_pet_id IS NOT NULL)::int + "
            "(adoption_post_id IS NOT NULL)::int + "
            "(forum_topic_id IS NOT NULL)::int) = 1",
            name="comments_exactly_one_target",
        ),
        CheckConstraint("like_count >= 0", name="comments_like_count_non_negative"),
        Index("idx_comments_post_id", "post_id"),
        # Visible comment counts as index-only scans (migration 20261114_0035).
        Index(
            "idx_comments_post_visible",
            "post_id",
            "user_id",
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_comments_lost_pet_id", "lost_pet_id"),
        Index("idx_comments_adoption_post_id", "adoption_post_id"),
        Index("idx_comments_forum_topic_id", "forum_topic_id"),
        # Visible reply counts as index-only scans (migration 20261202_0038).
        Index(
            "idx_comments_forum_topic_visible",
            "forum_topic_id",
            "user_id",
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_comments_parent_comment_id", "parent_comment_id"),
        Index("idx_comments_user_id", "user_id"),
        Index("idx_comments_deleted_by_id", "deleted_by_id"),
    )


class Like(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "likes"

    post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("posts.id", ondelete="CASCADE"),
        nullable=False,
    )
    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )

    post: Mapped["Post"] = relationship(back_populates="likes")
    user: Mapped["User"] = relationship(back_populates="likes")

    __table_args__ = (
        UniqueConstraint("post_id", "user_id", name="uq_likes_post_id_user_id"),
        Index("idx_likes_post_id", "post_id"),
        Index("idx_likes_user_id", "user_id"),
    )


class LostPetLike(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """A like on a row of ``lost_pets``; same shape and rules as ``likes`` (migration 0042)."""

    __tablename__ = "lost_pet_likes"

    lost_pet_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("lost_pets.id", ondelete="CASCADE"),
        nullable=False,
    )
    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )

    __table_args__ = (
        UniqueConstraint("lost_pet_id", "user_id", name="uq_lost_pet_likes_lost_pet_id_user_id"),
        Index("idx_lost_pet_likes_lost_pet_id", "lost_pet_id"),
        Index("idx_lost_pet_likes_user_id", "user_id"),
    )


class AdoptionPostLike(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """A like on a row of ``adoption_posts``; same shape and rules as ``likes`` (migration 0042)."""

    __tablename__ = "adoption_post_likes"

    adoption_post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("adoption_posts.id", ondelete="CASCADE"),
        nullable=False,
    )
    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )

    __table_args__ = (
        UniqueConstraint(
            "adoption_post_id", "user_id", name="uq_adoption_post_likes_adoption_post_id_user_id"
        ),
        Index("idx_adoption_post_likes_adoption_post_id", "adoption_post_id"),
        Index("idx_adoption_post_likes_user_id", "user_id"),
    )


class ForumTopicLike(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """A like on a row of ``forum_topics``; same shape and rules as ``likes`` (migration 0042)."""

    __tablename__ = "forum_topic_likes"

    forum_topic_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("forum_topics.id", ondelete="CASCADE"),
        nullable=False,
    )
    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )

    __table_args__ = (
        UniqueConstraint(
            "forum_topic_id", "user_id", name="uq_forum_topic_likes_forum_topic_id_user_id"
        ),
        Index("idx_forum_topic_likes_forum_topic_id", "forum_topic_id"),
        Index("idx_forum_topic_likes_user_id", "user_id"),
    )


class CommentLike(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """A like on a row of ``comments``; same shape and rules as ``likes`` (migration 0042)."""

    __tablename__ = "comment_likes"

    comment_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("comments.id", ondelete="CASCADE"),
        nullable=False,
    )
    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )

    __table_args__ = (
        UniqueConstraint("comment_id", "user_id", name="uq_comment_likes_comment_id_user_id"),
        Index("idx_comment_likes_comment_id", "comment_id"),
        Index("idx_comment_likes_user_id", "user_id"),
    )


class SavedPost(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """A cat post a user saved for later. Private to that user."""

    __tablename__ = "saved_posts"

    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("posts.id", ondelete="CASCADE"),
        nullable=False,
    )

    __table_args__ = (
        UniqueConstraint("user_id", "post_id", name="uq_saved_posts_user_id_post_id"),
        Index("idx_saved_posts_user_id_created_at", "user_id", "created_at", "id"),
        Index("idx_saved_posts_post_id", "post_id"),
    )


class UserBlock(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "user_blocks"

    blocker_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )
    blocked_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="CASCADE"),
        nullable=False,
    )

    __table_args__ = (
        UniqueConstraint("blocker_id", "blocked_id", name="uq_user_blocks_blocker_blocked"),
        CheckConstraint("blocker_id <> blocked_id", name="user_blocks_not_self"),
        Index("idx_user_blocks_blocker_id", "blocker_id"),
        Index("idx_user_blocks_blocked_id", "blocked_id"),
    )


class FriendRequest(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """A friend request (docs/FRIENDS.md). Answered and cancelled rows are kept, so cancelling and
    sending again still counts against the sender's request limits."""

    __tablename__ = "friend_requests"

    sender_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    recipient_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default=text("'pending'"))
    responded_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    __table_args__ = (
        CheckConstraint(
            "status IN ('pending', 'accepted', 'declined', 'cancelled')",
            name="friend_requests_status_valid",
        ),
        CheckConstraint("sender_id <> recipient_id", name="friend_requests_not_self"),
        Index(
            "uq_friend_requests_pending_pair",
            "sender_id",
            "recipient_id",
            unique=True,
            postgresql_where=text("status = 'pending'"),
        ),
        Index(
            "idx_friend_requests_recipient_pending",
            "recipient_id",
            text("created_at DESC"),
            postgresql_where=text("status = 'pending'"),
        ),
        Index("idx_friend_requests_sender_created", "sender_id", text("created_at DESC")),
    )


class Friendship(Base):
    """One row per pair of friends, stored once with the smaller user id first."""

    __tablename__ = "friendships"

    user_low_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    user_high_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=text("now()")
    )

    __table_args__ = (
        CheckConstraint("user_low_id < user_high_id", name="friendships_ordered_pair"),
        Index("idx_friendships_user_high_id", "user_high_id"),
    )


class Report(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "reports"

    reporter_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    target_type: Mapped[ReportTargetType] = mapped_column(report_target_type_enum, nullable=False)
    target_id: Mapped[UUID] = mapped_column(PGUUID(as_uuid=True), nullable=False)
    reason: Mapped[str | None] = mapped_column(Text, nullable=True)
    metadata_json: Mapped[dict[str, object] | None] = mapped_column(
        "metadata",
        JSONB,
        nullable=True,
    )
    status: Mapped[ReportStatus] = mapped_column(
        report_status_enum,
        nullable=False,
        server_default=text("'open'"),
    )
    handled_by: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    handled_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)

    reporter: Mapped["User | None"] = relationship(
        back_populates="reports_created",
        foreign_keys="Report.reporter_id",
    )
    handler: Mapped["User | None"] = relationship(
        back_populates="reports_handled",
        foreign_keys="Report.handled_by",
    )

    __table_args__ = (
        Index("idx_reports_status", "status"),
        Index("idx_reports_target", "target_type", "target_id"),
    )


class LeaderboardCache(UUIDPrimaryKeyMixin, Base):
    __tablename__ = "leaderboard_cache"

    leaderboard_type: Mapped[LeaderboardType] = mapped_column(leaderboard_type_enum, nullable=False)
    period: Mapped[str] = mapped_column(Text, nullable=False)
    data: Mapped[dict[str, object]] = mapped_column(JSONB, nullable=False)
    computed_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        server_default=text("now()"),
    )

    __table_args__ = (Index("idx_leaderboard_type_period", "leaderboard_type", "period"),)


class Place(UUIDPrimaryKeyMixin, TimestampMixin, Base):
    __tablename__ = "places"

    name: Mapped[str] = mapped_column(Text, nullable=False)
    category: Mapped[PlaceCategory] = mapped_column(place_category_enum, nullable=False)
    location: Mapped[object] = mapped_column(
        Geometry(geometry_type="POINT", srid=4326, spatial_index=False),
        nullable=False,
    )
    latitude: Mapped[float | None] = mapped_column(
        DOUBLE_PRECISION,
        Computed("ST_Y(location::geometry)", persisted=True),
    )
    longitude: Mapped[float | None] = mapped_column(
        DOUBLE_PRECISION,
        Computed("ST_X(location::geometry)", persisted=True),
    )
    address: Mapped[str | None] = mapped_column(Text, nullable=True)
    phone: Mapped[str | None] = mapped_column(Text, nullable=True)
    phone_2: Mapped[str | None] = mapped_column(Text, nullable=True)
    instagram: Mapped[str | None] = mapped_column(Text, nullable=True)
    telegram: Mapped[str | None] = mapped_column(Text, nullable=True)
    website: Mapped[str | None] = mapped_column(Text, nullable=True)
    opening_hours: Mapped[str | None] = mapped_column(Text, nullable=True)
    days_off: Mapped[str | None] = mapped_column(Text, nullable=True)
    description: Mapped[str | None] = mapped_column(Text, nullable=True)
    source: Mapped[PlaceSource] = mapped_column(
        place_source_enum,
        nullable=False,
        server_default=text("'manual'"),
    )
    source_id: Mapped[str | None] = mapped_column(Text, nullable=True)
    verified_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    is_active: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
        server_default=text("true"),
    )

    category_links: Mapped[list["PlaceCategoryLink"]] = relationship(
        back_populates="place",
        cascade="all, delete-orphan",
        passive_deletes=True,
    )

    __table_args__ = (
        Index("places_location_gist", "location", postgresql_using="gist"),
        Index("idx_places_category", "category"),
        Index("idx_places_source", "source", "source_id"),
        Index(
            "uq_places_source_source_id",
            "source",
            "source_id",
            unique=True,
            postgresql_where=text("source_id IS NOT NULL"),
        ),
    )


class PlaceCategoryLink(Base):
    __tablename__ = "place_category_links"

    place_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("places.id", ondelete="CASCADE"),
        primary_key=True,
        nullable=False,
    )
    category: Mapped[PlaceCategory] = mapped_column(
        place_category_enum,
        primary_key=True,
        nullable=False,
    )

    place: Mapped[Place] = relationship(back_populates="category_links")

    __table_args__ = (Index("idx_place_category_links_category", "category"),)


class LostPet(UUIDPrimaryKeyMixin, TimestampMixin, SoftDeleteMixin, Base):
    __tablename__ = "lost_pets"

    user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    pet_name: Mapped[str] = mapped_column(Text, nullable=False)
    owner_phone_number: Mapped[str] = mapped_column(Text, nullable=False)
    owner_telegram_username: Mapped[str | None] = mapped_column(Text, nullable=True)
    owner_phone_publication_consent: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=False,
        server_default=text("false"),
    )
    # Which contact-visibility wording the owner agreed to (null = the original "public" wording).
    contact_consent_version: Mapped[int | None] = mapped_column(SmallInteger, nullable=True)
    contact_consent_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    last_seen_location: Mapped[object] = mapped_column(
        Geometry(geometry_type="POINT", srid=4326, spatial_index=False),
        nullable=False,
    )
    last_seen_latitude: Mapped[float | None] = mapped_column(
        DOUBLE_PRECISION,
        Computed("ST_Y(last_seen_location::geometry)", persisted=True),
    )
    last_seen_longitude: Mapped[float | None] = mapped_column(
        DOUBLE_PRECISION,
        Computed("ST_X(last_seen_location::geometry)", persisted=True),
    )
    additional_info: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_resolved: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=False,
        server_default=text("false"),
    )
    is_public: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
        server_default=text("true"),
    )
    comment_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    view_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    # Global like count (likes table of this target), maintained with each like write.
    like_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )

    deleted_by_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )

    author: Mapped["User | None"] = relationship(back_populates="lost_pets", foreign_keys=[user_id])
    photos: Mapped[list["LostPetPhoto"]] = relationship(
        back_populates="lost_pet",
        cascade="all, delete-orphan",
        passive_deletes=True,
        order_by="LostPetPhoto.position",
    )
    comments: Mapped[list["Comment"]] = relationship(
        back_populates="lost_pet",
        passive_deletes=True,
    )

    __table_args__ = (
        CheckConstraint("comment_count >= 0", name="lost_pets_comment_count_non_negative"),
        CheckConstraint("view_count >= 0", name="lost_pets_view_count_non_negative"),
        CheckConstraint("like_count >= 0", name="lost_pets_like_count_non_negative"),
        Index("lost_pets_last_seen_location_gist", "last_seen_location", postgresql_using="gist"),
        Index(
            "idx_lost_pets_location_geography_knn",
            text("geography(last_seen_location)"),
            postgresql_using="gist",
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_lost_pets_created_at", "created_at"),
        Index(
            "idx_lost_pets_active_created_at",
            "created_at",
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_lost_pets_user_id", "user_id"),
        Index("idx_lost_pets_deleted_by_id", "deleted_by_id"),
    )


class LostPetContactEvent(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "lost_pet_contact_events"

    lost_pet_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("lost_pets.id", ondelete="CASCADE"), nullable=False
    )
    owner_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    contacting_user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )

    __table_args__ = (Index("idx_lost_pet_contacts_lost_pet_id", "lost_pet_id"),)


class ContactReveal(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """One user viewed one post's owner contact. Never stores the contact itself."""

    __tablename__ = "contact_reveals"

    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    post_kind: Mapped[str] = mapped_column(Text, nullable=False)
    post_id: Mapped[UUID] = mapped_column(PGUUID(as_uuid=True), nullable=False)
    owner_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    mode: Mapped[str] = mapped_column(Text, nullable=False)

    __table_args__ = (
        UniqueConstraint("user_id", "post_kind", "post_id", name="uq_contact_reveals_user_post"),
        CheckConstraint("post_kind IN ('lost_pet', 'adoption')", name="ck_contact_reveals_kind"),
        CheckConstraint("mode IN ('explicit', 'legacy_detail')", name="ck_contact_reveals_mode"),
        Index("idx_contact_reveals_user_created", "user_id", "created_at"),
    )


class PostView(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """One person opened one post. Signed-in viewers by account, guests by a keyed hash."""

    __tablename__ = "post_views"

    post_kind: Mapped[str] = mapped_column(Text, nullable=False)
    post_id: Mapped[UUID] = mapped_column(PGUUID(as_uuid=True), nullable=False)
    user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=True
    )
    guest_key: Mapped[str | None] = mapped_column(Text, nullable=True)

    __table_args__ = (
        UniqueConstraint("post_kind", "post_id", "user_id", name="uq_post_views_user"),
        UniqueConstraint("post_kind", "post_id", "guest_key", name="uq_post_views_guest"),
        CheckConstraint("post_kind IN ('post', 'lost_pet', 'adoption')", name="ck_post_views_kind"),
        CheckConstraint(
            "(user_id IS NULL) <> (guest_key IS NULL)", name="ck_post_views_one_viewer"
        ),
        Index("idx_post_views_user", "user_id"),
    )


class LostPetFollowUp(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "lost_pet_follow_ups"

    lost_pet_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("lost_pets.id", ondelete="CASCADE"), nullable=False
    )
    owner_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    due_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    answer_yes: Mapped[bool | None] = mapped_column(Boolean)

    __table_args__ = (
        Index(
            "uq_lost_pet_follow_ups_pending",
            "lost_pet_id",
            unique=True,
            postgresql_where=text("completed_at IS NULL"),
        ),
        Index("idx_lost_pet_follow_ups_owner_due", "owner_id", "due_at"),
        CheckConstraint(
            "(completed_at IS NULL AND answer_yes IS NULL) OR "
            "(completed_at IS NOT NULL AND answer_yes IS NOT NULL)",
            name="lost_pet_follow_ups_answer_state",
        ),
    )


class LostPetPhoto(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "lost_pet_photos"

    lost_pet_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("lost_pets.id", ondelete="CASCADE"),
        nullable=False,
    )
    photo_url: Mapped[str] = mapped_column(Text, nullable=False)
    thumb_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    position: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )

    lost_pet: Mapped["LostPet"] = relationship(back_populates="photos")

    __table_args__ = (
        CheckConstraint("position >= 0", name="lost_pet_photo_position_non_negative"),
        Index("idx_lost_pet_photos_lost_pet_id_position", "lost_pet_id", "position"),
    )


class AdoptionPost(UUIDPrimaryKeyMixin, TimestampMixin, SoftDeleteMixin, Base):
    __tablename__ = "adoption_posts"

    user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    pet_name: Mapped[str] = mapped_column(Text, nullable=False)
    owner_phone_number: Mapped[str] = mapped_column(Text, nullable=False)
    owner_telegram_username: Mapped[str | None] = mapped_column(Text, nullable=True)
    owner_phone_publication_consent: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=False,
        server_default=text("false"),
    )
    # Which contact-visibility wording the owner agreed to (null = the original "public" wording).
    contact_consent_version: Mapped[int | None] = mapped_column(SmallInteger, nullable=True)
    contact_consent_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    additional_info: Mapped[str | None] = mapped_column(Text, nullable=True)
    is_resolved: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    is_public: Mapped[bool] = mapped_column(
        Boolean,
        nullable=False,
        default=True,
        server_default=text("true"),
    )
    comment_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    view_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    # Global like count (likes table of this target), maintained with each like write.
    like_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )

    deleted_by_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )

    author: Mapped["User | None"] = relationship(
        back_populates="adoption_posts", foreign_keys=[user_id]
    )
    photos: Mapped[list["AdoptionPostPhoto"]] = relationship(
        back_populates="adoption_post",
        cascade="all, delete-orphan",
        passive_deletes=True,
        order_by="AdoptionPostPhoto.position",
    )
    comments: Mapped[list["Comment"]] = relationship(
        back_populates="adoption_post",
        passive_deletes=True,
    )

    __table_args__ = (
        CheckConstraint("comment_count >= 0", name="adoption_posts_comment_count_non_negative"),
        CheckConstraint("view_count >= 0", name="adoption_posts_view_count_non_negative"),
        CheckConstraint("like_count >= 0", name="adoption_posts_like_count_non_negative"),
        Index("idx_adoption_posts_created_at", "created_at"),
        Index(
            "idx_adoption_posts_active_created_at",
            "created_at",
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_adoption_posts_user_id", "user_id"),
        Index("idx_adoption_posts_deleted_by_id", "deleted_by_id"),
    )


class AdoptionContactEvent(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "adoption_contact_events"

    adoption_post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("adoption_posts.id", ondelete="CASCADE"), nullable=False
    )
    owner_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    contacting_user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )

    __table_args__ = (Index("idx_adoption_contacts_post_id", "adoption_post_id"),)


class AdoptionFollowUp(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "adoption_follow_ups"

    adoption_post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("adoption_posts.id", ondelete="CASCADE"), nullable=False
    )
    owner_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    due_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), nullable=False)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    answer_yes: Mapped[bool | None] = mapped_column(Boolean)

    __table_args__ = (
        Index(
            "uq_adoption_follow_ups_pending",
            "adoption_post_id",
            unique=True,
            postgresql_where=text("completed_at IS NULL"),
        ),
        Index("idx_adoption_follow_ups_owner_due", "owner_id", "due_at"),
        CheckConstraint(
            "(completed_at IS NULL AND answer_yes IS NULL) OR "
            "(completed_at IS NOT NULL AND answer_yes IS NOT NULL)",
            name="adoption_follow_ups_answer_state",
        ),
    )


class AdoptionPostPhoto(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "adoption_post_photos"

    adoption_post_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("adoption_posts.id", ondelete="CASCADE"),
        nullable=False,
    )
    photo_url: Mapped[str] = mapped_column(Text, nullable=False)
    thumb_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    position: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )

    adoption_post: Mapped["AdoptionPost"] = relationship(back_populates="photos")

    __table_args__ = (
        CheckConstraint("position >= 0", name="adoption_post_photo_position_non_negative"),
        Index(
            "idx_adoption_post_photos_post_id_position",
            "adoption_post_id",
            "position",
        ),
    )


class NotificationPreference(Base):
    __tablename__ = "notification_preferences"

    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    push_comments: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    push_replies: Mapped[bool] = mapped_column(Boolean, nullable=False, server_default=text("true"))
    push_followups: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    nearby_enabled: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("false")
    )
    inactivity_enabled: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    # In-app and push notices about friends' new publications (migration 0043).
    friend_posts_enabled: Mapped[bool] = mapped_column(
        Boolean, nullable=False, server_default=text("true")
    )
    alert_location: Mapped[object | None] = mapped_column(
        Geometry(geometry_type="POINT", srid=4326, spatial_index=False), nullable=True
    )
    last_inactivity_cycle_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )

    __table_args__ = (
        CheckConstraint(
            "NOT nearby_enabled OR alert_location IS NOT NULL",
            name="notification_preferences_nearby_requires_location",
        ),
        Index(
            "idx_notification_preferences_alert_geography",
            text("(alert_location::geography)"),
            postgresql_using="gist",
            postgresql_where=text("nearby_enabled = true"),
        ),
    )


class Notification(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "notifications"

    recipient_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    actor_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    kind: Mapped[str] = mapped_column(Text, nullable=False)
    target_kind: Mapped[str] = mapped_column(Text, nullable=False)
    target_id: Mapped[UUID] = mapped_column(PGUUID(as_uuid=True), nullable=False)
    comment_id: Mapped[UUID | None] = mapped_column(PGUUID(as_uuid=True), nullable=True)
    event_key: Mapped[str] = mapped_column(Text, nullable=False, unique=True)
    read_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    # The category a moderator chose for a removal (QA P9, migration 0041); null otherwise.
    removal_reason: Mapped[str | None] = mapped_column(Text, nullable=True)

    __table_args__ = (
        CheckConstraint(
            "kind IN ('comment', 'reply', 'nearby_lost_pet', 'publication_removed', "
            "'friend_request', 'friend_accepted', 'friend_post')",
            name="notifications_kind_valid",
        ),
        CheckConstraint(
            "removal_reason IS NULL OR (kind = 'publication_removed' AND removal_reason IN "
            "('child_safety', 'inappropriate', 'harassment', 'spam', 'other'))",
            name="notifications_removal_reason_valid",
        ),
        CheckConstraint(
            "target_kind IN ('post', 'lost_pet', 'adoption_post', 'forum_topic', 'user')",
            name="notifications_target_kind_valid",
        ),
        Index(
            "idx_notifications_recipient_page",
            "recipient_id",
            text("created_at DESC"),
            text("id DESC"),
        ),
        Index(
            "idx_notifications_recipient_unread",
            "recipient_id",
            postgresql_where=text("read_at IS NULL"),
        ),
    )


class NotificationDevice(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "notification_devices"

    user_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    platform: Mapped[str] = mapped_column(Text, nullable=False)
    token_hash: Mapped[str] = mapped_column(Text, nullable=False, unique=True)
    token_encrypted: Mapped[str] = mapped_column(Text, nullable=False)
    last_seen_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=text("now()")
    )

    __table_args__ = (
        CheckConstraint("platform = 'android'", name="notification_devices_platform_valid"),
        Index("idx_notification_devices_user", "user_id"),
    )


class NotificationPushJob(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "notification_push_jobs"

    recipient_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    device_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("notification_devices.id", ondelete="CASCADE"),
        nullable=False,
    )
    notification_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True), ForeignKey("notifications.id", ondelete="CASCADE"), nullable=True
    )
    event_key: Mapped[str] = mapped_column(Text, nullable=False)
    kind: Mapped[str] = mapped_column(Text, nullable=False)
    target_kind: Mapped[str | None] = mapped_column(Text, nullable=True)
    target_id: Mapped[UUID | None] = mapped_column(PGUUID(as_uuid=True), nullable=True)
    activity_cycle_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default=text("'pending'"))
    attempts: Mapped[int] = mapped_column(Integer, nullable=False, server_default=text("0"))
    next_attempt_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=text("now()")
    )
    lease_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    sent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_error_code: Mapped[str | None] = mapped_column(Text, nullable=True)

    __table_args__ = (
        UniqueConstraint("event_key", "device_id", name="uq_notification_push_event_device"),
        CheckConstraint(
            "status IN ('pending', 'sending', 'sent', 'failed', 'cancelled')",
            name="notification_push_jobs_status_valid",
        ),
        CheckConstraint("attempts >= 0", name="notification_push_jobs_attempts_valid"),
        Index(
            "idx_notification_push_jobs_due",
            "next_attempt_at",
            postgresql_where=text("status IN ('pending', 'sending')"),
        ),
        Index("idx_notification_push_jobs_recipient", "recipient_id"),
    )


class Feedback(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """Product feedback from a signed-in user.

    The author link is nullable (SET NULL) so feedback survives account
    deletion. Category is text plus a CHECK so a new category needs no enum
    migration.
    """

    __tablename__ = "feedback"

    user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    category: Mapped[str] = mapped_column(Text, nullable=False)
    message: Mapped[str] = mapped_column(Text, nullable=False)
    platform: Mapped[str | None] = mapped_column(Text, nullable=True)
    app_version: Mapped[str | None] = mapped_column(Text, nullable=True)

    __table_args__ = (
        CheckConstraint(
            "category IN ('bug', 'suggestion', 'other')",
            name="feedback_category_valid",
        ),
        CheckConstraint(
            "char_length(message) BETWEEN 10 AND 2000",
            name="feedback_message_length",
        ),
        Index("idx_feedback_user_created", "user_id", "created_at"),
    )


class MediaDeletionJob(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """One R2 object to delete after its database rows were removed (ADR-0025).

    Written in the same transaction as the deletion that made the object unreferenced, then
    deleted by the notification worker with retries. Holds the storage key only.
    """

    __tablename__ = "media_deletion_jobs"

    object_key: Mapped[str] = mapped_column(Text, nullable=False)
    reason: Mapped[str] = mapped_column(Text, nullable=False)
    # delete: remove from the public bucket (account deletion). trash: move to the private trash
    # bucket and purge the CDN (SEC-04), which turns the job into purge_trash 7 days later.
    action: Mapped[str] = mapped_column(Text, nullable=False, server_default=text("'delete'"))
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default=text("'pending'"))
    attempts: Mapped[int] = mapped_column(Integer, nullable=False, server_default=text("0"))
    next_attempt_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=text("now()")
    )
    lease_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_error_code: Mapped[str | None] = mapped_column(Text, nullable=True)

    __table_args__ = (
        UniqueConstraint("object_key", name="uq_media_deletion_jobs_object_key"),
        CheckConstraint(
            "status IN ('pending', 'deleting', 'done', 'failed')",
            name="media_deletion_jobs_status_valid",
        ),
        CheckConstraint("attempts >= 0", name="media_deletion_jobs_attempts_valid"),
        CheckConstraint(
            "action IN ('delete', 'trash', 'purge_trash')",
            name="media_deletion_jobs_action_valid",
        ),
        Index(
            "idx_media_deletion_jobs_due",
            "next_attempt_at",
            postgresql_where=text("status IN ('pending', 'deleting')"),
        ),
    )


class AnalyticsDeletionJob(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    """Delete a deleted account's PostHog person and events (PRIV-01).

    Written by account deletion in its own transaction; the notification worker calls the
    PostHog API with retries. Holds only the pseudonymous distinct id (the account id).
    """

    __tablename__ = "analytics_deletion_jobs"

    distinct_id: Mapped[str] = mapped_column(Text, nullable=False)
    status: Mapped[str] = mapped_column(Text, nullable=False, server_default=text("'pending'"))
    attempts: Mapped[int] = mapped_column(Integer, nullable=False, server_default=text("0"))
    next_attempt_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=text("now()")
    )
    lease_until: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    completed_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    last_error_code: Mapped[str | None] = mapped_column(Text, nullable=True)

    __table_args__ = (
        UniqueConstraint("distinct_id", name="uq_analytics_deletion_jobs_distinct_id"),
        CheckConstraint(
            "status IN ('pending', 'deleting', 'done', 'failed')",
            name="analytics_deletion_jobs_status_valid",
        ),
        CheckConstraint("attempts >= 0", name="analytics_deletion_jobs_attempts_valid"),
        Index(
            "idx_analytics_deletion_jobs_due",
            "next_attempt_at",
            postgresql_where=text("status IN ('pending', 'deleting')"),
        ),
    )


FORUM_CATEGORY_CHECK = "category IN (" + ", ".join(f"'{c.value}'" for c in ForumCategory) + ")"
FORUM_TITLE_MAX_LENGTH = 120
FORUM_BODY_MAX_LENGTH = 5000


class ForumTopic(UUIDPrimaryKeyMixin, TimestampMixin, SoftDeleteMixin, Base):
    """A Forum topic (ADR-0026). Its replies are rows of ``comments`` with ``forum_topic_id``."""

    __tablename__ = "forum_topics"

    user_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )
    category: Mapped[str] = mapped_column(Text, nullable=False)
    title: Mapped[str] = mapped_column(Text, nullable=False)
    body: Mapped[str] = mapped_column(Text, nullable=False)
    is_pinned: Mapped[bool] = mapped_column(
        Boolean, nullable=False, default=False, server_default=text("false")
    )
    pinned_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    # Global count of non-deleted replies; API responses use the viewer-specific count instead.
    reply_count: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default=text("0")
    )
    # Global like count (likes table of this target), maintained with each like write.
    like_count: Mapped[int] = mapped_column(
        Integer,
        nullable=False,
        default=0,
        server_default=text("0"),
    )
    last_activity_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=text("now()")
    )
    edited_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    deleted_by_id: Mapped[UUID | None] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("users.id", ondelete="SET NULL"),
        nullable=True,
    )

    author: Mapped["User | None"] = relationship(
        back_populates="forum_topics", foreign_keys=[user_id]
    )
    photos: Mapped[list["ForumTopicPhoto"]] = relationship(
        back_populates="topic",
        cascade="all, delete-orphan",
        passive_deletes=True,
        order_by="ForumTopicPhoto.position",
    )
    comments: Mapped[list["Comment"]] = relationship(
        back_populates="forum_topic",
        passive_deletes=True,
    )

    __table_args__ = (
        CheckConstraint(FORUM_CATEGORY_CHECK, name="forum_topics_category_valid"),
        CheckConstraint(
            f"char_length(title) BETWEEN 1 AND {FORUM_TITLE_MAX_LENGTH}",
            name="forum_topics_title_length",
        ),
        CheckConstraint(
            f"char_length(body) BETWEEN 1 AND {FORUM_BODY_MAX_LENGTH}",
            name="forum_topics_body_length",
        ),
        CheckConstraint("reply_count >= 0", name="forum_topics_reply_count_non_negative"),
        CheckConstraint("like_count >= 0", name="forum_topics_like_count_non_negative"),
        Index(
            "idx_forum_topics_list",
            text("is_pinned DESC"),
            text("last_activity_at DESC"),
            text("id DESC"),
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index(
            "idx_forum_topics_category_list",
            "category",
            text("is_pinned DESC"),
            text("last_activity_at DESC"),
            text("id DESC"),
            postgresql_where=text("deleted_at IS NULL"),
        ),
        Index("idx_forum_topics_user_id_created_at", "user_id", "created_at"),
        Index("idx_forum_topics_deleted_by_id", "deleted_by_id"),
    )


class ForumTopicPhoto(UUIDPrimaryKeyMixin, CreatedAtMixin, Base):
    __tablename__ = "forum_topic_photos"

    topic_id: Mapped[UUID] = mapped_column(
        PGUUID(as_uuid=True),
        ForeignKey("forum_topics.id", ondelete="CASCADE"),
        nullable=False,
    )
    photo_url: Mapped[str] = mapped_column(Text, nullable=False)
    thumb_url: Mapped[str | None] = mapped_column(Text, nullable=True)
    position: Mapped[int] = mapped_column(
        Integer, nullable=False, default=0, server_default=text("0")
    )

    topic: Mapped["ForumTopic"] = relationship(back_populates="photos")

    __table_args__ = (
        CheckConstraint("position >= 0", name="forum_topic_photo_position_non_negative"),
        Index("idx_forum_topic_photos_topic_id_position", "topic_id", "position"),
    )
