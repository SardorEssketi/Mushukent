"""Why a moderator removed a publication (QA P9, migration 0041).

The categories match the report form (child safety, inappropriate content, harassment, spam,
other), so a removal through a report keeps the reporter's category. The app shows the
localized category to the owner; the free-text report reason is never shown to them.
"""

from enum import StrEnum


class RemovalReason(StrEnum):
    CHILD_SAFETY = "child_safety"
    INAPPROPRIATE = "inappropriate"
    HARASSMENT = "harassment"
    SPAM = "spam"
    OTHER = "other"
