from __future__ import annotations

import base64
import binascii
import json
from collections.abc import Sequence
from datetime import UTC, datetime, timedelta
from hashlib import sha256
from uuid import UUID

from cryptography.fernet import Fernet
from geoalchemy2 import Geography
from geoalchemy2.elements import WKTElement
from sqlalchemy import Text, and_, cast, exists, func, literal, or_, select, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.orm import Session, aliased

from app.infrastructure.db.models import schema
from app.infrastructure.repositories.blocking import (
    blocked_between,
    exclude_blocked,
    users_are_blocked,
)
from app.infrastructure.repositories.friendships import other_side

NEARBY_RADIUS_METERS = 500
ACTIVITY_WRITE_INTERVAL = timedelta(minutes=15)
# A throttled activity write can lag the real event by up to 15 minutes.
# Grace ensures the reminder is never earlier than seven full inactive days.
INACTIVITY_THRESHOLD = timedelta(days=7) + ACTIVITY_WRITE_INTERVAL
# Category choices of a new preferences row. Users change them on the Android notification
# settings page; nearby alerts stay off until the user consents (docs/PRD.md).
DEFAULT_CATEGORIES = dict(
    push_comments=True,
    push_replies=True,
    push_followups=True,
    inactivity_enabled=True,
    friend_posts_enabled=True,
)
# Notification kinds of the friends feature (docs/FRIENDS.md).
FRIEND_KINDS = ("friend_request", "friend_accepted", "friend_post")


class NotificationRepository:
    def __init__(self, session: Session) -> None:
        self.session = session

    def preferences(self, user_id: UUID) -> schema.NotificationPreference:
        """The user's row, created with the default categories on first use.

        Stored choices are returned as they are: users can switch categories off.
        """
        self.session.execute(
            insert(schema.NotificationPreference)
            .values(user_id=user_id, **DEFAULT_CATEGORIES)
            .on_conflict_do_nothing(index_elements=["user_id"])
        )
        return self.session.get(schema.NotificationPreference, user_id)

    def normalize_defaults(self) -> None:
        """Create default rows for active users who have none yet (never reopened the app).

        Existing rows are never changed: they hold the user's own choices.
        """
        self.session.execute(
            insert(schema.NotificationPreference)
            .from_select(
                ["user_id", *DEFAULT_CATEGORIES],
                select(schema.User.id, *[value for value in DEFAULT_CATEGORIES.values()]).where(
                    schema.User.is_active.is_(True)
                ),
            )
            .on_conflict_do_nothing(index_elements=["user_id"])
        )

    def create_event(
        self,
        *,
        recipient_id: UUID,
        actor_id: UUID | None,
        kind: str,
        target_kind: str,
        target_id: UUID,
        event_key: str,
        comment_id: UUID | None = None,
        push_enabled: bool,
        removal_reason: str | None = None,
    ) -> UUID | None:
        user = self.session.get(schema.User, recipient_id)
        if user is None or not user.is_active or recipient_id == actor_id:
            return None
        # A block in either direction suppresses the notification and its push jobs.
        if users_are_blocked(self.session, actor_id, recipient_id):
            return None
        notification_id = self.session.execute(
            insert(schema.Notification)
            .values(
                recipient_id=recipient_id,
                actor_id=actor_id,
                kind=kind,
                target_kind=target_kind,
                target_id=target_id,
                comment_id=comment_id,
                event_key=event_key,
                removal_reason=removal_reason,
            )
            .on_conflict_do_nothing(index_elements=["event_key"])
            .returning(schema.Notification.id)
        ).scalar_one_or_none()
        if notification_id is not None and push_enabled:
            self.enqueue_for_devices(
                recipient_id=recipient_id,
                event_key=event_key,
                kind=kind,
                target_kind=target_kind,
                target_id=target_id,
                notification_id=notification_id,
            )
        return notification_id

    def create_publication_removed(
        self,
        *,
        owner_id: UUID | None,
        moderator_id: UUID,
        target_kind: str,
        target_id: UUID,
        removal_reason: str | None = None,
    ) -> UUID | None:
        """Tell an owner that a moderator removed their publication (once per publication).

        ``removal_reason`` is the category the moderator chose (QA P9), or None when the
        moderator's app did not send one.

        The moderator is not stored as the actor, so the owner never learns who acted and a
        block between them does not suppress the notice. Nothing is sent when the owner removed
        it themselves or the publication has no owner (deleted account). The event key makes
        repeated deletion attempts and several resolved reports produce a single notification.
        """
        if owner_id is None or owner_id == moderator_id:
            return None
        return self.create_event(
            recipient_id=owner_id,
            actor_id=None,
            kind="publication_removed",
            target_kind=target_kind,
            target_id=target_id,
            event_key=f"publication_removed:{target_kind}:{target_id}",
            push_enabled=True,
            removal_reason=removal_reason,
        )

    def enqueue_for_devices(
        self,
        *,
        recipient_id: UUID,
        event_key: str,
        kind: str,
        target_kind: str | None,
        target_id: UUID | None,
        notification_id: UUID | None = None,
    ) -> None:
        device_ids = self.session.scalars(
            select(schema.NotificationDevice.id).where(
                schema.NotificationDevice.user_id == recipient_id
            )
        ).all()
        for device_id in device_ids:
            self.session.execute(
                insert(schema.NotificationPushJob)
                .values(
                    recipient_id=recipient_id,
                    device_id=device_id,
                    notification_id=notification_id,
                    event_key=event_key,
                    kind=kind,
                    target_kind=target_kind,
                    target_id=target_id,
                )
                .on_conflict_do_nothing(constraint="uq_notification_push_event_device")
            )

    def nearby_recipients(self, *, latitude: float, longitude: float, owner_id: UUID) -> list[UUID]:
        point = func.ST_SetSRID(func.ST_MakePoint(longitude, latitude), 4326)
        return list(
            self.session.scalars(
                select(schema.NotificationPreference.user_id)
                .join(schema.User, schema.User.id == schema.NotificationPreference.user_id)
                .where(
                    schema.NotificationPreference.nearby_enabled.is_(True),
                    schema.NotificationPreference.alert_location.is_not(None),
                    schema.User.is_active.is_(True),
                    schema.User.id != owner_id,
                    ~blocked_between(owner_id, schema.User.id),
                    func.ST_DWithin(
                        cast(schema.NotificationPreference.alert_location, Geography),
                        cast(point, Geography),
                        NEARBY_RADIUS_METERS,
                    ),
                )
            ).all()
        )

    def create_nearby_events(self, *, lost_pet_id: UUID, recipient_ids: list[UUID]) -> int:
        if not recipient_ids:
            return 0
        rows = self.session.execute(
            insert(schema.Notification)
            .values(
                [
                    {
                        "recipient_id": recipient_id,
                        "actor_id": None,
                        "kind": "nearby_lost_pet",
                        "target_kind": "lost_pet",
                        "target_id": lost_pet_id,
                        "event_key": f"nearby:{recipient_id}:{lost_pet_id}",
                    }
                    for recipient_id in recipient_ids
                ]
            )
            .on_conflict_do_nothing(index_elements=["event_key"])
            .returning(
                schema.Notification.id,
                schema.Notification.recipient_id,
                schema.Notification.event_key,
            )
        ).all()
        if not rows:
            return 0
        by_recipient: dict[UUID, list[UUID]] = {}
        for device_id, user_id in self.session.execute(
            select(schema.NotificationDevice.id, schema.NotificationDevice.user_id).where(
                schema.NotificationDevice.user_id.in_([row.recipient_id for row in rows])
            )
        ):
            by_recipient.setdefault(user_id, []).append(device_id)
        jobs = [
            {
                "recipient_id": row.recipient_id,
                "device_id": device_id,
                "notification_id": row.id,
                "event_key": row.event_key,
                "kind": "nearby_lost_pet",
                "target_kind": "lost_pet",
                "target_id": lost_pet_id,
            }
            for row in rows
            for device_id in by_recipient.get(row.recipient_id, [])
        ]
        if jobs:
            self.session.execute(
                insert(schema.NotificationPushJob)
                .values(jobs)
                .on_conflict_do_nothing(constraint="uq_notification_push_event_device")
            )
        return len(rows)

    def create_friend_post_events(
        self,
        *,
        author_id: UUID,
        target_kind: str,
        target_id: UUID,
        exclude_recipient_ids: Sequence[UUID] = (),
    ) -> int:
        """Tell the author's friends about a new public publication (docs/FRIENDS.md).

        One ``INSERT ... SELECT`` over the author's friendships: active friends without a block
        either way who have not switched friend posts off (no preferences row means the default,
        on). The toggle covers the in-app notice and the push alike. The event key makes a repeat
        (a post made public again) a no-op. ``exclude_recipient_ids`` are people already told
        about the same publication (the nearby lost-pet alert), so nobody gets two notices.
        Returns the number of notices created.
        """
        friendship = schema.Friendship
        friend = aliased(schema.User)
        preference = aliased(schema.NotificationPreference)
        friend_id = other_side(author_id)
        recipients = (
            select(
                friend.id,
                literal(author_id),
                literal("friend_post"),
                literal(target_kind),
                literal(target_id),
                literal("friend_post:")
                + cast(friend.id, Text)
                + literal(f":{target_kind}:{target_id}"),
            )
            .select_from(friendship)
            .join(friend, friend.id == friend_id)
            .outerjoin(preference, preference.user_id == friend.id)
            .where(
                or_(friendship.user_low_id == author_id, friendship.user_high_id == author_id),
                friend.is_active.is_(True),
                or_(preference.user_id.is_(None), preference.friend_posts_enabled.is_(True)),
                ~blocked_between(author_id, friend.id),
            )
        )
        if exclude_recipient_ids:
            recipients = recipients.where(friend.id.not_in(list(exclude_recipient_ids)))
        rows = self.session.execute(
            insert(schema.Notification)
            .from_select(
                ["recipient_id", "actor_id", "kind", "target_kind", "target_id", "event_key"],
                recipients,
            )
            .on_conflict_do_nothing(index_elements=["event_key"])
            .returning(
                schema.Notification.id,
                schema.Notification.recipient_id,
                schema.Notification.event_key,
            )
        ).all()
        if not rows:
            return 0
        self._enqueue_bulk(rows, kind="friend_post", target_kind=target_kind, target_id=target_id)
        return len(rows)

    def _enqueue_bulk(self, rows, *, kind: str, target_kind: str, target_id: UUID) -> None:
        """Push jobs for freshly created notices (``id``, ``recipient_id``, ``event_key``), one
        statement for all recipients' devices."""
        by_recipient: dict[UUID, list[UUID]] = {}
        for device_id, user_id in self.session.execute(
            select(schema.NotificationDevice.id, schema.NotificationDevice.user_id).where(
                schema.NotificationDevice.user_id.in_([row.recipient_id for row in rows])
            )
        ):
            by_recipient.setdefault(user_id, []).append(device_id)
        jobs = [
            {
                "recipient_id": row.recipient_id,
                "device_id": device_id,
                "notification_id": row.id,
                "event_key": row.event_key,
                "kind": kind,
                "target_kind": target_kind,
                "target_id": target_id,
            }
            for row in rows
            for device_id in by_recipient.get(row.recipient_id, [])
        ]
        if jobs:
            self.session.execute(
                insert(schema.NotificationPushJob)
                .values(jobs)
                .on_conflict_do_nothing(constraint="uq_notification_push_event_device")
            )

    @staticmethod
    def _visible(statement, user_id: UUID):
        """Recipient's notifications minus anything caused by or about a blocked user.

        Comment/reply notifications carry the actor; nearby lost-pet alerts have no actor, so
        the lost pet's owner is checked instead. Filtering in SQL keeps pagination and the
        unread count consistent, and unblocking makes the notifications visible again.

        A comment or reply notification whose comment was deleted is hidden (BE-04); one about a
        deleted publication stays and opens the "content unavailable" state (PRD). The actor
        filter also hides a suspended actor's notifications until the suspension is lifted.
        """
        owner = aliased(schema.LostPet)
        statement = statement.outerjoin(
            owner,
            and_(
                schema.Notification.kind == "nearby_lost_pet",
                owner.id == schema.Notification.target_id,
            ),
        ).where(schema.Notification.recipient_id == user_id)
        comment = schema.Comment
        statement = statement.where(
            or_(
                schema.Notification.comment_id.is_(None),
                exists(
                    select(1).where(
                        comment.id == schema.Notification.comment_id,
                        comment.deleted_at.is_(None),
                    )
                ),
            )
        )
        statement = exclude_blocked(statement, user_id, schema.Notification.actor_id)
        return exclude_blocked(statement, user_id, owner.user_id)

    def list_page(
        self, user_id: UUID, limit: int, cursor: str | None
    ) -> tuple[list[tuple], str | None]:
        statement = self._visible(
            select(schema.Notification, schema.User.name).outerjoin(
                schema.User, schema.User.id == schema.Notification.actor_id
            ),
            user_id,
        ).order_by(schema.Notification.created_at.desc(), schema.Notification.id.desc())
        if cursor:
            try:
                data = json.loads(
                    base64.urlsafe_b64decode(cursor.encode() + b"=" * (-len(cursor) % 4))
                )
            except (binascii.Error, UnicodeDecodeError) as exc:
                raise ValueError("Invalid notification cursor") from exc
            created_at = datetime.fromisoformat(data["created_at"])
            item_id = UUID(data["id"])
            statement = statement.where(
                or_(
                    schema.Notification.created_at < created_at,
                    and_(
                        schema.Notification.created_at == created_at,
                        schema.Notification.id < item_id,
                    ),
                )
            )
        rows = self.session.execute(statement.limit(limit + 1)).all()
        next_cursor = None
        if len(rows) > limit:
            last = rows[limit - 1][0]
            next_cursor = (
                base64.urlsafe_b64encode(
                    json.dumps(
                        {"created_at": last.created_at.isoformat(), "id": str(last.id)}
                    ).encode()
                )
                .decode()
                .rstrip("=")
            )
            rows = rows[:limit]
        return rows, next_cursor

    def target_titles(self, notifications: list) -> dict[tuple[str, UUID], str]:
        """The names of the rows' targets (topic title, pet name or cat name), UX-02.

        A removal notice names its own removed publication for its owner, who wrote it
        (PLAN_BATCH3B 0.2); every other row only names a target that still exists.
        """
        removed = [item for item in notifications if item.kind == "publication_removed"]
        live = [item for item in notifications if item.kind != "publication_removed"]
        return {**self._titles(live, live_only=True), **self._titles(removed, live_only=False)}

    def comment_snippets(self, comment_ids: set[UUID], length: int = 120) -> dict[UUID, str]:
        """The first ``length`` characters of each comment that is not deleted and whose
        publication still exists (UX-02: a deleted target gives no title and no snippet)."""
        if not comment_ids:
            return {}
        comment = schema.Comment
        rows = self.session.execute(
            select(comment.id, comment.content)
            .outerjoin(schema.Post, schema.Post.id == comment.post_id)
            .outerjoin(schema.LostPet, schema.LostPet.id == comment.lost_pet_id)
            .outerjoin(schema.AdoptionPost, schema.AdoptionPost.id == comment.adoption_post_id)
            .outerjoin(schema.ForumTopic, schema.ForumTopic.id == comment.forum_topic_id)
            .where(
                comment.id.in_(comment_ids),
                comment.deleted_at.is_(None),
                or_(
                    and_(comment.post_id.is_not(None), schema.Post.deleted_at.is_(None)),
                    and_(comment.lost_pet_id.is_not(None), schema.LostPet.deleted_at.is_(None)),
                    and_(
                        comment.adoption_post_id.is_not(None),
                        schema.AdoptionPost.deleted_at.is_(None),
                    ),
                    and_(
                        comment.forum_topic_id.is_not(None),
                        schema.ForumTopic.deleted_at.is_(None),
                    ),
                ),
            )
        )
        snippets: dict[UUID, str] = {}
        for comment_id, content in rows:
            text = " ".join((content or "").split())
            if text:
                snippets[comment_id] = (
                    text if len(text) <= length else text[: length - 1].rstrip() + "…"
                )
        return snippets

    def _titles(self, notifications: list, *, live_only: bool) -> dict[tuple[str, UUID], str]:
        """One query per target kind. A cat post is named after its cat; a cat without a name
        gives no title."""
        wanted: dict[str, set[UUID]] = {}
        for notification in notifications:
            wanted.setdefault(notification.target_kind, set()).add(notification.target_id)
        sources = {
            "forum_topic": (schema.ForumTopic.id, schema.ForumTopic.title, None, schema.ForumTopic),
            "lost_pet": (schema.LostPet.id, schema.LostPet.pet_name, None, schema.LostPet),
            "adoption_post": (
                schema.AdoptionPost.id,
                schema.AdoptionPost.pet_name,
                None,
                schema.AdoptionPost,
            ),
            "post": (
                schema.Post.id,
                schema.Cat.name,
                (schema.Cat, schema.Cat.id == schema.Post.cat_id),
                schema.Post,
            ),
        }
        titles: dict[tuple[str, UUID], str] = {}
        for kind, ids in wanted.items():
            if kind not in sources:
                continue
            id_column, title_column, join, model = sources[kind]
            statement = select(id_column, title_column).where(id_column.in_(ids))
            if live_only:
                statement = statement.where(model.deleted_at.is_(None))
            if join is not None:
                statement = statement.join(*join)
            for target_id, title in self.session.execute(statement):
                if title and title.strip():
                    titles[(kind, target_id)] = title.strip()
        return titles

    def unread_count(self, user_id: UUID) -> int:
        return int(
            self.session.scalar(
                self._visible(select(func.count(schema.Notification.id)), user_id).where(
                    schema.Notification.read_at.is_(None),
                )
            )
            or 0
        )

    def mark_read(self, user_id: UUID, notification_id: UUID, now: datetime) -> bool:
        notification = self.session.scalar(
            select(schema.Notification)
            .where(
                schema.Notification.id == notification_id,
                schema.Notification.recipient_id == user_id,
            )
            .with_for_update()
        )
        if notification is None:
            return False
        notification.read_at = notification.read_at or now
        return True

    def mark_all_read(self, user_id: UUID, now: datetime) -> int:
        result = self.session.execute(
            update(schema.Notification)
            .where(
                schema.Notification.recipient_id == user_id, schema.Notification.read_at.is_(None)
            )
            .values(read_at=now)
        )
        return result.rowcount or 0

    def record_activity(self, user_id: UUID, now: datetime) -> bool:
        result = self.session.execute(
            update(schema.User)
            .where(
                schema.User.id == user_id,
                schema.User.is_active.is_(True),
                or_(
                    schema.User.last_active_at.is_(None),
                    schema.User.last_active_at <= now - ACTIVITY_WRITE_INTERVAL,
                ),
            )
            .values(last_active_at=now)
        )
        return bool(result.rowcount)

    def set_alert_location(
        self, preference: schema.NotificationPreference, latitude: float, longitude: float
    ) -> None:
        preference.alert_location = WKTElement(f"POINT({longitude} {latitude})", srid=4326)

    def get_alert_location(self, user_id: UUID) -> tuple[float, float] | None:
        row = self.session.execute(
            select(
                func.ST_Y(schema.NotificationPreference.alert_location),
                func.ST_X(schema.NotificationPreference.alert_location),
            ).where(schema.NotificationPreference.user_id == user_id)
        ).first()
        return (float(row[0]), float(row[1])) if row and row[0] is not None else None

    def upsert_device(self, user_id: UUID, token: str, encryption_key: str) -> None:
        from sqlalchemy import delete

        token_hash = sha256(token.encode()).hexdigest()
        encrypted = Fernet(encryption_key.encode()).encrypt(token.encode()).decode()
        previous = self.session.scalar(
            select(schema.NotificationDevice)
            .where(schema.NotificationDevice.token_hash == token_hash)
            .with_for_update()
        )
        if previous is not None and previous.user_id != user_id:
            self.session.execute(
                delete(schema.NotificationPushJob).where(
                    schema.NotificationPushJob.device_id == previous.id
                )
            )
        statement = insert(schema.NotificationDevice).values(
            user_id=user_id,
            platform="android",
            token_hash=token_hash,
            token_encrypted=encrypted,
            last_seen_at=datetime.now(UTC),
        )
        self.session.execute(
            statement.on_conflict_do_update(
                index_elements=["token_hash"],
                set_={
                    "user_id": user_id,
                    "token_encrypted": encrypted,
                    "last_seen_at": datetime.now(UTC),
                },
            )
        )

    def delete_device(self, user_id: UUID, token: str) -> None:
        from sqlalchemy import delete

        self.session.execute(
            delete(schema.NotificationDevice).where(
                schema.NotificationDevice.user_id == user_id,
                schema.NotificationDevice.token_hash == sha256(token.encode()).hexdigest(),
            )
        )
