from __future__ import annotations

import base64
import binascii
import json
from datetime import datetime
from uuid import UUID

from sqlalchemy import and_, func, or_, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session

from app.infrastructure.db.models import schema
from app.infrastructure.repositories.blocking import blocked_between
from app.infrastructure.repositories.friendships import ordered_pair, other_side


def encode_cursor(created_at: datetime, item_id: UUID) -> str:
    raw = json.dumps({"created_at": created_at.isoformat(), "id": str(item_id)}).encode()
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def decode_cursor(cursor: str) -> tuple[datetime, UUID]:
    """Raises ValueError for anything that is not a cursor this API produced."""
    try:
        data = json.loads(base64.urlsafe_b64decode(cursor.encode() + b"=" * (-len(cursor) % 4)))
        return datetime.fromisoformat(data["created_at"]), UUID(data["id"])
    except (binascii.Error, UnicodeDecodeError, ValueError, KeyError, TypeError) as exc:
        raise ValueError("Invalid cursor") from exc


class FriendsRepository:
    def __init__(self, session: Session) -> None:
        self.session = session

    def lock_users(self, *user_ids: UUID) -> dict[UUID, schema.User]:
        """Share-lock both accounts until commit: account deletion and suspension update the
        user row, so they wait for (or are waited on by) a friend change of the same account and
        never leave a request or friendship behind for a deleted account."""
        users = self.session.scalars(
            select(schema.User)
            .where(schema.User.id.in_(user_ids))
            .order_by(schema.User.id)
            .with_for_update(read=True)
        ).all()
        return {user.id: user for user in users}

    def pending_request(self, sender_id: UUID, recipient_id: UUID) -> schema.FriendRequest | None:
        return self.session.scalar(
            select(schema.FriendRequest)
            .where(
                schema.FriendRequest.sender_id == sender_id,
                schema.FriendRequest.recipient_id == recipient_id,
                schema.FriendRequest.status == "pending",
            )
            .with_for_update()
        )

    def create_request(self, sender_id: UUID, recipient_id: UUID) -> UUID | None:
        return self.session.execute(
            insert(schema.FriendRequest)
            .values(sender_id=sender_id, recipient_id=recipient_id, status="pending")
            .on_conflict_do_nothing(
                index_elements=["sender_id", "recipient_id"],
                index_where=schema.FriendRequest.status == "pending",
            )
            .returning(schema.FriendRequest.id)
        ).scalar_one_or_none()

    def create_friendship(self, user_a: UUID, user_b: UUID) -> None:
        low, high = ordered_pair(user_a, user_b)
        self.session.execute(
            insert(schema.Friendship)
            .values(user_low_id=low, user_high_id=high)
            .on_conflict_do_nothing(index_elements=["user_low_id", "user_high_id"])
        )

    def delete_friendship(self, user_a: UUID, user_b: UUID) -> bool:
        low, high = ordered_pair(user_a, user_b)
        result = self.session.execute(
            schema.Friendship.__table__.delete().where(
                schema.Friendship.user_low_id == low, schema.Friendship.user_high_id == high
            )
        )
        return bool(result.rowcount)

    def requests_since(
        self, sender_id: UUID, since: datetime, recipient_id: UUID | None = None
    ) -> tuple[int, datetime | None]:
        """Requests the sender created after ``since`` (any status), and the oldest one's time."""
        request = schema.FriendRequest
        statement = select(func.count(), func.min(request.created_at)).where(
            request.sender_id == sender_id, request.created_at > since
        )
        if recipient_id is not None:
            statement = statement.where(request.recipient_id == recipient_id)
        count, oldest = self.session.execute(statement).one()
        return int(count or 0), oldest

    def list_friends(
        self, user_id: UUID, *, limit: int, cursor: str | None
    ) -> tuple[list[tuple[schema.User, datetime]], str | None]:
        """Newest friendships first; suspended, deleted and blocked people are left out."""
        friendship = schema.Friendship
        friend_id = other_side(user_id)
        statement = (
            select(schema.User, friendship.created_at)
            .select_from(friendship)
            .join(schema.User, schema.User.id == friend_id)
            .where(
                or_(friendship.user_low_id == user_id, friendship.user_high_id == user_id),
                schema.User.is_active.is_(True),
                ~blocked_between(user_id, schema.User.id),
            )
            .order_by(friendship.created_at.desc(), schema.User.id.desc())
        )
        if cursor:
            created_at, last_id = decode_cursor(cursor)
            statement = statement.where(
                or_(
                    friendship.created_at < created_at,
                    and_(friendship.created_at == created_at, schema.User.id < last_id),
                )
            )
        return self._page(statement, limit)

    def list_requests(
        self, user_id: UUID, *, incoming: bool, limit: int, cursor: str | None
    ) -> tuple[list[tuple[schema.User, datetime]], str | None]:
        """Pending requests to (incoming) or from (outgoing) the user, newest first, without
        suspended, deleted or blocked people."""
        request = schema.FriendRequest
        mine, theirs = (
            (request.recipient_id, request.sender_id)
            if incoming
            else (request.sender_id, request.recipient_id)
        )
        statement = (
            select(schema.User, request.created_at)
            .select_from(request)
            .join(schema.User, schema.User.id == theirs)
            .where(
                mine == user_id,
                request.status == "pending",
                schema.User.is_active.is_(True),
                ~blocked_between(user_id, schema.User.id),
            )
            .order_by(request.created_at.desc(), schema.User.id.desc())
        )
        if cursor:
            created_at, last_id = decode_cursor(cursor)
            statement = statement.where(
                or_(
                    request.created_at < created_at,
                    and_(request.created_at == created_at, schema.User.id < last_id),
                )
            )
        return self._page(statement, limit)

    def _page(self, statement, limit: int) -> tuple[list[tuple[schema.User, datetime]], str | None]:
        rows = [tuple(row) for row in self.session.execute(statement.limit(limit + 1)).all()]
        next_cursor = None
        if len(rows) > limit:
            rows = rows[:limit]
            user, created_at = rows[-1]
            next_cursor = encode_cursor(created_at, user.id)
        return rows, next_cursor
