"""Focused checks of the generated public site and integration contract."""

from __future__ import annotations

import hashlib
import json
import struct
import re
import unittest
import xml.etree.ElementTree as ET
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import urlparse

from build import CONTENT, OUT, PLAY_URL, ROOT, favicon_ico, main


class Tags(HTMLParser):
    def __init__(self) -> None:
        super().__init__()
        self.tags: list[tuple[str, dict[str, str]]] = []
        self.text: list[str] = []
        self.ld_json: list[str] = []
        self._json = False

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        values = dict(attrs)
        self.tags.append((tag, values))
        if tag == "script" and values.get("type") == "application/ld+json":
            self._json = True

    def handle_endtag(self, tag: str) -> None:
        if tag == "script":
            self._json = False

    def handle_data(self, data: str) -> None:
        if self._json:
            self.ld_json.append(data)
        else:
            self.text.append(data)

    def all(self, tag: str) -> list[dict[str, str]]:
        return [attrs for name, attrs in self.tags if name == tag]


class SiteBuildTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        main()

    def test_localized_html_is_complete_without_js(self) -> None:
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                document = page.read_text(encoding="utf-8")
                parsed = Tags()
                parsed.feed(document)
                self.assertEqual(parsed.all("html")[0]["lang"], lang)
                self.assertEqual(len(parsed.all("h1")), 1)
                self.assertEqual(len(parsed.all("h2")), 4)
                text = " ".join(parsed.text)
                self.assertIn("".join(content["hero"]), "".join(parsed.text))
                for key in ("intro", "statuses_title", "how_title", "forum_title", "forum_body", "closing_title", "card_body"):
                    self.assertIn(content[key], text)
                self.assertNotIn("flutter_bootstrap.js", document)
                self.assertNotIn('class="about-rule"', document)
                self.assertEqual(len(parsed.all("nav")), 3)

    def test_metadata_and_assets(self) -> None:
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                document = page.read_text(encoding="utf-8")
                parsed = Tags()
                parsed.feed(document)
                canonical = next(a["href"] for a in parsed.all("link") if a.get("rel") == "canonical")
                self.assertEqual(canonical, "https://mushukistan.uz" + ("/" if lang == "ru" else f"/{lang}/"))
                alternates = {a["hreflang"]: a["href"] for a in parsed.all("link") if a.get("rel") == "alternate"}
                self.assertEqual(set(alternates), {"en", "ru", "uz", "x-default"})
                self.assertEqual(len(parsed.all("title")), 1)
                self.assertIn(content["title"].split(" — ")[0], document)
                meta = {a.get("name"): a.get("content") for a in parsed.all("meta")}
                self.assertEqual(meta["description"], content["description"])
                self.assertEqual(meta["twitter:card"], "summary_large_image")
                properties = {a.get("property"): a.get("content") for a in parsed.all("meta")}
                self.assertEqual(properties["og:image:alt"], content["footer_tag"])
                self.assertIn(f"social-{lang}.", properties["og:image"])
                self.assertTrue((OUT / properties["og:image"].removeprefix("https://mushukistan.uz/")).is_file())
                schemas = json.loads("".join(parsed.ld_json))
                self.assertEqual({x["@type"] for x in schemas}, {"Organization", "WebSite"})
                for a in parsed.all("link") + parsed.all("script") + parsed.all("img"):
                    path = a.get("href") or a.get("src")
                    if path and path.startswith("/landing-assets/"):
                        self.assertTrue((OUT / path.removeprefix("/")).is_file(), path)
                for a in parsed.all("a"):
                    href = a.get("href", "")
                    self.assertTrue(href.startswith(("/", "#", "mailto:")) or href == PLAY_URL, href)
                    if href.startswith("/"):
                        self.assertFalse(urlparse(href).netloc)
                # Hero and mobile menu offer Google Play (ink pill) and the web app (outline pill);
                # the closing band opens the map, its download card links to Google Play; the
                # header has one compact button that opens the web app.
                self.assertEqual(document.count(f'<a class="button button-primary" href="{PLAY_URL}">'), 2)
                self.assertEqual(document.count('<a class="button button-outline" href="/feed">'), 2)
                self.assertEqual(document.count(f'<a class="button button-ink" href="{PLAY_URL}">'), 1)
                self.assertEqual(document.count('<a class="button button-light" href="/map">'), 1)
                self.assertEqual(document.count(f'href="{PLAY_URL}"'), 3)
                self.assertEqual(document.count('<a class="button button-small header-cta header-open" href="/feed" '), 1)
                self.assertIn('href="/privacy"', document)
                self.assertNotIn('href="/child-safety"', document)
                self.assertIn('href="/delete-account"', document)

    def test_page_structure_follows_the_neighbours_direction(self) -> None:
        order = ['class="hero"', 'class="board"', 'id="statuses"', 'id="how"', 'id="forum"', 'id="get"', 'class="site-footer"']
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                document = page.read_text(encoding="utf-8")
                parsed = Tags()
                parsed.feed(document)
                text = " ".join(parsed.text)
                positions = [document.index(marker) for marker in order]
                self.assertEqual(positions, sorted(positions))
                # Cut to keep the page focused (warmth pass): the map section repeated the hero
                # and "How it works"; community (feed, forum, leaderboard) and mission were long
                # equal-weight sections. The map stays one tap away in the header, the footer and
                # the closing band; the forum came back as one short card (#forum, 2026-12-16).
                for removed in ('id="about"', 'id="features"', 'class="feature"', 'id="showcase"',
                                'id="map"', 'id="community"', 'id="mission"', 'class="legend"',
                                'class="hero-chips"', 'class="section-kicker"', 'class="mission-symbol"'):
                    self.assertNotIn(removed, document)
                # Headings: one h1, then h2 sections, with h3 only below an h2.
                levels = [name for name, _ in parsed.tags if name in ("h1", "h2", "h3", "h4")]
                self.assertEqual(levels[0], "h1")
                self.assertEqual(levels.count("h1"), 1)
                self.assertEqual(levels[1], "h2")
                self.assertNotIn("h4", levels)
                for title in ("statuses_title", "how_title", "forum_title", "closing_title", "card_title"):
                    self.assertIn(content[title], text)
                # Every in-page anchor points at a section that exists; the header and the menu
                # also lead into the app's map and forum, and the forum card has its own button.
                ids = {a["id"] for _, a in parsed.tags if "id" in a}
                anchors = [a["href"][1:] for a in parsed.all("a") if a.get("href", "").startswith("#")]
                self.assertEqual(anchors, ["main", "how", "how"])
                self.assertLessEqual(set(anchors), ids)
                self.assertEqual([href for href, _ in content["nav"]], ["#how", "/map", "/forum"])
                self.assertEqual(document.count('<a href="/forum">'), 2)
                self.assertEqual(document.count('<a class="button button-primary" href="/forum">'), 1)
                self.assertEqual(document.count('href="/forum"'), 3)
                # Skip link first, and the language switch in the header, the menu and the footer.
                self.assertEqual(parsed.all("a")[0]["class"], "skip-link")
                self.assertEqual(document.count('aria-current="page"'), 3)
                for attrs in parsed.all("img"):
                    if "mascot" in attrs["src"] or "/logo." in attrs["src"]:
                        self.assertEqual(attrs["alt"], "")  # decorative: the wordmark names the brand
                    else:
                        self.assertGreater(len(attrs.get("alt", "")), 10, attrs)
                for step, body in content["steps"]:
                    self.assertIn(step, text)
                    self.assertIn(body, text)
                # Demo posts say so in the photo descriptions; the page shows no visible demo notes
                # (owner decision, 2026-12-15).
                for kind, (name, short, district, long, alt) in content["posts"].items():
                    self.assertRegex(alt, "demo|демонстрационн|namunaviy")
                    self.assertEqual(document.count(f'alt="{alt}"'), 2)
                    for value in (name, short, district, long):
                        self.assertIn(value, text)
                self.assertNotIn("demo-note", document)
                self.assertNotIn("board-note", document)

    def test_forum_card_uses_the_app_forum_wording(self) -> None:
        # The forum card (#forum) names the forum's real sections and the topic title its form
        # suggests, in the app's own words (frontend/lib/features/forum/presentation/forum_strings.dart).
        strings = (ROOT.parent / "frontend/lib/features/forum/presentation/forum_strings.dart").read_text(encoding="utf-8")
        blocks = dict(re.findall(r"'(en|ru|uz)': \{(.*?)\n    \}", strings, re.S))
        self.assertEqual(set(blocks), set(CONTENT))
        script = next((OUT / "landing-assets").glob("site.*.js")).read_text(encoding="utf-8")
        self.assertIn('href === "/forum"', script)  # ?src= attribution carries on to the forum
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                app = {key: " ".join(value.split()) for key, value in
                       re.findall(r"'(\w+)':\s*'((?:[^'\\]|\\.)*)'", blocks[lang])}
                categories = [app[f"category_{key}"] for key in ("health", "food_care", "behavior", "street_cats")]
                self.assertEqual(list(content["forum_sections"]), categories)
                self.assertTrue(app["topic_title_hint"].endswith(content["forum_topic"][1:]), app["topic_title_hint"])
                self.assertEqual(content["forum_replies"], app["replies"])
                document = (OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")).read_text(encoding="utf-8")
                section = re.search(r'<section id="forum" class="forum band" aria-labelledby="forum-title">(.*?)</section>',
                                    document, re.S).group(1)
                self.assertIn(f'<h2 id="forum-title">{content["forum_title"]}</h2>', section)
                self.assertIn(f'<p>{content["forum_body"]}</p>', section)
                self.assertRegex(section, rf'<a class="button button-primary" href="/forum"><svg [^>]*>.*?</svg>'
                                          rf'{re.escape(content["forum_action"])}</a>')
                for name in content["forum_sections"]:
                    self.assertIn(f"<li>{name}</li>", section)
                author, reply = content["forum_reply"]
                self.assertIn(f'<p class="bubble"><b>{author}</b>{reply}</p>', section)
                # Light: one sticker in the heading, no capture, no photo, no badge, no count.
                self.assertEqual(section.count('class="sticker '), 1)
                for absent in ("<picture", "<img", "badge", "<h3"):
                    self.assertNotIn(absent, section)
                self.assertNotRegex(re.sub(r"<[^>]+>", " ", section), r"\d")

    def test_statuses_always_come_with_a_word(self) -> None:
        kinds = ["lost", "help", "home"]
        css = next((OUT / "landing-assets").glob("site.*.css")).read_text(encoding="utf-8")
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                document = page.read_text(encoding="utf-8")
                self.assertEqual([kind for kind, *_ in content["statuses"]], kinds)
                for kind, word, body, url, action in content["statuses"]:
                    self.assertTrue(word.strip() and body.strip() and action.strip())
                    badge = rf'<span class="badge badge-{kind}"><svg [^>]*>.*?</svg>{re.escape(word)}</span>'
                    # Each status tile: the badge with its word and what it means, then the post.
                    self.assertRegex(document, rf'<li class="status-tile status-{kind}"><p class="status-what">{badge}'
                                               rf'<span>{re.escape(body)}</span></p>')
                    self.assertIn(f'href="{url}">', document)
                    self.assertIn(action, document)
                    # The pinned post on the board carries the same badge.
                    self.assertRegex(document, rf'<div class="pc pc-{kind}">.*?{badge}')
                    # A colour never appears without its word.
                    self.assertEqual(document.count(f'class="badge badge-{kind}"'), 2)
                self.assertEqual(document.count('class="status-tile '), 3)
                self.assertEqual([url for *_, url, _a in content["statuses"]], ["/map", "/feed", "/feed"])
        # Status colours in both themes; the home green carries white text, so it is #087F58
        # (5.02:1), not the old #0E9F6E (3.39:1).
        for value in ("--lost:#d92d20", "--help:#f5a524", "--home:#087f58",
                      ".badge-lost{background:var(--lost);color:#ffffff}",
                      ".badge-help{background:var(--help);color:#221a14}",
                      ".badge-home{background:var(--home);color:#ffffff}"):
            self.assertIn(value, css)

    def test_live_posts_enhance_the_demo_posts(self) -> None:
        # The demo posts stay in the HTML (no JS, crawlers, social previews, any failure); site.js
        # swaps them for real posts from the same-origin public API.
        script = next((OUT / "landing-assets").glob("site.*.js")).read_text(encoding="utf-8")
        for endpoint in ('"/api/v1/lost-pets?limit=10"', '"/api/v1/feed?filter=needs_help&limit=10"',
                         '"/api/v1/adoption-posts?limit=10"'):
            self.assertIn(endpoint, script)
        for route in ('"/lost-pets/"', '"/posts/"', '"/adoption-posts/"'):
            self.assertIn(route, script)  # guest-readable detail routes of the web app
        self.assertNotRegex(script, r"\.(author|owner_phone_number|owner_telegram_username)\b")
        self.assertNotRegex(script, r"innerHTML|insertAdjacentHTML|outerHTML")
        for lang, content in CONTENT.items():
            with self.subTest(lang=lang):
                document = (OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")).read_text(encoding="utf-8")
                grid = re.search(r'<ul class="status-grid" data-live-open="([^"]+)" data-live-unnamed="([^"]+)" '
                                 r'data-live-districts="(/landing-assets/districts\.[0-9a-f]{12}\.json)">', document)
                self.assertEqual(grid.group(1, 2), (content["live_open"], content["unnamed"]))
                data = json.loads((OUT / grid.group(3).lstrip("/")).read_text(encoding="utf-8"))
                self.assertIn("OpenStreetMap", data["attribution"])
                self.assertEqual(len(data["districts"]), 13)
                for district in data["districts"]:
                    self.assertEqual(set(district), {"uz", "ru", "en", "rings"})
                self.assertIn("Чиланзарский район", [d["ru"] for d in data["districts"]])
        # The production CSP (inherited by the homepage) already allows the same-origin API and
        # media from this origin or the HTTPS media bucket.
        production = (ROOT.parent / "infrastructure/nginx/default.conf").read_text(encoding="utf-8")
        csp = re.search(r'server_name mushukistan\.uz.*?Content-Security-Policy "([^"]+)"', production, re.S).group(1)
        directives = dict(part.strip().split(" ", 1) for part in csp.split(";") if part.strip())
        self.assertIn("'self'", directives["connect-src"].split())
        self.assertTrue({"'self'", "https:"} <= set(directives["img-src"].split()))
        self.assertNotIn("http-equiv", (ROOT / "build.py").read_text(encoding="utf-8"))

    def test_old_home_green_is_gone(self) -> None:
        for file in (ROOT / "src").rglob("*"):
            if file.suffix in (".css", ".js", ".svg", ".html", ".txt", ".json"):
                self.assertNotIn("0e9f6e", file.read_text(encoding="utf-8").lower(), file)
        self.assertNotIn("0e9f6e", (ROOT / "build.py").read_text(encoding="utf-8").lower())

    def test_lost_posts_stay_serious(self) -> None:
        css = next((OUT / "landing-assets").glob("site.*.css")).read_text(encoding="utf-8")
        for lang in CONTENT:
            with self.subTest(lang=lang):
                document = (OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")).read_text(encoding="utf-8")
                pinned = re.search(r'<div class="pc pc-lost">(.*?)</div></div>', document).group(1)
                tile = re.search(r'<li class="status-tile status-lost">(.*?)</li>', document).group(1)
                for block in (pinned, tile):
                    self.assertNotIn("sticker", block)
                    self.assertNotIn("mascot", block)
                self.assertIn('<span class="tack" aria-hidden="true"></span>', pinned)
                # The lost tile ends in one full-width ink button into the map.
                self.assertIn('class="button button-primary button-block" href="/map"', tile)
                # The sticker that follows the lost card on the board is not drawn next to it
                # (the browser gate measures the distance); the help card has no sticker either.
                help_card = re.search(r'<div class="pc pc-help">(.*?)</div></div>', document).group(1)
                self.assertNotIn("sticker", help_card)
                # Stickers are chrome: at most three per section.
                for section in re.findall(r"<section .*?</section>", document, re.S):
                    self.assertLessEqual(section.count('class="sticker '), 3)
        lost_rule = re.search(r"\.pc-lost\{([^}]*)\}", css).group(1)
        self.assertNotIn("rotate", lost_rule)
        self.assertNotIn("animation", lost_rule)

    def test_qr_code_is_real_and_never_a_placeholder(self) -> None:
        svg = (ROOT / "src/qr-play.svg").read_text(encoding="utf-8")
        self.assertTrue(svg.startswith('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 41 41">'))
        self.assertRegex(svg, r'<path stroke="#221a14" d="M2 2\.5h7')
        for unsafe in ("<script", "href", "<image", "<foreignObject"):
            self.assertNotIn(unsafe, svg)
        # The code was generated for this exact URL (tool/make_qr.py; decoded before commit).
        tool = (ROOT / "tool/make_qr.py").read_text(encoding="utf-8")
        self.assertIn(f'QR_URL = "{PLAY_URL}"', tool)
        css = next((OUT / "landing-assets").glob("site.*.css")).read_text(encoding="utf-8")
        self.assertNotIn("dashed", css)
        for lang in CONTENT:
            document = (OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")).read_text(encoding="utf-8")
            codes = re.findall(r'<img class="qr-code" src="(/landing-assets/qr-play\.[0-9a-f]{12}\.svg)"', document)
            self.assertEqual(len(codes), 2)  # hero (desktop) and the download card
            self.assertEqual((OUT / codes[0].lstrip("/")).read_text(encoding="utf-8"), svg)
            self.assertNotIn("QR →", document)
            self.assertNotIn("QR &rarr;", document)

    def test_no_external_origins_in_markup_or_styles(self) -> None:
        css = next((OUT / "landing-assets").glob("site.*.css")).read_text(encoding="utf-8")
        self.assertNotRegex(css, r"https?:|@import|//[a-z]")
        for lang in CONTENT:
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                document = page.read_text(encoding="utf-8")
                parsed = Tags()
                parsed.feed(document)
                # Everything the page loads is local. Absolute URLs appear only as metadata
                # (canonical, alternates, social cards, JSON-LD) and as the Google Play link.
                for name, attrs in parsed.tags:
                    for key in ("src", "srcset", "poster", "data", "action"):
                        for candidate in attrs.get(key, "").split(","):
                            if candidate.strip():
                                self.assertRegex(candidate.strip(), r"^/landing-assets/", (name, key))
                    if name == "link" and attrs.get("rel") in ("stylesheet", "icon", "preload"):
                        self.assertRegex(attrs["href"], r"^/landing-assets/")
                    self.assertNotIn(name, ("iframe", "embed", "object", "video", "audio"))
                    self.assertNotIn("style", attrs, name)
                absolute = set(re.findall(r'https?://[^"\\<\s]+', document))
                self.assertTrue(all(url.startswith("https://mushukistan.uz") or url == PLAY_URL
                                    or url == "https://schema.org" for url in absolute), absolute)
                self.assertEqual(len(parsed.all("script")), 2)  # site.js and the JSON-LD block
                self.assertNotIn("serviceWorker", document)
                self.assertNotIn("manifest", document)

    def test_motion_is_css_only_and_stops_for_reduced_motion(self) -> None:
        css = next((OUT / "landing-assets").glob("site.*.css")).read_text(encoding="utf-8")
        script = next((OUT / "landing-assets").glob("site.*.js")).read_text(encoding="utf-8")
        self.assertIn("@keyframes drift", css)
        self.assertIn("@media(prefers-reduced-motion:reduce){html{scroll-behavior:auto}"
                      "*,*::before,*::after{animation:none!important;transition:none!important}}", css)
        self.assertNotIn("animate(", script)
        self.assertNotIn("setInterval", script)
        # Flat surfaces: shadows only on what floats over the board (the phone and the pinned
        # posts), plus the outline of a button. Hairlines are borders.
        shadows = re.findall(r"([^{}]+)\{[^{}]*box-shadow:", css)
        self.assertEqual(sorted(rule.strip() for rule in shadows), [".button-outline", ".pc", ".phone-hero"])
        # Only the help and home posts drift; the lost post never moves.
        self.assertEqual(re.findall(r"\.(pc-\w+)\{[^}]*animation:drift", css), ["pc-help", "pc-home"])

    def test_the_icon_is_one_file_to_swap(self) -> None:
        # The header mark, the favicon and the JSON-LD logo come from src/logo.png, the app icon
        # as it is. The mascot (the icon's cat in the icon's own colours, cut out by
        # frontend/tool/make_mascot.py, never redrawn or recoloured) is src/mascot.png, peeking
        # over the hero phone.
        mascot = (ROOT / "src/mascot.png").read_bytes()
        self.assertLess(len(mascot), 50_000)
        for lang in CONTENT:
            page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
            document = page.read_text(encoding="utf-8")
            used = set(re.findall(r"/landing-assets/logo\.[0-9a-f]{12}\.png", document))
            self.assertEqual(len(used), 1)
            self.assertEqual(document.count(next(iter(used))), 3)
            mascots = set(re.findall(r"/landing-assets/mascot\.[0-9a-f]{12}\.png", document))
            self.assertEqual(len(mascots), 1)
            self.assertEqual(document.count(next(iter(mascots))), 1)
            self.assertEqual((OUT / next(iter(mascots)).lstrip("/")).read_bytes(), mascot)
            self.assertNotIn("<svg viewBox=\"0 0 180 180\"", document)

    def test_russian_is_the_default_and_legacy_url_is_not_indexed(self) -> None:
        ru = (OUT / "index.html").read_text(encoding="utf-8")
        en = (OUT / "en/index.html").read_text(encoding="utf-8")
        self.assertIn('<html lang="ru"', ru)
        self.assertIn('<html lang="en"', en)
        self.assertFalse((OUT / "ru").exists(), "the old /ru/ page must not be built any more")
        for document in (ru, en):
            alternates = dict(re.findall(r'<link rel="alternate" hreflang="([^"]+)" href="([^"]+)">', document))
            self.assertEqual(alternates, {"ru": "https://mushukistan.uz/", "en": "https://mushukistan.uz/en/",
                                          "uz": "https://mushukistan.uz/uz/", "x-default": "https://mushukistan.uz/"})
        sitemap = (OUT / "sitemap.xml").read_text(encoding="utf-8")
        self.assertNotIn("/ru/", sitemap)

    def test_sitemap_robots_and_manifest(self) -> None:
        sitemap = ET.parse(OUT / "sitemap.xml")
        locs = [e.text for e in sitemap.findall(".//{http://www.sitemaps.org/schemas/sitemap/0.9}loc")]
        self.assertEqual(locs, ["https://mushukistan.uz/", "https://mushukistan.uz/en/", "https://mushukistan.uz/uz/"])
        robots = (OUT / "robots.txt").read_text(encoding="utf-8")
        self.assertIn("Allow: /", robots)
        self.assertIn("Sitemap: https://mushukistan.uz/sitemap.xml", robots)
        manifest = json.loads((ROOT.parent / "frontend/web/manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["start_url"], "/feed")
        self.assertEqual(manifest["scope"], "/")

    def test_each_page_declares_one_current_icon(self) -> None:
        logo = (ROOT / "src/logo.png").read_bytes()
        for lang in CONTENT:
            with self.subTest(lang=lang):
                page = OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")
                parsed = Tags()
                parsed.feed(page.read_text(encoding="utf-8"))
                icons = [a for a in parsed.all("link") if "icon" in a.get("rel", "").split()]
                self.assertEqual(len(icons), 1, icons)  # no competing declarations
                self.assertEqual(icons[0].get("type"), "image/png")
                href = icons[0]["href"]
                self.assertRegex(href, r"^/landing-assets/logo\.[0-9a-f]{12}\.png$")
                self.assertEqual((OUT / href.lstrip("/")).read_bytes(), logo)
                self.assertFalse(
                    [a for a in parsed.all("link") if "shortcut" in a.get("rel", "")]
                )

    def test_favicon_ico_is_the_current_icon_in_ico_format(self) -> None:
        data = (OUT / "favicon.ico").read_bytes()
        logo = (ROOT / "src/logo.png").read_bytes()
        self.assertEqual(struct.unpack("<HHH", data[:6]), (0, 1, 1))  # ICO with one image
        width, height, _, _, planes, bits, length, offset = struct.unpack("<BBBBHHII", data[6:22])
        self.assertEqual((planes, bits, offset, length), (1, 32, 22, len(logo)))
        self.assertEqual(data[22:], logo)  # the official logo, not re-encoded
        png_width, png_height = struct.unpack(">II", logo[16:24])
        self.assertEqual((width, height), (png_width % 256, png_height % 256))
        # Google: square, at least 8x8, ideally a multiple of 48 px.
        self.assertEqual(png_width, png_height)
        self.assertEqual(png_width % 48, 0)
        self.assertNotIn(b"<html", data.lower())
        with self.assertRaises(ValueError):
            favicon_ico(b"<!DOCTYPE html><html></html>")
        with self.assertRaises(ValueError):
            favicon_ico(logo[:16] + struct.pack(">II", 192, 96) + logo[24:])

    def test_favicon_routing_never_falls_back_to_the_flutter_shell(self) -> None:
        production = (ROOT.parent / "infrastructure/nginx/default.conf").read_text(encoding="utf-8")
        local = (ROOT.parent / "infrastructure/nginx/local.conf").read_text(encoding="utf-8")
        for config in (production, local):
            # An exact-match location wins over the `location /` SPA fallback.
            self.assertRegex(
                config,
                r"location = /favicon\.ico \{\s*root /var/www/landing;\s*"
                r"try_files /favicon\.ico =404;\s*\}",
            )
        self.assertIn('/favicon.ico "public, max-age=86400";', production)
        flutter_web = ROOT.parent / "frontend/web"
        # The two web roots do not overlap: Flutter keeps favicon.png and its manifest icons.
        self.assertFalse((flutter_web / "favicon.ico").exists())
        self.assertTrue((flutter_web / "favicon.png").exists())
        manifest = json.loads((flutter_web / "manifest.json").read_text(encoding="utf-8"))
        for icon in manifest["icons"]:
            self.assertTrue((flutter_web / icon["src"]).exists(), icon["src"])
        robots = (OUT / "robots.txt").read_text(encoding="utf-8")
        self.assertNotIn("Disallow", robots)

    def test_images_are_bounded_and_local(self) -> None:
        logo = ROOT / "src/logo.png"
        self.assertLess(logo.stat().st_size, 50_000)
        for lang in CONTENT:
            card = (ROOT / f"src/social-{lang}.png").read_bytes()
            self.assertEqual(card[:8], b"\x89PNG\r\n\x1a\n")
            self.assertEqual(struct.unpack(">II", card[16:24]), (1200, 630))
        # The demo-post photographs: small, metadata-free derivatives (test_showcase.py opens them).
        photos = sorted((ROOT / "src/photos").iterdir())
        self.assertEqual(len(photos), 12)
        for file in photos:
            self.assertRegex(file.name, r"^pexels-\d+-\d+\.(webp|jpg)$")
            self.assertLess(file.stat().st_size, 60_000, file.name)
        # Any vector artwork added to the sources must stay inert and local.
        for artwork in (ROOT / "src").glob("*.svg"):
            svg = artwork.read_text(encoding="utf-8")
            self.assertNotIn("<script", svg)
            self.assertNotIn('href="http', svg)
            self.assertNotIn("url(http", svg)

    def test_fonts_are_bundled_and_never_fetched_from_a_third_party(self) -> None:
        self.assertTrue((ROOT / "src/OFL.txt").is_file())
        self.assertIn("SIL Open Font License", (ROOT / "src/OFL-Nunito.txt").read_text(encoding="utf-8"))
        self.assertIn("Nunito Project Authors", (ROOT / "src/OFL-Nunito.txt").read_text(encoding="utf-8"))
        css = next((OUT / "landing-assets").glob("site.*.css")).read_text(encoding="utf-8")
        urls = re.findall(r"url\(([^)]+)\)", css)
        self.assertEqual(len(urls), 2, urls)
        nunito, onest = urls
        self.assertRegex(nunito, r"^/landing-assets/nunito\.[0-9a-f]{12}\.ttf$")
        self.assertRegex(onest, r"^/landing-assets/onest\.[0-9a-f]{12}\.ttf$")
        self.assertEqual((OUT / nunito.lstrip("/")).read_bytes(), (ROOT / "src/nunito.ttf").read_bytes())
        self.assertEqual((OUT / onest.lstrip("/")).read_bytes(), (ROOT / "src/onest.ttf").read_bytes())
        self.assertIn(f"@font-face{{font-family:Nunito;src:url({nunito})", css)
        self.assertIn("font-weight:200 1000", css)
        self.assertIn("font-weight:100 900", css)
        self.assertIn("h1,h2,h3{font-family:Nunito,Onest,sans-serif;font-weight:900}", css)
        # The Nunito file is the app's patched one (Uzbek ʻ and ʼ narrowed to a 236-unit advance
        # from Nunito's 500, so «Qoʻshnilar» has no gap; frontend/assets/fonts/Nunito.ttf).
        self.assertEqual(hashlib.sha256((ROOT / "src/nunito.ttf").read_bytes()).hexdigest(),
                         "30d7fe32fa439a6a54d4f1be6195659429df68083dd0ca7209bea3490c34d5c6")
        for lang in CONTENT:
            document = (OUT / ("index.html" if lang == "ru" else f"{lang}/index.html")).read_text(encoding="utf-8")
            for url in (nunito, onest):
                self.assertIn(f'<link rel="preload" as="font" type="font/ttf" href="{url}" crossorigin>', document)
            for text in (document, css):
                self.assertNotIn("fonts.googleapis.com", text)
                self.assertNotIn("fonts.gstatic.com", text)
                self.assertNotIn("anrope", text)
                self.assertNotIn("Unbounded", text)

    def test_uzbek_copy_uses_the_modifier_letters(self) -> None:
        document = (OUT / "uz/index.html").read_text(encoding="utf-8")
        self.assertIn("o\u02bb", document)
        self.assertIn("e\u02bclon", document)
        for wrong in ("\u2018", "\u2019", "o'", "g'", "o&#x27;", "g&#x27;"):
            self.assertNotIn(wrong, document)

    def test_integrated_routing_contract(self) -> None:
        production = (ROOT.parent / "infrastructure/nginx/default.conf").read_text(encoding="utf-8")
        local = (ROOT.parent / "infrastructure/nginx/local.conf").read_text(encoding="utf-8")
        for config in (production, local):
            for path in ("/", "/en/", "/uz/", "/robots.txt", "/sitemap.xml"):
                self.assertIn(f"location = {path} {{", config)
            self.assertIn("location ^~ /landing-assets/", config)
            self.assertRegex(config, r"location = /ru \{ return 301 /; \}")
            self.assertRegex(config, r"location = /ru/ \{ return 301 /; \}")
            self.assertNotRegex(config, r"location = /ru/ \{\s*root")
            self.assertRegex(config, r"location / \{\s*try_files \$uri \$uri/ /index.html;")
            self.assertIn("location /api/", config)
            self.assertIn("location /media/", config)
        for overlay in ("docker-compose.prod.yml", "docker-compose.local.yml"):
            self.assertIn("./website/dist:/var/www/landing:ro", (ROOT.parent / overlay).read_text(encoding="utf-8"))
        shell = (ROOT.parent / "frontend/web/index.html").read_text(encoding="utf-8")
        bootstrap = (ROOT.parent / "frontend/web/flutter_bootstrap.js").read_text(encoding="utf-8")
        self.assertIn('name="robots" content="noindex,follow"', shell)
        self.assertIn("retireLegacyFlutterServiceWorker", bootstrap)
        self.assertIn("flutter-first-frame", bootstrap)


if __name__ == "__main__":
    unittest.main()
