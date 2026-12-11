"""The legal texts must describe what the product actually does (docs/CONTACT_PRIVACY.md).

Guards against the wording drifting back to "public phone numbers" or "no analytics/push" and keeps
the displayed document versions identical across the markdown, the in-app screen and the web page.
"""

from __future__ import annotations

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
PRIVACY_MD = (ROOT / "docs/legal/PRIVACY_POLICY.md").read_text(encoding="utf-8")
TERMS_MD = (ROOT / "docs/legal/TERMS_OF_SERVICE.md").read_text(encoding="utf-8")
SCREEN = (
    ROOT / "frontend/lib/features/legal/presentation/screens/legal_document_screen.dart"
).read_text(encoding="utf-8")
WEB_PRIVACY = (ROOT / "frontend/web/privacy/index.html").read_text(encoding="utf-8")
GUIDELINES_MD = (ROOT / "docs/legal/COMMUNITY_GUIDELINES.md").read_text(encoding="utf-8")
WEB_GUIDELINES = (ROOT / "frontend/web/community-guidelines/index.html").read_text(encoding="utf-8")
STRINGS = (ROOT / "frontend/lib/core/localization/app_strings.dart").read_text(encoding="utf-8")

STALE_PHRASES = (
    "displayed publicly",
    "publicly show",
    "may publicly show",
    "lost-pet phone numbers",
    "contact details when the user explicitly consented to publish",
    "does not include analytics SDKs, advertising SDKs, crash reporting SDKs, push notifications",
    "No analytics, ads, push",
    "нет аналитики, рекламы, push",
    "analitika, reklama, push",
)


def _version(text: str, pattern: str) -> str:
    match = re.search(pattern, text)
    assert match, pattern
    return match.group(1)


def test_no_stale_public_phone_or_no_analytics_claims() -> None:
    for name, text in (
        ("privacy", PRIVACY_MD),
        ("terms", TERMS_MD),
        ("screen", SCREEN),
        ("web", WEB_PRIVACY),
        ("strings", STRINGS),
    ):
        for phrase in STALE_PHRASES:
            assert phrase not in text, (name, phrase)


def test_contact_visibility_is_described_everywhere() -> None:
    for name, text in (("privacy", PRIVACY_MD), ("terms", TERMS_MD), ("screen", SCREEN)):
        assert "signed-in" in text, name
        assert "Contact Owner" in text, name
        assert "older app versions" in text, name
        assert "per day and per week" in text, name
    assert "older app versions" in WEB_PRIVACY
    # The create forms have no consent checkbox any more (the profile phone is the consent);
    # the one-line notice says, in all three languages, that only signed-in users see it.
    assert "Only signed-in users will see your number" in STRINGS
    assert "увидят только вошедшие пользователи" in STRINGS
    assert "faqat tizimga kirganlar ko‘radi" in STRINGS
    assert "contactConsentTitle" not in STRINGS


def test_analytics_and_push_are_disclosed_without_claiming_analytics_are_off() -> None:
    for name, text in (("privacy", PRIVACY_MD), ("screen", SCREEN), ("web", WEB_PRIVACY)):
        assert "PostHog" in text, name
        assert "Firebase Cloud Messaging" in text, name
        assert "only when configured by the operator" in text, name


def test_displayed_versions_match_across_documents() -> None:
    privacy = _version(PRIVACY_MD, r"Version: (\d{4}-\d{2}-\d{2})")
    terms = _version(TERMS_MD, r"Version: (\d{4}-\d{2}-\d{2})")
    assert f"title: 'Privacy Policy',\n  version: '{privacy}'" in SCREEN.replace("\r\n", "\n")
    assert f"title: 'Terms of Service',\n  version: '{terms}'" in SCREEN.replace("\r\n", "\n")
    assert f"Version: {privacy}" in WEB_PRIVACY
    # The backend compares accepted versions with these constants.
    schemas = (ROOT / "backend/app/features/auth/application/schemas.py").read_text(
        encoding="utf-8"
    )
    assert f'CURRENT_TERMS_VERSION = "{terms}"' in schemas
    assert f'CURRENT_PRIVACY_VERSION = "{privacy}"' in schemas


def test_nearby_consent_withdrawal_path_matches_the_app() -> None:
    # The separate "Nearby alert privacy" entry is gone; the switch lives on the notification page.
    for name, text in (("privacy", PRIVACY_MD), ("screen", SCREEN), ("web", WEB_PRIVACY)):
        assert "Profile -> Settings -> Notifications -> Lost pets nearby" in text, name
        assert "Nearby alert privacy" not in text, name


def _markdown_units(markdown: str) -> list[str]:
    """Paragraphs and bullets of a markdown document, each joined onto one line."""
    units: list[str] = []
    for line in markdown.splitlines():
        if not line.strip() or line.startswith("#"):
            units.append("")
        elif line.startswith("- "):
            units.append(line[2:].strip())
        elif units and units[-1]:
            units[-1] += " " + line.strip()
        else:
            units.append(line.strip())
    return [unit for unit in units if unit and not unit.startswith(("Version:", "Public URL:"))]


def test_guidelines_page_carries_the_english_document_unchanged() -> None:
    """PLAN_BATCH3B 0.7: the web page shows the markdown's version and every English line."""
    version = _version(GUIDELINES_MD, r"Version: (\d{4}-\d{2}-\d{2})")
    assert f"Version: {version}" in WEB_GUIDELINES
    assert f"Версия: {version}" in WEB_GUIDELINES
    english = " ".join(WEB_GUIDELINES.split('<section id="english"', 1)[1].split())
    units = _markdown_units(GUIDELINES_MD)
    assert len(units) > 15
    for unit in units:
        assert unit in english, unit
