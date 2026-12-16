from __future__ import annotations

from datetime import datetime
from enum import StrEnum
from uuid import UUID

from pydantic import BaseModel

from app.infrastructure.storage.public_media import PublicMediaUrl


class FriendshipStatus(StrEnum):
    NONE = "none"
    REQUEST_SENT = "request_sent"
    REQUEST_RECEIVED = "request_received"
    FRIENDS = "friends"


class FriendRequestDirection(StrEnum):
    INCOMING = "incoming"
    OUTGOING = "outgoing"


class FriendshipState(BaseModel):
    """The caller's relation to the other user after a change, and that user's friend count."""

    status: FriendshipStatus
    friend_count: int


class FriendItem(BaseModel):
    id: UUID
    name: str | None = None
    avatar_url: PublicMediaUrl = None
    friends_since: datetime


class FriendRequestItem(BaseModel):
    """A pending request; ``id`` is the other person (sender for incoming, recipient for
    outgoing), so the client can open their profile and act with the user routes."""

    id: UUID
    name: str | None = None
    avatar_url: PublicMediaUrl = None
    requested_at: datetime
