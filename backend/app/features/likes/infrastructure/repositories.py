from __future__ import annotations

from typing import Any
from uuid import UUID

from sqlalchemy import and_, delete, func, literal, or_, select, true, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.orm import Session

from app.features.cats.domain.models import CatStatus, GeoPoint
from app.features.likes.domain.repositories import LikeRepository
from app.features.posts.domain.models import PostAuthorSummary, PostCatSummary, PostDetailRecord
from app.infrastructure.db.enums import PostKind
from app.infrastructure.db.models import schema
from app.infrastructure.repositories.blocking import exclude_blocked

# Like target -> (like model, its target FK column name, target model). Cat posts use ``likes``
# and the post-specific methods below; the other targets share the generic methods.
LIKE_TARGETS: dict[str, tuple[Any, str, Any]] = {
    "lost_pet": (schema.LostPetLike, "lost_pet_id", schema.LostPet),
    "adoption_post": (schema.AdoptionPostLike, "adoption_post_id", schema.AdoptionPost),
    "forum_topic": (schema.ForumTopicLike, "forum_topic_id", schema.ForumTopic),
    "comment": (schema.CommentLike, "comment_id", schema.Comment),
}


class SqlAlchemyLikeRepository(LikeRepository):
    def __init__(self, session: Session) -> None:
        self.session = session

    def lock_visible_post(
        self,
        post_id: UUID,
        *,
        viewer_user_id: UUID | None,
        respect_blocks: bool = False,
    ) -> PostDetailRecord | None:
        statement = self._post_statement(
            viewer_user_id=viewer_user_id,
            include_deleted=False,
        ).where(schema.Post.id == post_id)
        if respect_blocks:
            statement = exclude_blocked(statement, viewer_user_id, schema.Post.user_id)
        row = self.session.execute(statement.with_for_update(of=schema.Post)).mappings().first()
        if row is None:
            return None
        return self._row_to_post_detail(row)

    def create_like(self, post_id: UUID, user_id: UUID) -> bool:
        stmt = (
            pg_insert(schema.Like)
            .values(post_id=post_id, user_id=user_id)
            .on_conflict_do_nothing(index_elements=[schema.Like.post_id, schema.Like.user_id])
            .returning(schema.Like.id)
        )
        row = self.session.execute(stmt).first()
        return row is not None

    def delete_like(self, post_id: UUID, user_id: UUID) -> bool:
        result = self.session.execute(
            delete(schema.Like).where(
                schema.Like.post_id == post_id,
                schema.Like.user_id == user_id,
            )
        )
        return bool(getattr(result, "rowcount", 0))

    def increment_post_like_count(self, post_id: UUID) -> None:
        self.session.execute(
            update(schema.Post)
            .where(schema.Post.id == post_id)
            .values(like_count=schema.Post.like_count + 1)
        )

    def decrement_post_like_count(self, post_id: UUID) -> None:
        self.session.execute(
            update(schema.Post)
            .where(schema.Post.id == post_id)
            .values(like_count=func.greatest(schema.Post.like_count - 1, 0))
        )

    # ---- lost-pet posts, adoption posts, Forum topics and comments ---------------------------

    def lock_visible_target(
        self,
        target: str,
        target_id: UUID,
        *,
        viewer_user_id: UUID,
        viewer_is_moderator: bool,
        respect_blocks: bool,
    ) -> str | None:
        """Lock a target the viewer may see (``FOR UPDATE`` of the target row only).

        Same rules as the target's read path: lost-pet and adoption posts public and not deleted
        (resolved ones stay readable by id), Forum topics not deleted, comments not deleted and on
        a visible publication. With ``respect_blocks`` the authors involved must not be suspended
        or have a block with the viewer (docs/BLOCKING.md); unlike passes ``False`` so old likes
        can always be retracted.

        Returns ``None`` when the target is not visible, otherwise the publication kind: the
        target itself, or for a comment the kind of publication it belongs to (analytics).
        """
        _, _, model = LIKE_TARGETS[target]
        if target == "comment":
            statement = select(
                model.id,
                model.post_id,
                model.lost_pet_id,
                model.adoption_post_id,
                model.forum_topic_id,
            ).where(
                self._comment_publication_visible(
                    viewer_user_id=viewer_user_id,
                    viewer_is_moderator=viewer_is_moderator,
                    respect_blocks=respect_blocks,
                )
            )
        else:
            statement = select(model.id)
        statement = statement.where(model.id == target_id, model.deleted_at.is_(None))
        if target in ("lost_pet", "adoption_post"):
            statement = statement.where(model.is_public.is_(True))
        if respect_blocks:
            statement = exclude_blocked(statement, viewer_user_id, model.user_id)
        row = self.session.execute(statement.with_for_update(of=model)).first()
        if row is None:
            return None
        if target != "comment":
            return target
        if row.post_id is not None:
            return "post"
        if row.lost_pet_id is not None:
            return "lost_pet"
        if row.adoption_post_id is not None:
            return "adoption_post"
        return "forum_topic"

    def create_target_like(self, target: str, target_id: UUID, user_id: UUID) -> bool:
        like_model, fk, _ = LIKE_TARGETS[target]
        fk_column = getattr(like_model, fk)
        stmt = (
            pg_insert(like_model)
            .values({fk: target_id, "user_id": user_id})
            .on_conflict_do_nothing(index_elements=[fk_column, like_model.user_id])
            .returning(like_model.id)
        )
        return self.session.execute(stmt).first() is not None

    def delete_target_like(self, target: str, target_id: UUID, user_id: UUID) -> bool:
        like_model, fk, _ = LIKE_TARGETS[target]
        result = self.session.execute(
            delete(like_model).where(
                getattr(like_model, fk) == target_id, like_model.user_id == user_id
            )
        )
        return bool(getattr(result, "rowcount", 0))

    def increment_target_like_count(self, target: str, target_id: UUID) -> int:
        _, _, model = LIKE_TARGETS[target]
        return int(
            self.session.execute(
                update(model)
                .where(model.id == target_id)
                .values(like_count=model.like_count + 1)
                .returning(model.like_count)
            ).scalar_one()
        )

    def decrement_target_like_count(self, target: str, target_id: UUID) -> None:
        _, _, model = LIKE_TARGETS[target]
        self.session.execute(
            update(model)
            .where(model.id == target_id)
            .values(like_count=func.greatest(model.like_count - 1, 0))
        )

    @staticmethod
    def _comment_publication_visible(
        *, viewer_user_id: UUID, viewer_is_moderator: bool, respect_blocks: bool
    ):
        """SQL predicate on the outer ``comments`` row: its publication is visible to the viewer.

        The rules of each publication's comment list: a cat post must not be deleted and be
        public with a visible cat unless the viewer is its author or a moderator; lost-pet and
        adoption posts public and not deleted; Forum topics not deleted. With ``respect_blocks``
        the publication's author must not be suspended or blocked either way.
        """
        comment = schema.Comment

        def visible(statement, author_column):
            if respect_blocks:
                statement = exclude_blocked(statement, viewer_user_id, author_column)
            return statement.exists()

        post_access = (
            true()
            if viewer_is_moderator
            else or_(
                schema.Post.user_id == viewer_user_id,
                and_(
                    schema.Post.is_public.is_(True),
                    schema.Cat.deleted_at.is_(None),
                    schema.Cat.is_active.is_(True),
                    schema.Cat.merged_into.is_(None),
                ),
            )
        )
        post_visible = visible(
            select(1)
            .select_from(schema.Post)
            .join(schema.Cat, schema.Post.cat_id == schema.Cat.id)
            .where(
                schema.Post.id == comment.post_id,
                schema.Post.deleted_at.is_(None),
                post_access,
            ),
            schema.Post.user_id,
        )
        lost_pet_visible = visible(
            select(1).where(
                schema.LostPet.id == comment.lost_pet_id,
                schema.LostPet.deleted_at.is_(None),
                schema.LostPet.is_public.is_(True),
            ),
            schema.LostPet.user_id,
        )
        adoption_visible = visible(
            select(1).where(
                schema.AdoptionPost.id == comment.adoption_post_id,
                schema.AdoptionPost.deleted_at.is_(None),
                schema.AdoptionPost.is_public.is_(True),
            ),
            schema.AdoptionPost.user_id,
        )
        topic_visible = visible(
            select(1).where(
                schema.ForumTopic.id == comment.forum_topic_id,
                schema.ForumTopic.deleted_at.is_(None),
            ),
            schema.ForumTopic.user_id,
        )
        return or_(
            and_(comment.post_id.is_not(None), post_visible),
            and_(comment.lost_pet_id.is_not(None), lost_pet_visible),
            and_(comment.adoption_post_id.is_not(None), adoption_visible),
            and_(comment.forum_topic_id.is_not(None), topic_visible),
        )

    def _post_statement(self, *, viewer_user_id: UUID | None, include_deleted: bool):
        liked_by_me = literal(False)
        statement = (
            select(
                schema.Post.id.label("post_id"),
                schema.Post.cat_id.label("post_cat_id"),
                schema.Post.user_id.label("post_user_id"),
                schema.Post.photo_url.label("photo_url"),
                schema.Post.thumb_url.label("thumb_url"),
                schema.Post.description.label("description"),
                schema.Post.kind.label("post_kind"),
                schema.Post.status.label("post_status"),
                schema.Post.is_public.label("is_public"),
                schema.Post.like_count.label("like_count"),
                schema.Post.comment_count.label("comment_count"),
                schema.Post.created_at.label("created_at"),
                schema.Post.updated_at.label("updated_at"),
                schema.Post.deleted_at.label("deleted_at"),
                func.ST_Y(schema.Post.location).label("latitude"),
                func.ST_X(schema.Post.location).label("longitude"),
                schema.Cat.id.label("cat_id"),
                schema.Cat.name.label("cat_name"),
                schema.Cat.cover_photo_url.label("cat_cover_photo_url"),
                schema.Cat.status.label("cat_status"),
                schema.Cat.is_active.label("cat_is_active"),
                schema.Cat.merged_into.label("cat_merged_into"),
                schema.Cat.deleted_at.label("cat_deleted_at"),
                schema.User.id.label("author_id"),
                schema.User.name.label("author_name"),
                schema.User.avatar_url.label("author_avatar_url"),
                liked_by_me.label("is_liked_by_me"),
            )
            .select_from(schema.Post)
            .join(schema.Cat, schema.Post.cat_id == schema.Cat.id)
            .outerjoin(schema.User, schema.Post.user_id == schema.User.id)
        )
        if not include_deleted:
            statement = statement.where(schema.Post.deleted_at.is_(None))
        return statement

    def _row_to_post_detail(self, row: Any) -> PostDetailRecord:
        post_status = row["post_status"]
        cat_status = row["cat_status"]
        author_id = row["author_id"]
        latitude = row["latitude"]
        longitude = row["longitude"]
        return PostDetailRecord(
            id=row["post_id"],
            cat_id=row["post_cat_id"],
            user_id=row["post_user_id"],
            photo_url=row["photo_url"],
            thumb_url=row["thumb_url"],
            photo_urls=[row["photo_url"]],
            description=row["description"],
            kind=PostKind(row["post_kind"]),
            location=(
                GeoPoint(
                    latitude=float(latitude),
                    longitude=float(longitude),
                )
                if latitude is not None and longitude is not None
                else None
            ),
            status=CatStatus(post_status) if post_status is not None else None,
            is_public=bool(row["is_public"]),
            like_count=int(row["like_count"] or 0),
            comment_count=int(row["comment_count"] or 0),
            created_at=row["created_at"],
            updated_at=row["updated_at"],
            deleted_at=row["deleted_at"],
            author=(
                PostAuthorSummary(
                    id=author_id,
                    name=row["author_name"],
                    avatar_url=row["author_avatar_url"],
                )
                if author_id is not None
                else None
            ),
            cat=PostCatSummary(
                id=row["cat_id"],
                name=row["cat_name"],
                cover_photo_url=row["cat_cover_photo_url"],
                status=CatStatus(cat_status),
                is_active=bool(row["cat_is_active"]),
                merged_into=row["cat_merged_into"],
                deleted_at=row["cat_deleted_at"],
            ),
            is_liked_by_me=False,
        )
