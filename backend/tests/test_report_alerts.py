"""SEC-05: every new report alerts the ops chat at once, with no report text; child-safety reports
are urgent. The reason labels the app sends are matched in all three languages."""

from __future__ import annotations

import re
import sys
from pathlib import Path

import pytest

from app.features.reports.application import alerts
from app.features.reports.application.alerts import ReportAlerter, reason_category

sys.path.insert(0, str(Path(__file__).parent))
from test_blocking import (  # noqa: E402,F401  (pytest fixtures)
    API,
    client,
    make_post,
    make_user,
    runtime,
)

APP_STRINGS = (
    Path(__file__).resolve().parents[2]
    / "frontend"
    / "lib"
    / "core"
    / "localization"
    / "app_strings.dart"
)
GETTERS = {
    "childSafetyReportReason": "child_safety",
    "inappropriateContentReportReason": "inappropriate",
    "harassmentReportReason": "harassment",
    "spamReportReason": "spam",
}


def _app_labels() -> dict[str, list[str]]:
    """The labels each reason getter returns in Uzbek, Russian and English, read from the app."""
    if not APP_STRINGS.is_file():
        pytest.skip("frontend sources are not checked out")
    source = APP_STRINGS.read_text(encoding="utf-8")
    labels: dict[str, list[str]] = {}
    for getter in GETTERS:
        body = source[source.index(f"String get {getter}") :]
        body = body[: body.index("};")]
        labels[getter] = re.findall(r"=> '([^']+)'", body)
    return labels


def test_every_app_label_in_every_language_has_its_category() -> None:
    labels = _app_labels()
    checked = 0
    for getter, category in GETTERS.items():
        assert len(labels[getter]) == 3, getter  # uz, ru, en
        for label in labels[getter]:
            assert reason_category(label) == category, label
            assert reason_category(f"  {label.upper()} ") == category  # spacing and case
            checked += 1
    assert checked == 12


@pytest.mark.parametrize("reason", [None, "", "Он продаёт котят", "other text", "spam please"])
def test_free_text_and_missing_reasons_are_other(reason) -> None:
    assert reason_category(reason) == "other"


class FakeNotifier:
    enabled = True

    def __init__(self, *, delivered: bool = True, raises: bool = False) -> None:
        self.sent: list[str] = []
        self.delivered = delivered
        self.raises = raises

    def send(self, text: str) -> bool:
        if self.raises:
            raise RuntimeError("telegram down")
        self.sent.append(text)
        return self.delivered


@pytest.fixture()
def notifier(monkeypatch, runtime):
    fake = FakeNotifier()
    monkeypatch.setattr(
        "app.core.dependencies.build_report_alerter",
        lambda settings: ReportAlerter(fake, app_base_url="https://app.example"),
    )
    return fake


def _report(client, reporter, post, reason):
    return client.post(
        f"{API}/reports",
        json={"target_type": "post", "target_id": str(post), "reason": reason},
        headers=reporter.h,
    )


def test_a_child_safety_report_sends_one_urgent_alert_without_its_text(client, runtime, notifier):
    reporter, author = make_user(runtime, "Reporter"), make_user(runtime, "Author")
    post = make_post(runtime, author)

    response = _report(client, reporter, post, "Безопасность детей / эксплуатация")
    assert response.status_code == 201, response.text
    report_id = response.json()["data"]["id"]

    assert len(notifier.sent) == 1
    text = notifier.sent[0]
    assert text.startswith("URGENT child-safety report: post, reason child_safety.")
    assert f"https://app.example/moderation/reports/{report_id}" in text
    for private in ("Безопасность", "Reporter", "Author", str(post)):
        assert private not in text

    # Reporting the same thing again does not alert again.
    assert _report(client, reporter, post, "Безопасность детей / эксплуатация").status_code == 201
    assert len(notifier.sent) == 1


def test_an_other_report_alerts_without_the_typed_text(client, runtime, notifier):
    reporter, author = make_user(runtime, "Reporter"), make_user(runtime, "Author")
    post = make_post(runtime, author)
    assert _report(client, reporter, post, "He sells kittens at 998901234567").status_code == 201
    assert notifier.sent and notifier.sent[0].startswith("New report: post, reason other.")
    assert "998901234567" not in notifier.sent[0] and "kittens" not in notifier.sent[0]


@pytest.mark.parametrize("fake", [FakeNotifier(delivered=False), FakeNotifier(raises=True)])
def test_a_failed_alert_never_affects_the_report(client, runtime, monkeypatch, fake):
    monkeypatch.setattr(
        "app.core.dependencies.build_report_alerter",
        lambda settings: ReportAlerter(fake, app_base_url=""),
    )
    reporter, author = make_user(runtime, "Reporter"), make_user(runtime, "Author")
    response = _report(client, reporter, make_post(runtime, author), "Spam")
    assert response.status_code == 201, response.text


def test_alerts_are_off_without_a_bot_or_when_ops_alerts_are_disabled() -> None:
    from app.core.config import Settings

    assert (
        alerts.build_report_alerter(Settings(TELEGRAM_BOT_TOKEN="", TELEGRAM_OPS_CHAT_ID="1"))
        is None
    )
    assert (
        alerts.build_report_alerter(
            Settings(TELEGRAM_BOT_TOKEN="t", TELEGRAM_OPS_CHAT_ID="1", OPS_ALERTS_ENABLED=False)
        )
        is None
    )
    assert alerts.build_report_alerter(Settings(TELEGRAM_BOT_TOKEN="t", TELEGRAM_OPS_CHAT_ID="1"))
