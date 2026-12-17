"""PostHog data minimisation: no email, name, phone, Telegram or free text leaves the server.

See docs/SECURITY.md ("Analytics") and docs/legal/PRIVACY_POLICY.md.
"""

from __future__ import annotations

import ast
from pathlib import Path
from types import SimpleNamespace
from uuid import uuid4

import pytest

import app.core.analytics as analytics_module
from app.api.v1.routes.auth import _identify_authenticated_user
from app.core.analytics import Analytics
from app.core.config import Settings
from app.features.auth.domain.models import AuthUser

APP_DIR = Path(__file__).resolve().parents[1] / "app"
EMAIL = "private.person@example.com"
NAME = "Private Person"
PHONE = "+998901234567"
TELEGRAM = "private_handle"
# Property names that may be attached to events. Anything else needs a privacy review.
ALLOWED_EVENT_PROPERTIES = {
    "photo_count",
    "comment_target",
    # Likes (ADR-0032): the kind of item liked, a fixed set.
    "like_target",
    "login_method",
    # Forum (ADR-0026): a fixed category key and a boolean, never text.
    "category",
    "is_reply_to_reply",
    # Registration funnel: sign-up method ("password" / "google") and interface language.
    "method",
    "language",
    "signup_method",
    # Links the pre-sign-in install id (a random UUID) to the account.
    "$anon_distinct_id",
    # Worker push_sent: the notification kind (a fixed set).
    "kind",
}


class RecordingClient:
    def __init__(self) -> None:
        self.calls: list[tuple[str, tuple, dict]] = []

    def capture(self, *args, **kwargs):
        self.calls.append(("capture", args, kwargs))

    def set(self, *args, **kwargs):
        self.calls.append(("set", args, kwargs))


def _request(client):
    return SimpleNamespace(app=SimpleNamespace(state=SimpleNamespace(posthog_client=client)))


def _user() -> AuthUser:
    return AuthUser(
        id=uuid4(),
        email=EMAIL,
        password_hash="hash",
        name=NAME,
        phone_number=PHONE,
        telegram_username=TELEGRAM,
        preferred_language="ru",
        bio="private bio text",
    )


def test_identifying_a_user_sends_no_personal_data() -> None:
    client = RecordingClient()
    user = _user()
    _identify_authenticated_user(
        _request(client), user, event="user_logged_in", properties={"login_method": "password"}
    )
    sent = repr(client.calls)
    for secret in (EMAIL, NAME, PHONE, TELEGRAM, "private bio text", "hash"):
        assert secret not in sent, secret
    (set_call,) = [call for call in client.calls if call[0] == "set"]
    assert set_call[2]["distinct_id"] == str(user.id)
    assert set(set_call[2]["properties"]) == {
        "preferred_language",
        "is_moderator",
        "$internal_or_test_user",
    }


def test_identification_without_analytics_is_a_no_op() -> None:
    _identify_authenticated_user(_request(None), _user(), event="user_logged_in")


def test_exception_autocapture_and_geoip_are_off(monkeypatch: pytest.MonkeyPatch) -> None:
    seen: dict[str, object] = {}

    class Capturing:
        def __init__(self, **kwargs) -> None:
            seen.update(kwargs)

        def shutdown(self) -> None:
            pass

        def flush(self) -> None:
            pass

    monkeypatch.setattr("posthog.Posthog", Capturing)
    monkeypatch.setattr(analytics_module, "configure_posthog_log_export", lambda *a: _Quiet())
    monkeypatch.setattr(analytics_module, "shutdown_posthog_log_export", lambda: None)
    analytics = Analytics()
    analytics.start(
        Settings(POSTHOG_PROJECT_TOKEN="phc_x", POSTHOG_HOST="https://eu.i.posthog.com")
    )
    analytics.stop()
    assert seen["enable_exception_autocapture"] is False
    assert seen["disable_geoip"] is True


class _Quiet:
    def info(self, *args, **kwargs) -> None:
        pass


def test_every_capture_call_in_the_codebase_uses_only_allowed_properties() -> None:
    """A new event property must be added to ALLOWED_EVENT_PROPERTIES on purpose."""
    checked = 0
    for path in APP_DIR.rglob("*.py"):
        for node in ast.walk(ast.parse(path.read_text(encoding="utf-8"))):
            if not (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)):
                continue
            if node.func.attr not in {"capture", "set", "set_once"}:
                continue
            owner = ast.unparse(node.func.value)
            if "posthog" not in owner:
                continue
            checked += 1
            for keyword in node.keywords:
                if keyword.arg != "properties":
                    continue
                if isinstance(keyword.value, ast.Dict):
                    keys = {
                        key.value for key in keyword.value.keys if isinstance(key, ast.Constant)
                    }
                    assert keys <= ALLOWED_EVENT_PROPERTIES | {
                        "preferred_language",
                        "is_moderator",
                    }, (path.name, keys)
                else:
                    # Dynamic properties are only allowed where they are the audited helper's own,
                    # or the client-event whitelist (tested in test_analytics_funnel.py).
                    audited = path.relative_to(APP_DIR).as_posix()
                    assert audited in {
                        "api/v1/routes/auth.py",
                        "api/v1/routes/analytics.py",
                    }, (audited, ast.unparse(keyword.value))
    assert checked > 10


def test_posthog_log_export_only_carries_the_health_check() -> None:
    users = [
        path.name
        for path in APP_DIR.rglob("*.py")
        if "get_posthog_logger" in path.read_text(encoding="utf-8")
        and path.name not in {"posthog_logging.py"}
    ]
    assert users == ["health.py"]


# Client-event properties: closed sets, booleans or our own campaign slugs, never free text.
CLIENT_EVENT_PROPERTIES = {
    "first_open",
    "src",
    "post_type",
    "step",
    "type",
    # Batch 1 retention events (ADR-0027): closed sets and booleans.
    "reason",
    "category",
    "context",
    "accepted",
    "granted",
    "trigger",
    "method",
    # Share (PLAN_BATCH3B 0.3): closed sets.
    "target",
    "channel",
}


def test_client_event_whitelist_only_carries_reviewed_properties() -> None:
    from app.api.v1.routes.analytics import EVENT_WHITELIST

    names = {name for validators in EVENT_WHITELIST.values() for name in validators}
    assert names <= CLIENT_EVENT_PROPERTIES, names - CLIENT_EVENT_PROPERTIES


def test_client_events_drop_personal_data_and_free_text() -> None:
    from app.api.v1.routes.analytics import clean_properties

    hostile = {
        "src": "Call +998901234567",
        "post_type": "cat",
        "email": EMAIL,
        "name": NAME,
        "lat": "41.3111",
        "text": "private bio text",
        "type": "comment",
    }
    assert clean_properties("post_create_started", hostile) == {"post_type": "cat"}
    assert clean_properties("app_opened", hostile) == {}
    assert clean_properties("notification_opened", hostile) == {"type": "comment"}
    assert clean_properties("$identify", hostile) is None


@pytest.mark.parametrize(
    ("event", "properties", "kept"),
    [
        (
            "post_publish_failed",
            {"post_type": "forum_topic", "reason": "Phone +998901234567 rejected"},
            {"post_type": "forum_topic"},
        ),
        ("forum_topic_viewed", {"category": "health", "title": "My cat"}, {"category": "health"}),
        ("forum_topic_viewed", {"category": "Health problems"}, {}),
        (
            "push_permission_answered",
            {"context": "comment", "accepted": True, "granted": "yes"},
            {"context": "comment", "accepted": True},
        ),
        ("push_permission_prompted", {"context": "adoption_post"}, {"context": "adoption_post"}),
        ("auth_gate_shown", {"trigger": "/forum/topics/123"}, {}),
        ("sign_up_started", {"method": "google", "email": EMAIL}, {"method": "google"}),
        ("verification_shown", {"email": EMAIL}, {}),
        (
            "content_shared",
            {"target": "lost_pet", "channel": "system", "id": "abc", "app": "Telegram"},
            {"target": "lost_pet", "channel": "system"},
        ),
        ("content_shared", {"target": "profile", "channel": "viber"}, {}),
        (
            "content_shared",
            {"target": "post", "channel": "instagram_story"},
            {"target": "post", "channel": "instagram_story"},
        ),
        ("content_shared", {"target": "post", "channel": "Instagram"}, {"target": "post"}),
        (
            "share_opened",
            {"target": "forum_topic", "id": "abc", "text": "Call +998901234567"},
            {"target": "forum_topic"},
        ),
        ("share_opened", {"target": "/lost-pets/abc"}, {}),
        (
            "share_target_selected",
            {"target": "adoption_post", "channel": "telegram", "url": "https://t.me/x"},
            {"target": "adoption_post", "channel": "telegram"},
        ),
        (
            "share_target_selected",
            {"target": "lost_pet", "channel": "whatsapp", "phone": "+998901234567"},
            {"target": "lost_pet", "channel": "whatsapp"},
        ),
        ("share_target_selected", {"target": "lost_pet", "channel": "sms"}, {"target": "lost_pet"}),
    ],
)
def test_retention_events_keep_only_known_values(event, properties, kept) -> None:
    from app.api.v1.routes.analytics import clean_properties

    assert clean_properties(event, properties) == kept
