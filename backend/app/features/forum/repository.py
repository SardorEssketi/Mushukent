from __future__ import annotations

import base64
import json
from datetime import datetime
from typing import Any
from uuid import UUID

from sqlalchemy import exists, func, select, tuple_
from sqlalchemy.orm import Session

from app.features.forum.schemas import (
    FORUM_PREVIEW_LENGTH,
    ForumTopicPhoto,
    ForumTopicPhotoDraft,
)
from app.features.posts.application.schemas import PostAuthor
from app.infrastructure.db.models import schema
from app.infrastructure.repositories.blocking import exclude_blocked
from app.infrastructure.repositories.comment_visibility import visible_comment_count
from app.infrastructure.repositories.like_state import liked_by_viewer

Topic = schema.ForumTopic


class SqlAlchemyForumRepository:
    def __init__(self, session: Session) -> None:
        self.session = session

    # --- reads -------------------------------------------------------------------------------

    def _statement(self, viewer_user_id: UUID | None, *, full_body: bool):
        first_thumb = (
            select(
                func.coalesce(schema.ForumTopicPhoto.thumb_url, schema.ForumTopicPhoto.photo_url)
            )
            .where(schema.ForumTopicPhoto.topic_id == Topic.id)
            .order_by(schema.ForumTopicPhoto.position)
            .limit(1)
            .correlate(Topic)
            .scalar_subquery()
        )
        photo_count = (
            select(func.count(schema.ForumTopicPhoto.id))
            .where(schema.ForumTopicPhoto.topic_id == Topic.id)
            .correlate(Topic)
            .scalar_subquery()
        )
        columns = [
            Topic.id,
            Topic.user_id,
            Topic.category,
            Topic.title,
            func.left(Topic.body, FORUM_PREVIEW_LENGTH).label("preview"),
            Topic.is_pinned,
            Topic.last_activity_at,
            Topic.created_at,
            Topic.edited_at,
            Topic.deleted_at,
            schema.User.name.label("author_name"),
            schema.User.avatar_url.label("author_avatar_url"),
            first_thumb.label("thumb_url"),
            photo_count.label("photo_count"),
            visible_comment_count(schema.Comment.forum_topic_id, Topic.id, viewer_user_id).label(
                "reply_count"
            ),
            Topic.like_count,
            liked_by_viewer(
                schema.ForumTopicLike.forum_topic_id,
                schema.ForumTopicLike.user_id,
                Topic.id,
                viewer_user_id,
            ).label("is_liked_by_me"),
        ]
        if full_body:
            columns.append(Topic.body)
        return (
            select(*columns)
            .select_from(Topic)
            .outerjoin(schema.User, Topic.user_id == schema.User.id)
        )

    def get_visible(self, topic_id: UUID, viewer_user_id: UUID | None) -> dict[str, Any] | None:
        """A non-deleted topic the viewer may see (no block with its author), with its photos."""
        statement = self._statement(viewer_user_id, full_body=True).where(
            Topic.id == topic_id, Topic.deleted_at.is_(None)
        )
        statement = exclude_blocked(statement, viewer_user_id, Topic.user_id)
        row = self.session.execute(statement).mappings().first()
        if row is None:
            return None
        result = dict(row)
        result["photos"] = self.photos(topic_id)
        return result

    def photos(self, topic_id: UUID) -> list[ForumTopicPhoto]:
        rows = self.session.execute(
            select(schema.ForumTopicPhoto.photo_url, schema.ForumTopicPhoto.thumb_url)
            .where(schema.ForumTopicPhoto.topic_id == topic_id)
            .order_by(schema.ForumTopicPhoto.position)
        ).all()
        return [ForumTopicPhoto(photo_url=row[0], thumb_url=row[1]) for row in rows]

    def list_page(
        self,
        *,
        viewer_user_id: UUID | None,
        category: str | None,
        limit: int,
        cursor: str | None,
        author_id: UUID | None = None,
        unanswered: bool = False,
    ) -> tuple[list[dict[str, Any]], str | None]:
        """Pinned topics first, then by last activity (newest first), then id.

        ``author_id`` keeps one author's topics (the author's own list): blocks do not hide them.
        ``unanswered`` (UX-07) keeps topics without a live reply from anyone but their author,
        pinned ones excluded, newest first by creation; its cursor has its own format.
        """
        if unanswered:
            return self._unanswered_page(
                viewer_user_id=viewer_user_id, category=category, limit=limit, cursor=cursor
            )
        statement = self._statement(viewer_user_id, full_body=False).where(
            Topic.deleted_at.is_(None)
        )
        if category is not None:
            statement = statement.where(Topic.category == category)
        if author_id is not None:
            statement = statement.where(Topic.user_id == author_id)
        else:
            statement = exclude_blocked(statement, viewer_user_id, Topic.user_id)
        if cursor is not None:
            pinned, last_activity_at, topic_id = _decode_cursor(cursor)
            statement = statement.where(
                tuple_(Topic.is_pinned, Topic.last_activity_at, Topic.id)
                < tuple_(pinned, last_activity_at, topic_id)
            )
        statement = statement.order_by(
            Topic.is_pinned.desc(), Topic.last_activity_at.desc(), Topic.id.desc()
        ).limit(limit + 1)
        rows = [dict(row) for row in self.session.execute(statement).mappings().all()]
        next_cursor = None
        if len(rows) > limit:
            last = rows[limit - 1]
            next_cursor = _encode_cursor(last["is_pinned"], last["last_activity_at"], last["id"])
        return rows[:limit], next_cursor

    def _unanswered_page(
        self,
        *,
        viewer_user_id: UUID | None,
        category: str | None,
        limit: int,
        cursor: str | None,
    ) -> tuple[list[dict[str, Any]], str | None]:
        answered = exists().where(
            schema.Comment.forum_topic_id == Topic.id,
            schema.Comment.deleted_at.is_(None),
            schema.Comment.user_id.is_distinct_from(Topic.user_id),
        )
        statement = self._statement(viewer_user_id, full_body=False).where(
            Topic.deleted_at.is_(None), Topic.is_pinned.is_(False), ~answered
        )
        if category is not None:
            statement = statement.where(Topic.category == category)
        statement = exclude_blocked(statement, viewer_user_id, Topic.user_id)
        if cursor is not None:
            created_at, topic_id = _decode_unanswered_cursor(cursor)
            statement = statement.where(
                tuple_(Topic.created_at, Topic.id) < tuple_(created_at, topic_id)
            )
        statement = statement.order_by(Topic.created_at.desc(), Topic.id.desc()).limit(limit + 1)
        rows = [dict(row) for row in self.session.execute(statement).mappings().all()]
        next_cursor = None
        if len(rows) > limit:
            last = rows[limit - 1]
            next_cursor = _encode_unanswered_cursor(last["created_at"], last["id"])
        return rows[:limit], next_cursor

    def get_for_update(self, topic_id: UUID, *, include_deleted: bool = False):
        statement = select(Topic).where(Topic.id == topic_id).with_for_update(of=Topic)
        if not include_deleted:
            statement = statement.where(Topic.deleted_at.is_(None))
        return self.session.scalars(statement).first()

    def count_created_since(self, user_id: UUID, since: datetime) -> tuple[int, datetime | None]:
        """Topics the account created since ``since`` (deleted ones count too) and the oldest."""
        row = self.session.execute(
            select(func.count(Topic.id), func.min(Topic.created_at)).where(
                Topic.user_id == user_id, Topic.created_at >= since
            )
        ).one()
        return int(row[0]), row[1]

    def lock_user(self, user_id: UUID) -> None:
        """Serialise topic creation per account so the hourly cap is exact."""
        self.session.execute(
            select(schema.User.id).where(schema.User.id == user_id).with_for_update()
        ).first()

    # --- writes ------------------------------------------------------------------------------

    def create(
        self,
        *,
        topic_id: UUID,
        user_id: UUID,
        category: str,
        title: str,
        body: str,
        photos: list[ForumTopicPhotoDraft],
    ) -> None:
        topic = Topic(id=topic_id, user_id=user_id, category=category, title=title, body=body)
        self.session.add(topic)
        self.session.flush()
        for photo in photos:
            self.session.add(
                schema.ForumTopicPhoto(
                    id=photo.id,
                    topic_id=topic_id,
                    photo_url=photo.photo_url,
                    thumb_url=photo.thumb_url,
                    position=photo.position,
                )
            )
        # created_at and last_activity_at both default to the transaction time.
        self.session.flush()


def _encode_cursor(is_pinned: bool, last_activity_at: datetime, topic_id: UUID) -> str:
    raw = json.dumps([bool(is_pinned), last_activity_at.isoformat(), str(topic_id)]).encode()
    return base64.urlsafe_b64encode(raw).decode()


def _decode_cursor(cursor: str) -> tuple[bool, datetime, UUID]:
    try:
        pinned, last_activity_at, topic_id = json.loads(base64.urlsafe_b64decode(cursor.encode()))
        parsed = datetime.fromisoformat(last_activity_at)
        if not isinstance(pinned, bool) or parsed.tzinfo is None:
            raise ValueError("invalid cursor")
        return pinned, parsed, UUID(topic_id)
    except Exception as exc:
        raise ValueError("invalid cursor") from exc


_UNANSWERED = "unanswered"


def _encode_unanswered_cursor(created_at: datetime, topic_id: UUID) -> str:
    raw = json.dumps([_UNANSWERED, created_at.isoformat(), str(topic_id)]).encode()
    return base64.urlsafe_b64encode(raw).decode()


def _decode_unanswered_cursor(cursor: str) -> tuple[datetime, UUID]:
    """A cursor of the default order is rejected here, and this one there."""
    try:
        mode, created_at, topic_id = json.loads(base64.urlsafe_b64decode(cursor.encode()))
        parsed = datetime.fromisoformat(created_at)
        if mode != _UNANSWERED or parsed.tzinfo is None:
            raise ValueError("invalid cursor")
        return parsed, UUID(topic_id)
    except Exception as exc:
        raise ValueError("invalid cursor") from exc


def to_topic_response(row: dict[str, Any], *, detail: bool) -> dict[str, Any]:
    """Response fields for a list item (``detail=False``) or a topic page."""
    data = {
        "id": row["id"],
        "category": row["category"],
        "title": row["title"],
        "preview": row["preview"],
        "author": (
            PostAuthor(
                id=row["user_id"], name=row["author_name"], avatar_url=row["author_avatar_url"]
            )
            if row["user_id"] is not None
            else None
        ),
        "thumb_url": row["thumb_url"],
        "photo_count": int(row["photo_count"] or 0),
        "is_pinned": row["is_pinned"],
        "reply_count": int(row["reply_count"] or 0),
        "like_count": int(row["like_count"] or 0),
        "is_liked_by_me": bool(row["is_liked_by_me"]),
        "last_activity_at": row["last_activity_at"],
        "created_at": row["created_at"],
        "edited_at": row["edited_at"],
    }
    if detail:
        data["body"] = row["body"]
        data["photos"] = row["photos"]
    return data
