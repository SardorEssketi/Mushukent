"""Client product events, forwarded to PostHog through a server-side whitelist.

The apps embed no analytics SDK. They send a small batch here; the server keeps only the event
names and property values listed below and drops everything else, so free text, contact
details, coordinates or post content can never reach PostHog through this endpoint.
PostHog never sees the client's IP address (the server sends the events, with GeoIP off).

Identity: a signed-in request is attributed to the account (bound by PostHogContextMiddleware).
Before sign-in the random per-installation ``install_id`` is the distinct id; the auth routes
link it to the account on login (``X-Install-Id``, see routes/auth.py).

The endpoint always answers 204 for a well-formed body, whether or not analytics is
configured, so a client can fire and forget.
"""

from __future__ import annotations

import re
from datetime import UTC, datetime, timedelta
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Request, Response, status
from pydantic import BaseModel, ConfigDict, Field, StrictBool, StrictStr

from app.core.analytics import anonymous_distinct_id
from app.core.dependencies import get_optional_current_principal
from app.infrastructure.db.enums import ForumCategory

router = APIRouter(prefix="/analytics")

MAX_EVENTS_PER_BATCH = 20
_CLOCK_SKEW = timedelta(minutes=5)
_MAX_EVENT_AGE = timedelta(hours=24)
# Campaign sources are short slugs chosen by us (expo, flyer, banner...), never free text.
_SLUG = re.compile(r"^[a-z0-9_-]{1,32}$")

POST_TYPES = frozenset({"cat", "lost", "adoption", "forum_topic"})
CREATE_STEPS = frozenset({"photo", "location", "details"})
# Why a publish failed, as a closed set the client maps to (never the server's message).
PUBLISH_FAILURES = frozenset(
    {"network", "timeout", "rate_limited", "validation", "server", "unknown"}
)
FORUM_CATEGORIES = frozenset(category.value for category in ForumCategory)
# Where the app asked for notification permission.
PUSH_PROMPT_CONTEXTS = frozenset(
    {"post", "adoption_post", "forum_topic", "comment", "lost_pet", "settings"}
)
# The screen a guest was on when a sign-in was required (a route section, not the URL).
AUTH_TRIGGERS = frozenset(
    {"feed", "map", "post", "lost_pet", "adoption_post", "forum", "forum_topic", "profile", "other"}
)
SIGN_UP_METHODS = frozenset({"password", "google"})
# Share (PLAN_BATCH3B 0.3): what was shared and through which option of the share menu; no
# ids. "system" is the device's own share sheet, so the app chosen there is never known.
SHARE_TARGETS = frozenset({"post", "lost_pet", "adoption_post", "forum_topic"})
SHARE_CHANNELS = frozenset({"instagram_story", "telegram", "whatsapp", "copy", "system"})
NOTIFICATION_TYPES = frozenset(
    {
        "comment",
        "reply",
        "nearby_lost_pet",
        "publication_removed",
        "inactivity",
        "lost_pet_followup",
        "adoption_followup",
    }
)


def _slug(value: object) -> str | None:
    return value if isinstance(value, str) and _SLUG.fullmatch(value) else None


def _one_of(allowed: frozenset[str]):
    def check(value: object) -> str | None:
        return value if isinstance(value, str) and value in allowed else None

    return check


def _boolean(value: object) -> bool | None:
    return value if isinstance(value, bool) else None


# event name -> {property name -> validator}. A validator returns the value to keep, or None.
EVENT_WHITELIST = {
    "app_opened": {"first_open": _boolean, "src": _slug},
    "feed_opened": {},
    "map_opened": {},
    "post_create_started": {"post_type": _one_of(POST_TYPES)},
    "post_create_abandoned": {"post_type": _one_of(POST_TYPES), "step": _one_of(CREATE_STEPS)},
    "notification_opened": {"type": _one_of(NOTIFICATION_TYPES)},
    "post_publish_failed": {
        "post_type": _one_of(POST_TYPES),
        "reason": _one_of(PUBLISH_FAILURES),
    },
    # Forum (ADR-0026, ADR-0027).
    "forum_opened": {},
    "forum_topic_viewed": {"category": _one_of(FORUM_CATEGORIES)},
    "forum_chat_link_opened": {},
    # Notification permission: our explanation dialog, then the system answer.
    "push_permission_prompted": {"context": _one_of(PUSH_PROMPT_CONTEXTS)},
    "push_permission_answered": {
        "context": _one_of(PUSH_PROMPT_CONTEXTS),
        "accepted": _boolean,
        "granted": _boolean,
    },
    # Sign-up funnel: completion is the server's user_registered / sign-in events.
    "auth_gate_shown": {"trigger": _one_of(AUTH_TRIGGERS)},
    "sign_up_started": {"method": _one_of(SIGN_UP_METHODS)},
    "verification_shown": {},
    # Share menu: opened, an option chosen, and the share sent (or the link copied).
    "share_opened": {"target": _one_of(SHARE_TARGETS)},
    "share_target_selected": {
        "target": _one_of(SHARE_TARGETS),
        "channel": _one_of(SHARE_CHANNELS),
    },
    "content_shared": {"target": _one_of(SHARE_TARGETS), "channel": _one_of(SHARE_CHANNELS)},
}


class ClientEvent(BaseModel):
    model_config = ConfigDict(extra="ignore")

    name: Annotated[StrictStr, Field(max_length=64)]
    properties: Annotated[
        dict[
            Annotated[str, Field(max_length=32)],
            StrictBool | Annotated[str, Field(max_length=64)],
        ],
        Field(default_factory=dict, max_length=8),
    ]
    timestamp: datetime | None = None


class ClientEventBatch(BaseModel):
    model_config = ConfigDict(extra="ignore")

    install_id: UUID
    events: Annotated[list[ClientEvent], Field(min_length=1, max_length=MAX_EVENTS_PER_BATCH)]


def clean_properties(name: str, properties: dict[str, object]) -> dict[str, object] | None:
    """The whitelisted subset of ``properties``, or None when the event itself is unknown."""
    validators = EVENT_WHITELIST.get(name)
    if validators is None:
        return None
    cleaned: dict[str, object] = {}
    for key, validate in validators.items():
        if key in properties:
            value = validate(properties[key])
            if value is not None:
                cleaned[key] = value
    return cleaned


def event_time(sent: datetime | None, now: datetime) -> datetime:
    """The client's time when plausible (queued events), otherwise the server's."""
    if sent is None:
        return now
    if sent.tzinfo is None:
        sent = sent.replace(tzinfo=UTC)
    if now - _MAX_EVENT_AGE <= sent <= now + _CLOCK_SKEW:
        return sent
    return now


def _optional_principal(request: Request):
    """The signed-in principal, or None; an expired or invalid token only means anonymous."""
    try:
        return get_optional_current_principal(request, request.headers.get("authorization"))
    except HTTPException:
        return None


@router.post("/events", status_code=status.HTTP_204_NO_CONTENT)
def capture_client_events(
    request: Request,
    batch: ClientEventBatch,
    principal=Depends(_optional_principal),
) -> Response:
    posthog_client = getattr(request.app.state, "posthog_client", None)
    if posthog_client is None:
        return Response(status_code=status.HTTP_204_NO_CONTENT)

    now = datetime.now(UTC)
    # Signed in: the request context already carries the account id. Anonymous: the namespaced
    # install id, which can never be an account id (REV-02).
    distinct_id = None if principal is not None else anonymous_distinct_id(batch.install_id)
    for event in batch.events:
        properties = clean_properties(event.name, event.properties)
        if properties is None:
            continue
        posthog_client.capture(
            event.name,
            distinct_id=distinct_id,
            properties=properties,
            timestamp=event_time(event.timestamp, now),
        )
    return Response(status_code=status.HTTP_204_NO_CONTENT)
