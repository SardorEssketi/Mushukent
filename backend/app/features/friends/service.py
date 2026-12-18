"""Friend requests and friendships (docs/FRIENDS.md).

Rules:
* Only active accounts take part. An unknown, deleted or suspended user, or one with a block in
  either direction, answers 404 ``USER_NOT_FOUND`` like the other user routes, so a block is never
  revealed.
* Every change of one pair runs under the pair lock (``lock_pair``); sending also takes a lock per
  sender, so parallel requests cannot all pass the request limits.
* Sending to someone who already asked you accepts their request. Sending again while your own
  request is pending, or to a friend, changes nothing and creates no notification.
"""

from __future__ import annotations

from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from uuid import UUID

from sqlalchemy import delete, text
from structlog import get_logger

from app.core.config import Settings
from app.core.security import api_error
from app.features.auth.domain.models import AuthUser
from app.features.friends.repository import FriendsRepository
from app.features.friends.schemas import (
    FriendItem,
    FriendRequestItem,
    FriendshipState,
    FriendshipStatus,
)
from app.features.notifications.infrastructure.repository import NotificationRepository
from app.features.posts.application.schemas import GenericListResponse
from app.infrastructure.db.models import schema
from app.infrastructure.db.session import DatabaseSessionManager
from app.infrastructure.repositories.blocking import users_are_blocked
from app.infrastructure.repositories.friendships import (
    friend_count,
    friendship_status,
    lock_pair,
)

logger = get_logger(__name__)

HOUR = timedelta(hours=1)
DAY = timedelta(days=1)
RECIPIENT_WINDOW = timedelta(days=7)

# What a send did, for the analytics event the route records.
SENT = "sent"
ACCEPTED = "accepted"
UNCHANGED = "unchanged"


@dataclass(frozen=True, slots=True)
class SendResult:
    state: FriendshipState
    outcome: str


def _user_not_found():
    return api_error(404, "USER_NOT_FOUND", "User not found.")


class FriendsService:
    def __init__(
        self,
        *,
        settings: Settings,
        db_session_manager: DatabaseSessionManager,
        notification_repository_factory=NotificationRepository,
    ) -> None:
        self.settings = settings
        self.db_session_manager = db_session_manager
        self.notification_repository_factory = notification_repository_factory

    # ------------------------------------------------------------------ changes

    def send_request(self, user: AuthUser, target_id: UUID) -> SendResult:
        self._reject_self(user, target_id)
        with self.db_session_manager.session_scope() as session:
            lock_pair(session, user.id, target_id)
            # Serialise one sender's requests so parallel ones cannot all pass the limits.
            session.execute(
                text("SELECT pg_advisory_xact_lock(hashtextextended(:key, 0))"),
                {"key": f"friend_request_sender:{user.id}"},
            )
            repository = FriendsRepository(session)
            self._require_reachable(session, repository, user.id, target_id)

            status = friendship_status(session, user.id, target_id)
            if status in (FriendshipStatus.FRIENDS, FriendshipStatus.REQUEST_SENT):
                return SendResult(self._state(session, user.id, target_id), UNCHANGED)
            if status == FriendshipStatus.REQUEST_RECEIVED:
                self._accept(session, repository, user.id, target_id)
                return SendResult(self._state(session, user.id, target_id), ACCEPTED)

            self._check_limits(repository, user.id, target_id)
            request_id = repository.create_request(user.id, target_id)
            if request_id is not None:
                self.notification_repository_factory(session).create_event(
                    recipient_id=target_id,
                    actor_id=user.id,
                    kind="friend_request",
                    target_kind="user",
                    target_id=user.id,
                    event_key=f"friend_request:{request_id}",
                    push_enabled=True,
                )
                logger.info(
                    "friend_request_sent", actor_id=str(user.id), request_id=str(request_id)
                )
            return SendResult(self._state(session, user.id, target_id), SENT)

    def cancel_request(self, user: AuthUser, target_id: UUID) -> None:
        """Withdraw the caller's pending request. Idempotent; the recipient's notification about it
        is removed (its queued pushes go with it)."""
        with self.db_session_manager.session_scope() as session:
            lock_pair(session, user.id, target_id)
            request = FriendsRepository(session).pending_request(user.id, target_id)
            if request is None:
                return
            request.status = "cancelled"
            request.responded_at = datetime.now(UTC)
            session.execute(
                delete(schema.Notification).where(
                    schema.Notification.event_key == f"friend_request:{request.id}"
                )
            )

    def accept_request(self, user: AuthUser, target_id: UUID) -> FriendshipState:
        self._reject_self(user, target_id)
        with self.db_session_manager.session_scope() as session:
            lock_pair(session, user.id, target_id)
            repository = FriendsRepository(session)
            self._require_reachable(session, repository, user.id, target_id)
            if repository.pending_request(target_id, user.id) is None:
                raise self._request_not_found()
            self._accept(session, repository, user.id, target_id)
            return self._state(session, user.id, target_id)

    def decline_request(self, user: AuthUser, target_id: UUID) -> FriendshipState:
        """Decline silently: the sender is not told."""
        self._reject_self(user, target_id)
        with self.db_session_manager.session_scope() as session:
            lock_pair(session, user.id, target_id)
            request = FriendsRepository(session).pending_request(target_id, user.id)
            if request is None:
                raise self._request_not_found()
            request.status = "declined"
            request.responded_at = datetime.now(UTC)
            session.flush()
            return self._state(session, user.id, target_id)

    def remove_friend(self, user: AuthUser, target_id: UUID) -> bool:
        """End a friendship. Idempotent; True when there was one. The other person is not told."""
        with self.db_session_manager.session_scope() as session:
            lock_pair(session, user.id, target_id)
            return FriendsRepository(session).delete_friendship(user.id, target_id)

    # ------------------------------------------------------------------ lists

    def list_friends(
        self, user: AuthUser, *, limit: int, cursor: str | None
    ) -> GenericListResponse[FriendItem]:
        with self.db_session_manager.session_scope() as session:
            try:
                rows, next_cursor = FriendsRepository(session).list_friends(
                    user.id, limit=limit, cursor=cursor
                )
            except ValueError as exc:
                raise self._invalid_cursor() from exc
            return GenericListResponse[FriendItem](
                items=[
                    FriendItem(
                        id=friend.id,
                        name=friend.name,
                        avatar_url=friend.avatar_url,
                        friends_since=since,
                    )
                    for friend, since in rows
                ],
                next_cursor=next_cursor,
                limit=limit,
            )

    def list_requests(
        self, user: AuthUser, *, incoming: bool, limit: int, cursor: str | None
    ) -> GenericListResponse[FriendRequestItem]:
        with self.db_session_manager.session_scope() as session:
            try:
                rows, next_cursor = FriendsRepository(session).list_requests(
                    user.id, incoming=incoming, limit=limit, cursor=cursor
                )
            except ValueError as exc:
                raise self._invalid_cursor() from exc
            return GenericListResponse[FriendRequestItem](
                items=[
                    FriendRequestItem(
                        id=other.id,
                        name=other.name,
                        avatar_url=other.avatar_url,
                        requested_at=requested_at,
                    )
                    for other, requested_at in rows
                ],
                next_cursor=next_cursor,
                limit=limit,
            )

    # ------------------------------------------------------------------ helpers

    def _accept(self, session, repository: FriendsRepository, user_id: UUID, sender_id: UUID):
        request = repository.pending_request(sender_id, user_id)
        if request is None:  # pragma: no cover - callers checked under the pair lock
            raise self._request_not_found()
        request.status = "accepted"
        request.responded_at = datetime.now(UTC)
        repository.create_friendship(user_id, sender_id)
        session.flush()
        self.notification_repository_factory(session).create_event(
            recipient_id=sender_id,
            actor_id=user_id,
            kind="friend_accepted",
            target_kind="user",
            target_id=user_id,
            event_key=f"friend_accepted:{request.id}",
            push_enabled=True,
        )
        logger.info("friend_request_accepted", actor_id=str(user_id), request_id=str(request.id))

    @staticmethod
    def _state(session, viewer_id: UUID, other_id: UUID) -> FriendshipState:
        return FriendshipState(
            status=FriendshipStatus(friendship_status(session, viewer_id, other_id)),
            friend_count=friend_count(session, other_id),
        )

    @staticmethod
    def _reject_self(user: AuthUser, target_id: UUID) -> None:
        if user.id == target_id:
            raise api_error(422, "VALIDATION_ERROR", "You cannot add yourself as a friend.")

    @staticmethod
    def _require_reachable(
        session, repository: FriendsRepository, user_id: UUID, target_id: UUID
    ) -> None:
        """Both accounts active (a suspended account is inactive) and no block either way."""
        users = repository.lock_users(user_id, target_id)
        me, target = users.get(user_id), users.get(target_id)
        if me is None or not me.is_active:
            raise api_error(401, "UNAUTHORIZED", "Missing or invalid Authorization header.")
        if target is None or not target.is_active:
            raise _user_not_found()
        if users_are_blocked(session, user_id, target_id):
            raise _user_not_found()

    def _check_limits(self, repository: FriendsRepository, user_id: UUID, target_id: UUID) -> None:
        now = datetime.now(UTC)
        for window, limit, recipient in (
            (HOUR, self.settings.friend_request_limit_per_hour, None),
            (DAY, self.settings.friend_request_limit_per_day, None),
            (RECIPIENT_WINDOW, self.settings.friend_request_limit_per_recipient_week, target_id),
        ):
            count, oldest = repository.requests_since(user_id, now - window, recipient)
            if count < limit:
                continue
            retry_after = (
                max(1, int((oldest + window - now).total_seconds()) + 1)
                if oldest is not None
                else int(window.total_seconds())
            )
            logger.info(
                "friend_request_limit_reached",
                actor_id=str(user_id),
                window_hours=int(window.total_seconds() // 3600),
            )
            error = api_error(
                429,
                "FRIEND_REQUEST_RATE_LIMITED",
                "You have sent a lot of friend requests recently. Please try again later.",
            )
            error.headers = {"Retry-After": str(retry_after)}
            raise error

    @staticmethod
    def _request_not_found():
        return api_error(404, "FRIEND_REQUEST_NOT_FOUND", "Friend request not found.")

    @staticmethod
    def _invalid_cursor():
        return api_error(
            422, "VALIDATION_ERROR", "Validation failed.", details={"cursor": ["invalid"]}
        )
