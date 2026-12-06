"""Telegram alert to the ops chat for every new report (SEC-05).

The app sends the reason as the label the reporter picked, in the app's language, or free text for
"Other". The four fixed labels in Russian, Uzbek and English are matched to a category here, so the
alert works for every installed app version without a client change. The alert carries the target
type, the category and a link to the report in the moderation screen: never the reporter's text,
names or any content. Child-safety reports are marked urgent. A failed alert never affects the
report, which is already saved; the failure is logged without content.
"""

from __future__ import annotations

from uuid import UUID

from structlog import get_logger

from app.core.config import Settings
from app.core.ops_metrics import TelegramOpsNotifier

logger = get_logger(__name__)

CHILD_SAFETY = "child_safety"
INAPPROPRIATE = "inappropriate"
HARASSMENT = "harassment"
SPAM = "spam"
OTHER = "other"

# The app's labels (frontend/lib/core/localization/app_strings.dart), unchanged since release.
_LABELS = {
    CHILD_SAFETY: (
        "Child safety / exploitation",
        "Безопасность детей / эксплуатация",
        "Bolalar xavfsizligi / ekspluatatsiya",
    ),
    INAPPROPRIATE: ("Inappropriate content", "Неприемлемый контент", "Nomaqbul kontent"),
    HARASSMENT: ("Harassment or abuse", "Травля или оскорбления", "Tazyiq yoki haqorat"),
    SPAM: ("Spam", "Спам"),
}


def _normalized(text: str) -> str:
    return " ".join(text.split()).casefold()


_CATEGORY_BY_LABEL = {
    _normalized(label): category for category, labels in _LABELS.items() for label in labels
}


def reason_category(reason: str | None) -> str:
    """The category of a report reason; free text ("Other") and no reason are ``other``."""
    if not reason:
        return OTHER
    return _CATEGORY_BY_LABEL.get(_normalized(reason), OTHER)


class ReportAlerter:
    def __init__(self, notifier: TelegramOpsNotifier, *, app_base_url: str) -> None:
        self._notifier = notifier
        self._app_base_url = app_base_url.rstrip("/")

    @property
    def enabled(self) -> bool:
        return self._notifier.enabled

    def message(self, *, report_id: UUID, target_type: str, category: str) -> str:
        head = "URGENT child-safety report" if category == CHILD_SAFETY else "New report"
        lines = [f"{head}: {target_type}, reason {category}."]
        if self._app_base_url:
            lines.append(f"{self._app_base_url}/moderation/reports/{report_id}")
        if category == CHILD_SAFETY:
            lines.append("Review now; remove the content if it is confirmed.")
        return "\n".join(lines)

    def notify(self, *, report_id: UUID, target_type: str, category: str) -> None:
        """Send one alert; never raises."""
        try:
            delivered = self._notifier.send(
                self.message(report_id=report_id, target_type=target_type, category=category)
            )
        except Exception as exc:
            logger.warning("report_alert_failed", error_type=type(exc).__name__)
            return
        if not delivered:
            logger.warning("report_alert_not_delivered", report_id=str(report_id))


def build_report_alerter(settings: Settings) -> ReportAlerter | None:
    """The ops chat (else the feedback chat), as for the other ops alerts; None when off."""
    if not settings.ops_alerts_enabled:
        return None
    notifier = TelegramOpsNotifier(
        bot_token=settings.telegram_bot_token,
        chat_id=settings.telegram_ops_chat_id or settings.telegram_feedback_chat_id,
    )
    if not notifier.enabled:
        return None
    return ReportAlerter(notifier, app_base_url=settings.public_app_base_url)
