"""Shared friendship queries (docs/FRIENDS.md).

A friendship is stored once per pair with the smaller user id in ``user_low_id``. Every read that
depends on friendship (profile counts, the friends feed, friend post notices and their delivery)
builds its SQL from these helpers, so the rule lives in one place.

Only active accounts count: a suspended or deleted friend is left out of lists and counts. A
suspension keeps the rows, so lifting it restores the friendship; account deletion deletes them.
"""

from __future__ import annotations

from datetime import datetime
from uuid import UUID

from sqlalchemy import ColumnElement, and_, delete, exists, func, or_, select, text, update
from sqlalchemy.orm import Session, aliased

from app.infrastructure.db.models import schema

STATUS_NONE = "none"
STATUS_REQUEST_SENT = "request_sent"
STATUS_REQUEST_RECEIVED = "request_received"
STATUS_FRIENDS = "friends"


def ordered_pair(user_a: UUID, user_b: UUID) -> tuple[UUID, UUID]:
    """The pair as stored in ``friendships``: smaller id first (PostgreSQL's uuid order)."""
    return (user_a, user_b) if str(user_a) < str(user_b) else (user_b, user_a)


def lock_pair(session: Session, user_a: UUID, user_b: UUID) -> None:
    """Serialise every friendship and request change of one pair of users until commit.

    Requests in both directions, acceptance, removal and blocking of the same two people take this
    lock first, so two people adding each other at the same moment end as friends instead of with
    two crossing requests, and a block cannot interleave with an acceptance.
    """
    low, high = ordered_pair(user_a, user_b)
    session.execute(
        text("SELECT pg_advisory_xact_lock(hashtextextended(:key, 0))"),
        {"key": f"friend_pair:{low}:{high}"},
    )


def friends_with(user_id: UUID, other_column) -> ColumnElement[bool]:
    """SQL predicate: TRUE when ``user_id`` and the row's user (``other_column``) are friends.

    Two ``EXISTS`` on the primary key, one per stored order, so each is an index lookup.
    """
    friendship = schema.Friendship
    return or_(
        exists(
            select(1).where(
                friendship.user_low_id == user_id, friendship.user_high_id == other_column
            )
        ),
        exists(
            select(1).where(
                friendship.user_low_id == other_column, friendship.user_high_id == user_id
            )
        ),
    )


def are_friends(session: Session, user_a: UUID | None, user_b: UUID | None) -> bool:
    if user_a is None or user_b is None or user_a == user_b:
        return False
    low, high = ordered_pair(user_a, user_b)
    return (
        session.scalar(
            select(1).where(
                schema.Friendship.user_low_id == low, schema.Friendship.user_high_id == high
            )
        )
        is not None
    )


def other_side(user_id: UUID):
    """For a ``friendships`` row of ``user_id``: the id of the other person."""
    friendship = schema.Friendship
    return func.coalesce(func.nullif(friendship.user_low_id, user_id), friendship.user_high_id)


def friend_count(session: Session, user_id: UUID) -> int:
    """Friends of ``user_id`` whose accounts are active (suspended and deleted ones not counted)."""
    friendship = schema.Friendship
    friend = aliased(schema.User)
    other = other_side(user_id)
    return int(
        session.scalar(
            select(func.count())
            .select_from(friendship)
            .join(friend, friend.id == other)
            .where(
                or_(friendship.user_low_id == user_id, friendship.user_high_id == user_id),
                friend.is_active.is_(True),
            )
        )
        or 0
    )


def friendship_status(session: Session, viewer_id: UUID, other_id: UUID) -> str:
    """The viewer's relation to ``other_id``: none, request_sent, request_received or friends."""
    if are_friends(session, viewer_id, other_id):
        return STATUS_FRIENDS
    request = schema.FriendRequest
    sender = session.scalar(
        select(request.sender_id)
        .where(
            request.status == "pending",
            or_(
                and_(request.sender_id == viewer_id, request.recipient_id == other_id),
                and_(request.sender_id == other_id, request.recipient_id == viewer_id),
            ),
        )
        # Crossing requests cannot be created (the pair lock); prefer the viewer's own anyway.
        .order_by((request.sender_id == viewer_id).desc())
        .limit(1)
    )
    if sender is None:
        return STATUS_NONE
    return STATUS_REQUEST_SENT if sender == viewer_id else STATUS_REQUEST_RECEIVED


def sever(session: Session, user_a: UUID, user_b: UUID, now: datetime) -> None:
    """End every friendship tie of a pair: the friendship and pending requests both ways.

    Used when one of them blocks the other. Request rows are kept as cancelled, so they still
    count against the sender's limits.
    """
    low, high = ordered_pair(user_a, user_b)
    session.execute(
        delete(schema.Friendship).where(
            schema.Friendship.user_low_id == low, schema.Friendship.user_high_id == high
        )
    )
    request = schema.FriendRequest
    session.execute(
        update(request)
        .where(
            request.status == "pending",
            or_(
                and_(request.sender_id == user_a, request.recipient_id == user_b),
                and_(request.sender_id == user_b, request.recipient_id == user_a),
            ),
        )
        .values(status="cancelled", responded_at=now)
        .execution_options(synchronize_session=False)
    )


def delete_all_for_user(session: Session, user_id: UUID) -> None:
    """Account deletion: the user's friendships and requests in both directions."""
    friendship = schema.Friendship
    session.execute(
        delete(friendship).where(
            or_(friendship.user_low_id == user_id, friendship.user_high_id == user_id)
        )
    )
    request = schema.FriendRequest
    session.execute(
        delete(request).where(or_(request.sender_id == user_id, request.recipient_id == user_id))
    )
