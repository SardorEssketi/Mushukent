"""Open Graph link previews for shared publication links (docs/LINK_PREVIEWS.md).

Messenger crawlers (Telegram, WhatsApp, ...) get a tiny HTML page with og: tags instead of the
Flutter shell. The page is built only from what an anonymous visitor may see, and only from
structured fields: the cat or pet name, the post kind and status, a Forum topic's title and the
first photo. Descriptions, contacts, coordinates and addresses never appear: free text may hold a
phone number, and the place of a lost pet is not for every chat the link is forwarded to.
"""

from __future__ import annotations

import re
from dataclasses import dataclass
from html import escape

from app.features.adoption_posts.application.schemas import AdoptionPostResponse
from app.features.forum.schemas import ForumTopicResponse
from app.features.lost_pets.application.schemas import LostPetResponse
from app.features.posts.application.schemas import PostResponse
from app.infrastructure.db.enums import PostKind

SITE_NAME = "Mushukistan"
# The homepage's Russian social image (website/src/social-ru.png, 1200x630). The website build
# names it by the first 12 hex digits of its SHA-256; a test fails when the file changes.
DEFAULT_IMAGE_PATH = "/landing-assets/social-ru.d90be9f25db1.png"
DEFAULT_IMAGE_SIZE = (1200, 630)

GENERIC_DESCRIPTION = (
    "Находите кошек поблизости, помогайте искать потерявшихся питомцев, находите "
    "ветеринарные услуги и общайтесь с любителями животных в Узбекистане."
)
NAME_LIMIT = 60
TITLE_LIMIT = 100


@dataclass(frozen=True, slots=True)
class LinkPreview:
    title: str
    description: str
    url: str
    image_url: str
    image_size: tuple[int, int] | None
    og_type: str = "article"


def _clip(text: str | None, limit: int) -> str:
    """User text on one line, at most ``limit`` characters ("…" when cut)."""
    value = re.sub(r"\s+", " ", text or "").strip()
    if len(value) <= limit:
        return value
    return value[: limit - 1].rstrip() + "…"


def _absolute(base_url: str, url: str | None) -> str | None:
    """An absolute http(s) URL for ``url``, or None (local storage serves "/media/...")."""
    if not url:
        return None
    if url.startswith(("https://", "http://")):
        return url
    if url.startswith("/") and not url.startswith("//"):
        return base_url + url
    return None


def _preview(
    base_url: str, path: str, title: str, description: str, photo_url: str | None
) -> LinkPreview:
    image = _absolute(base_url, photo_url)
    return LinkPreview(
        title=title,
        description=description,
        url=f"{base_url}{path}",
        image_url=image or base_url + DEFAULT_IMAGE_PATH,
        image_size=None if image else DEFAULT_IMAGE_SIZE,
    )


def generic_preview(base_url: str) -> LinkPreview:
    """The same card for a missing, hidden, removed or invalid publication."""
    return LinkPreview(
        title=SITE_NAME,
        description=GENERIC_DESCRIPTION,
        url=f"{base_url}/",
        image_url=base_url + DEFAULT_IMAGE_PATH,
        image_size=DEFAULT_IMAGE_SIZE,
        og_type="website",
    )


def post_preview(base_url: str, post: PostResponse) -> LinkPreview:
    name = _clip(post.cat.name, NAME_LIMIT)
    if post.kind == PostKind.NEEDS_HELP:
        title = f"Кошке нужна помощь: {name}" if name else "Кошке нужна помощь"
        description = "Откройте пост в Mushukistan, чтобы узнать, чем помочь."
    else:
        title = name or "Кошка на Mushukistan"
        description = "Пост о кошке в Mushukistan, сообществе любителей кошек Ташкента."
    photo = post.photo_urls[0] if post.photo_urls else post.photo_url
    return _preview(base_url, f"/posts/{post.id}", title, description, photo)


def lost_pet_preview(base_url: str, item: LostPetResponse) -> LinkPreview:
    name = _clip(item.pet_name, NAME_LIMIT)
    if item.is_resolved:
        title = f"Питомец нашёлся: {name}"
        description = "Объявление о пропаже закрыто: питомец нашёлся."
    else:
        title = f"Пропал питомец: {name}"
        description = "Помогите найти питомца. Объявление о пропаже в Mushukistan."
    photo = item.photo_urls[0] if item.photo_urls else item.photo_url
    return _preview(base_url, f"/lost-pets/{item.id}", title, description, photo)


def adoption_preview(base_url: str, item: AdoptionPostResponse) -> LinkPreview:
    name = _clip(item.pet_name, NAME_LIMIT)
    if item.is_resolved:
        title = f"{name}: нашёл новый дом"
        description = "Объявление о пристройстве закрыто."
    else:
        title = f"{name} ищет дом"
        description = "Объявление о пристройстве в Mushukistan."
    photo = item.photo_urls[0] if item.photo_urls else item.photo_url
    return _preview(base_url, f"/adoption-posts/{item.id}", title, description, photo)


def forum_topic_preview(base_url: str, topic: ForumTopicResponse) -> LinkPreview:
    title = _clip(topic.title, TITLE_LIMIT) or "Тема на форуме"
    photo = topic.photos[0].photo_url if topic.photos else topic.thumb_url
    return _preview(
        base_url, f"/forum/topics/{topic.id}", title, "Тема на форуме Mushukistan.", photo
    )


def render(preview: LinkPreview) -> str:
    """The HTML page. Every value is escaped; nothing else from the publication is used."""
    title, description = escape(preview.title), escape(preview.description)
    url, image = escape(preview.url), escape(preview.image_url)
    size = (
        f'<meta property="og:image:width" content="{preview.image_size[0]}">\n'
        f'<meta property="og:image:height" content="{preview.image_size[1]}">\n'
        if preview.image_size
        else ""
    )
    return (
        "<!DOCTYPE html>\n"
        '<html lang="ru">\n<head>\n<meta charset="utf-8">\n'
        f"<title>{title}</title>\n"
        '<meta name="robots" content="noindex">\n'
        f'<meta name="description" content="{description}">\n'
        f'<link rel="canonical" href="{url}">\n'
        f'<meta property="og:site_name" content="{SITE_NAME}">\n'
        '<meta property="og:locale" content="ru_RU">\n'
        f'<meta property="og:type" content="{preview.og_type}">\n'
        f'<meta property="og:title" content="{title}">\n'
        f'<meta property="og:description" content="{description}">\n'
        f'<meta property="og:url" content="{url}">\n'
        f'<meta property="og:image" content="{image}">\n'
        f"{size}"
        '<meta name="twitter:card" content="summary_large_image">\n'
        "</head>\n<body>\n"
        f'<p><a href="{url}">{title}</a></p>\n'
        "</body>\n</html>\n"
    )
