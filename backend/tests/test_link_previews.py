"""Link previews for messenger crawlers (docs/LINK_PREVIEWS.md).

Policy under test: GET /link-preview/{kind}/{id} answers 200 with a small Open Graph page built
only from what an anonymous visitor may see, from structured fields only. Anything an anonymous
visitor cannot open (missing, deleted, not public, removed cat, suspended author, invalid id) gets
one and the same generic card. Contacts, coordinates and free text never appear. The token is
ignored, so the answer is the same for everyone and cacheable.
"""

from __future__ import annotations

import hashlib
import re
import sys
from datetime import UTC, datetime
from pathlib import Path
from uuid import UUID, uuid4

import pytest
from geoalchemy2.elements import WKTElement

from app.features.link_previews.previews import DEFAULT_IMAGE_PATH, DEFAULT_IMAGE_SIZE
from app.infrastructure.db.models import schema

sys.path.insert(0, str(Path(__file__).parent))
from test_blocking import (  # noqa: E402,F401  (pytest fixtures)
    API,
    Person,
    client,
    make_adoption,
    make_cat,
    make_lost_pet,
    make_post,
    make_user,
    runtime,
)

BASE = "https://mushukistan.example"
PHONE = "+998901234567"
SECRET_PHONE = "+998 97 765 43 21"
TELEGRAM = "secret_owner_tg"
META = re.compile(r'<meta (?:property|name)="([^"]+)" content="([^"]*)">')


@pytest.fixture()
def site(runtime, monkeypatch):
    monkeypatch.setattr(runtime.settings, "public_app_base_url", BASE + "/")
    return runtime


def preview(client, kind: str, item_id, headers: dict[str, str] | None = None):
    response = client.get(f"{API}/link-preview/{kind}/{item_id}", headers=headers or {})
    assert response.status_code == 200, response.text
    return response


def meta(response) -> dict[str, str]:
    return dict(META.findall(response.text))


def generic(client) -> str:
    return preview(client, "posts", uuid4()).text


def name_cat(runtime, post_id: UUID, name: str | None) -> None:
    with runtime.manager.session_scope() as session:
        post = session.get(schema.Post, post_id)
        session.get(schema.Cat, post.cat_id).name = name


def make_topic(runtime, author: Person, title: str = "Чихает кошка", photo: bool = True) -> UUID:
    with runtime.manager.session_scope() as session:
        topic = schema.ForumTopic(
            user_id=author.id,
            category="health",
            title=title,
            body=f"Позвоните {SECRET_PHONE}",
        )
        session.add(topic)
        session.flush()
        if photo:
            session.add(
                schema.ForumTopicPhoto(
                    topic_id=topic.id,
                    photo_url="https://example.com/f.jpg",
                    thumb_url="https://example.com/ft.jpg",
                    position=0,
                )
            )
        return topic.id


def update(runtime, model, item_id: UUID, **values) -> None:
    with runtime.manager.session_scope() as session:
        row = session.get(model, item_id)
        for key, value in values.items():
            setattr(row, key, value)


def test_cat_post_preview(client, site):
    author = make_user(site, "Author")
    post_id = make_post(site, author, description=f"Звоните {SECRET_PHONE}")
    name_cat(site, post_id, "Барсик")

    response = preview(client, "posts", post_id)
    tags = meta(response)
    assert tags["og:title"] == "Барсик"
    assert tags["og:site_name"] == "Mushukistan"
    assert tags["og:type"] == "article"
    assert tags["og:url"] == f"{BASE}/posts/{post_id}"
    assert tags["og:image"] == "https://example.com/p.jpg"
    assert "og:image:width" not in tags  # unknown for an uploaded photo
    assert tags["og:description"]
    assert tags["twitter:card"] == "summary_large_image"
    assert tags["robots"] == "noindex"
    assert "<title>Барсик</title>" in response.text
    assert f'<link rel="canonical" href="{BASE}/posts/{post_id}">' in response.text
    assert f'<a href="{BASE}/posts/{post_id}">Барсик</a>' in response.text
    assert SECRET_PHONE not in response.text and "Звоните" not in response.text


def test_unnamed_cat_and_needs_help_titles(client, site):
    author = make_user(site, "Author")
    unnamed = make_post(site, author)
    name_cat(site, unnamed, None)
    assert meta(preview(client, "posts", unnamed))["og:title"] == "Кошка на Mushukistan"

    help_named = make_post(site, author, kind="needs_help")
    name_cat(site, help_named, "Мурка")
    assert meta(preview(client, "posts", help_named))["og:title"] == "Кошке нужна помощь: Мурка"
    help_unnamed = make_post(site, author, kind="needs_help")
    name_cat(site, help_unnamed, None)
    assert meta(preview(client, "posts", help_unnamed))["og:title"] == "Кошке нужна помощь"


def test_lost_pet_preview_never_shows_contacts_place_or_text(client, site):
    owner = make_user(site, "Owner")
    lost_id = make_lost_pet(site, owner, name="Рекс")
    update(
        site,
        schema.LostPet,
        lost_id,
        owner_telegram_username=TELEGRAM,
        additional_info=f"Рыжий, звоните {SECRET_PHONE}, ул. Навои 5",
        last_seen_location=WKTElement("POINT(69.2401 41.2995)", srid=4326),
    )

    response = preview(client, "lost-pets", lost_id)
    tags = meta(response)
    assert tags["og:title"] == "Пропал питомец: Рекс"
    assert tags["og:url"] == f"{BASE}/lost-pets/{lost_id}"
    assert tags["og:image"] == "https://example.com/l.jpg"
    for leak in (PHONE, "998901234567", SECRET_PHONE, TELEGRAM, "Навои", "Рыжий", "69.24", "41.29"):
        assert leak not in response.text, leak

    update(site, schema.LostPet, lost_id, is_resolved=True)
    assert meta(preview(client, "lost-pets", lost_id))["og:title"] == "Питомец нашёлся: Рекс"


def test_adoption_preview(client, site):
    owner = make_user(site, "Owner")
    adoption_id = make_adoption(site, owner, name="Снежок")
    update(
        site,
        schema.AdoptionPost,
        adoption_id,
        owner_telegram_username=TELEGRAM,
        additional_info=f"Привит. Тел. {SECRET_PHONE}",
    )

    response = preview(client, "adoption-posts", adoption_id)
    tags = meta(response)
    assert tags["og:title"] == "Снежок ищет дом"
    assert tags["og:url"] == f"{BASE}/adoption-posts/{adoption_id}"
    assert tags["og:image"] == "https://example.com/a.jpg"
    for leak in (PHONE, SECRET_PHONE, TELEGRAM, "Привит"):
        assert leak not in response.text, leak

    update(site, schema.AdoptionPost, adoption_id, is_resolved=True)
    assert meta(preview(client, "adoption-posts", adoption_id))["og:title"] == (
        "Снежок: нашёл новый дом"
    )


def test_forum_topic_preview_and_default_image(client, site):
    author = make_user(site, "Author")
    with_photo = make_topic(site, author)
    response = preview(client, "forum-topics", with_photo)
    tags = meta(response)
    assert tags["og:title"] == "Чихает кошка"
    assert tags["og:url"] == f"{BASE}/forum/topics/{with_photo}"
    assert tags["og:image"] == "https://example.com/f.jpg"
    assert SECRET_PHONE not in response.text and "Позвоните" not in response.text

    without_photo = make_topic(site, author, photo=False)
    tags = meta(preview(client, "forum-topics", without_photo))
    assert tags["og:image"] == BASE + DEFAULT_IMAGE_PATH
    assert (tags["og:image:width"], tags["og:image:height"]) == tuple(
        str(n) for n in DEFAULT_IMAGE_SIZE
    )


def test_a_relative_media_url_becomes_absolute(client, site):
    author = make_user(site, "Author")
    post_id = make_post(site, author)
    update(site, schema.Post, post_id, photo_url="/media/posts/original/p.jpg")
    assert meta(preview(client, "posts", post_id))["og:image"] == (
        f"{BASE}/media/posts/original/p.jpg"
    )


def test_forum_title_is_escaped_and_cut(client, site):
    author = make_user(site, "Author")
    # 112 characters: the database allows 120, the preview keeps 100.
    evil = '<script>alert(1)</script>"><img src=x onerror=alert(2)> & ' + "я" * 50
    topic_id = make_topic(site, author, title=evil)

    text = preview(client, "forum-topics", topic_id).text
    assert "<script>" not in text and "<img" not in text and 'onerror=alert(2)>"' not in text
    assert "&lt;script&gt;alert(1)&lt;/script&gt;&quot;&gt;&lt;img" in text
    assert "&amp;" in text
    title = meta(preview(client, "forum-topics", topic_id))["og:title"]
    assert len(title) <= 100 + 60 and title.endswith("…")  # escaped entities add length


def test_everything_an_anonymous_visitor_cannot_open_gets_one_generic_card(client, site):
    author, moderator = make_user(site, "Author"), make_user(site, "Mod", moderator=True)
    card = generic(client)
    assert meta(preview(client, "posts", uuid4()))["og:title"] == "Mushukistan"
    assert meta(preview(client, "posts", uuid4()))["og:url"] == f"{BASE}/"
    assert meta(preview(client, "posts", uuid4()))["og:type"] == "website"

    deleted = make_post(site, author)
    update(site, schema.Post, deleted, deleted_at=datetime.now(UTC))
    private = make_post(site, author)
    update(site, schema.Post, private, is_public=False)
    removed_cat = make_post(site, author)
    with site.manager.session_scope() as session:
        post = session.get(schema.Post, removed_cat)
        session.get(schema.Cat, post.cat_id).deleted_at = datetime.now(UTC)
    merged_cat = make_post(site, author)
    target_cat = make_cat(site, author)
    with site.manager.session_scope() as session:
        post = session.get(schema.Post, merged_cat)
        session.get(schema.Cat, post.cat_id).merged_into = target_cat
    deleted_lost = make_lost_pet(site, author)
    update(site, schema.LostPet, deleted_lost, deleted_at=datetime.now(UTC))
    private_adoption = make_adoption(site, author)
    update(site, schema.AdoptionPost, private_adoption, is_public=False)
    deleted_topic = make_topic(site, author)
    update(site, schema.ForumTopic, deleted_topic, deleted_at=datetime.now(UTC))

    hidden = [
        ("posts", deleted),
        ("posts", private),
        ("posts", removed_cat),
        ("posts", merged_cat),
        ("lost-pets", deleted_lost),
        ("adoption-posts", private_adoption),
        ("forum-topics", deleted_topic),
        ("lost-pets", uuid4()),
        ("adoption-posts", uuid4()),
        ("forum-topics", uuid4()),
        ("posts", "not-a-uuid"),
        ("lost-pets", "123"),
        ("forum-topics", "%3Cscript%3E"),
    ]
    for kind, item_id in hidden:
        # A token, even the author's or a moderator's, changes nothing: the card is for everyone.
        for headers in ({}, {"Authorization": f"Bearer {author.token}"}, moderator.h):
            assert preview(client, kind, item_id, headers).text == card, (kind, item_id)


def test_a_suspended_authors_publications_get_the_generic_card(client, site):
    author = make_user(site, "Author")
    content = {
        "posts": make_post(site, author),
        "lost-pets": make_lost_pet(site, author),
        "adoption-posts": make_adoption(site, author),
        "forum-topics": make_topic(site, author),
    }
    card = generic(client)
    for kind, item_id in content.items():
        assert preview(client, kind, item_id).text != card, kind

    update(site, schema.User, author.id, suspended_at=datetime.now(UTC), is_active=False)
    for kind, item_id in content.items():
        assert preview(client, kind, item_id).text == card, kind


def test_headers_and_no_auth(client, site):
    author = make_user(site, "Author")
    post_id = make_post(site, author)
    for headers in ({}, author.h, {"Authorization": "Bearer not-a-valid-token"}):
        response = preview(client, "posts", post_id, headers)
        assert response.headers["content-type"] == "text/html; charset=utf-8"
        assert response.headers["cache-control"] == "public, max-age=300"
        assert "set-cookie" not in response.headers
        assert "vary" not in response.headers or "authorization" not in (
            response.headers["vary"].lower()
        )
    # The generic card is cacheable too.
    response = preview(client, "posts", "nope")
    assert response.headers["cache-control"] == "public, max-age=300"


def test_the_default_image_is_the_homepage_social_image() -> None:
    """The website build names landing assets by the first 12 hex digits of their SHA-256."""
    image = Path(__file__).resolve().parents[2] / "website" / "src" / "social-ru.png"
    data = image.read_bytes()
    digest = hashlib.sha256(data).hexdigest()[:12]
    assert DEFAULT_IMAGE_PATH == f"/landing-assets/social-ru.{digest}.png"
    width, height = int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")
    assert (width, height) == DEFAULT_IMAGE_SIZE
