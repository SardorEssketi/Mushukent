"""Which client sent a request: ``android``, ``web`` or ``unknown``.

Used only as an analytics dimension (docs/SECURITY.md, "Analytics"); never for authorisation.

New clients send ``X-Client-Platform`` and ``X-App-Version``. Older builds send neither, so the
User-Agent decides: the Android app talks to the API through Dart's own HTTP client
(``Dart/<version> (dart:io)``), while the Flutter web app runs in a browser (``Mozilla/...``).
The raw User-Agent is never stored.
"""

from __future__ import annotations

import re
from collections.abc import Mapping

PLATFORMS = frozenset({"android", "web"})
UNKNOWN = "unknown"
_APP_VERSION = re.compile(r"^\d{1,3}\.\d{1,3}\.\d{1,3}(\+\d{1,6})?$")


def client_platform(headers: Mapping[str, str]) -> str:
    declared = headers.get("x-client-platform", "").strip().casefold()
    if declared in PLATFORMS:
        return declared
    user_agent = headers.get("user-agent", "")
    if user_agent.startswith("Dart/"):
        return "android"
    if user_agent.startswith("Mozilla/"):
        return "web"
    return UNKNOWN


def client_app_version(headers: Mapping[str, str]) -> str | None:
    """The declared app version (``0.2.3+18``), or None when absent or malformed."""
    value = headers.get("x-app-version", "").strip()
    return value if _APP_VERSION.fullmatch(value) else None
