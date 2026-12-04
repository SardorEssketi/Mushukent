from __future__ import annotations

from enum import StrEnum


class CatStatus(StrEnum):
    HEALTHY = "healthy"
    INJURED = "injured"
    NEEDS_HELP = "needs_help"
    ADOPTED = "adopted"
    UNKNOWN = "unknown"
    FEED = "feed"


class PostKind(StrEnum):
    """The user-facing purpose of an observation post."""

    OBSERVATION = "observation"
    NEEDS_HELP = "needs_help"


class ReportTargetType(StrEnum):
    POST = "post"
    COMMENT = "comment"
    USER = "user"
    CAT = "cat"
    LOST_PET = "lost_pet"
    ADOPTION_POST = "adoption_post"
    FORUM_TOPIC = "forum_topic"


class ReportStatus(StrEnum):
    OPEN = "open"
    RESOLVED = "resolved"
    DISMISSED = "dismissed"


class LeaderboardType(StrEnum):
    MOST_ACTIVE = "most_active"
    MOST_POPULAR = "most_popular"
    TOP_HELPERS = "top_helpers"


class PlaceCategory(StrEnum):
    PET_SHOP = "pet_shop"
    VETERINARY = "veterinary"
    VETERINARY_PHARMACY = "veterinary_pharmacy"
    SHELTER = "shelter"


class PlaceSource(StrEnum):
    OSM = "osm"
    MANUAL = "manual"


class ForumCategory(StrEnum):
    """The fixed Forum categories (ADR-0026). The client shows localized labels."""

    HEALTH = "health"
    FOOD_CARE = "food_care"
    BEHAVIOR = "behavior"
    STREET_CATS = "street_cats"
    ABOUT_APP = "about_app"
