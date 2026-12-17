"""Production nginx configuration (infrastructure/nginx/default.conf): FIX-9, the 30 s API read
timeout, and the http2 syntax. Static checks; `nginx -t` and a live resolver check were run
against nginx:1.27-alpine when the change was made."""

from __future__ import annotations

import re
from pathlib import Path

import pytest

from app.core.upload_guard import is_upload_request

CONF = (
    Path(__file__).resolve().parents[2] / "infrastructure" / "nginx" / "default.conf"
).read_text(encoding="utf-8")


def _servers() -> list[str]:
    return re.split(r"\nserver \{", CONF)[1:]


def _location_blocks(server: str) -> dict[str, str]:
    blocks: dict[str, str] = {}
    for match in re.finditer(r"\n    location ([^{]+)\{(.*?)\n    \}", server, re.S):
        blocks[match.group(1).strip()] = match.group(2)
    return blocks


def test_backend_is_resolved_at_request_time() -> None:
    assert re.search(r"^resolver 127\.0\.0\.11 valid=10s ipv6=off;$", CONF, re.M)
    passes = re.findall(r"^\s+proxy_pass ([^;]+);", CONF, re.M)  # directives, not comments
    assert passes, "no proxy_pass found"
    # A literal upstream is resolved once at start; only variables are re-resolved (FIX-9).
    assert all(p.startswith("$backend_") for p in passes), passes


def test_http2_uses_the_current_directive() -> None:
    assert "listen 443 ssl http2" not in CONF
    for server in _servers():
        if "listen 443 ssl;" in server:
            assert "http2 on;" in server


def test_uploads_keep_the_long_timeout_and_other_api_calls_get_30_s() -> None:
    upload = "~ ^/api/v1/((posts|lost-pets|adoption-posts|cats)(/[^/]+)?/?|users/me/avatar)$"
    web_server, api_server = _servers()[1], _servers()[2]
    web, api = _location_blocks(web_server), _location_blocks(api_server)
    assert "proxy_read_timeout 180s;" in web[upload] and "proxy_read_timeout 180s;" in api[upload]
    assert "proxy_read_timeout 30s;" in web["/api/"]
    assert "proxy_read_timeout 30s;" in api["/"]


UPLOAD_REGEX = re.compile(
    r"^/api/v1/((posts|lost-pets|adoption-posts|cats)(/[^/]+)?/?|users/me/avatar)$"
)


@pytest.mark.parametrize(
    "path",
    [
        "/api/v1/posts",
        "/api/v1/posts/",
        "/api/v1/posts/123",
        "/api/v1/lost-pets/abc",
        "/api/v1/adoption-posts",
        "/api/v1/cats/9",
        "/api/v1/users/me/avatar",
        "/api/v1/posts/123/comments",
        "/api/v1/cats/9/posts",
        "/api/v1/feed",
        "/api/v1/users/me",
    ],
)
def test_nginx_upload_paths_match_the_backend_upload_rule(path: str) -> None:
    scope = {
        "type": "http",
        "method": "POST",
        "path": path,
        "headers": [(b"content-type", b"multipart/form-data; boundary=x")],
    }
    assert bool(UPLOAD_REGEX.match(path)) == is_upload_request(scope), path


def test_json_access_log_still_on_every_server() -> None:
    servers = _servers()
    assert len(servers) == 3
    assert all("access_log /var/log/nginx/access.log ops_json;" in s for s in servers)


def test_static_legal_pages_are_served_on_the_app_server() -> None:
    """PLAN_BATCH3B 0.7: the Community Guidelines page sits next to /privacy and /child-safety."""
    app_servers = [server for server in _servers() if "location = /privacy" in server]
    assert app_servers
    for server in app_servers:
        blocks = _location_blocks(server)
        for page in ("privacy", "child-safety", "community-guidelines"):
            assert f"/{page}/index.html" in blocks[f"= /{page}"]


PREVIEW_LOCATION = "~ ^/(?:posts|lost-pets|adoption-posts|forum/topics)/[^/]+/?$"
PREVIEW_CRAWLERS = (
    "TelegramBot",
    "WhatsApp",
    "facebookexternalhit",
    "Facebot",
    "Twitterbot",
    "Slackbot-LinkExpanding",
    "Discordbot",
    "LinkedInBot",
    "vkShare",
    "SkypeUriPreview",
)


def _preview_crawler_regex() -> re.Pattern[str]:
    block = re.search(r"map \$http_user_agent \$link_preview_bot \{(.*?)\n\}", CONF, re.S)
    assert block, "link_preview_bot map missing"
    lines = [line.strip() for line in block.group(1).strip().splitlines()]
    assert lines[0] == "default 0;"
    pattern = re.fullmatch(r'"~\*(.+)" 1;', lines[1])
    assert pattern and len(lines) == 2, lines
    return re.compile(pattern.group(1), re.I)


@pytest.mark.parametrize(
    ("user_agent", "is_crawler"),
    [
        ("TelegramBot (like TwitterBot)", True),
        ("WhatsApp/2.23.20.0", True),
        ("facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)", True),
        ("Mozilla/5.0 (compatible; Discordbot/2.0; +https://discordapp.com)", True),
        ("Slackbot-LinkExpanding 1.0 (+https://api.slack.com/robots)", True),
        ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0", False),
        ("Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Mobile Safari/537.36", False),
        ("Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)", False),
        ("Slackbot 1.0 (+https://api.slack.com/robots)", False),
        ("", False),
    ],
)
def test_link_preview_crawlers_are_a_short_known_list(user_agent: str, is_crawler: bool) -> None:
    regex = _preview_crawler_regex()
    assert set(regex.pattern.strip("()").split("|")) == set(PREVIEW_CRAWLERS)
    assert bool(regex.search(user_agent)) is is_crawler


def _preview_rewrites() -> list[tuple[re.Pattern[str], str]]:
    web = _location_blocks(_servers()[1])
    block = web[PREVIEW_LOCATION]
    rules = re.findall(r"^\s+rewrite (\S+) (\S+) last;$", block, re.M)
    assert rules
    return [(re.compile(source), target) for source, target in rules]


def test_only_crawlers_on_detail_pages_are_sent_to_the_preview() -> None:
    web, api = _location_blocks(_servers()[1]), _location_blocks(_servers()[2])
    block = web[PREVIEW_LOCATION]
    # Inside `if` only `rewrite ... last` (safe in a location); everyone else gets `location /`.
    inner = re.search(r"if \(\$link_preview_bot\) \{(.*?)\n        \}", block, re.S)
    assert inner
    directives = [line.strip() for line in inner.group(1).strip().splitlines()]
    assert directives and all(
        line.startswith("rewrite ") and line.endswith(" last;") for line in directives
    )
    assert block.split("}")[-1].strip() == web["/"].strip() == "try_files $uri $uri/ /index.html;"
    assert PREVIEW_LOCATION not in api  # the API host has no app pages
    # Regex locations match in file order: file-like paths keep their 404 location.
    assert CONF.index("location ~* \\.(?:js|mjs|wasm|json)$") < CONF.index(PREVIEW_LOCATION)


@pytest.mark.parametrize(
    ("path", "backend"),
    [
        ("/posts/abc", "/api/v1/link-preview/posts/abc"),
        ("/posts/abc/", "/api/v1/link-preview/posts/abc"),
        ("/lost-pets/abc", "/api/v1/link-preview/lost-pets/abc"),
        ("/adoption-posts/abc", "/api/v1/link-preview/adoption-posts/abc"),
        ("/forum/topics/abc", "/api/v1/link-preview/forum-topics/abc"),
        ("/forum/topics/abc/", "/api/v1/link-preview/forum-topics/abc"),
        ("/posts/abc/edit", None),
        ("/forum/topics", None),
        ("/users/abc", None),
        ("/cats/abc", None),
    ],
)
def test_preview_rewrites_reach_the_backend_routes(path: str, backend: str | None) -> None:
    from app.main import app

    location = re.compile(PREVIEW_LOCATION.removeprefix("~ "))
    assert bool(location.match(path)) is (backend is not None)
    if backend is None:
        return
    for source, target in _preview_rewrites():
        if source.match(path):
            # nginx's `$1` is Python's `\1`; the trailing `?` drops the query string.
            rewritten = source.sub(re.sub(r"\$(\d)", r"\\\1", target.removesuffix("?")), path)
            break
    else:
        raise AssertionError(f"no rewrite for {path}")
    assert rewritten == backend
    route, parameter = {
        "posts": ("post_link_preview", "post_id"),
        "lost-pets": ("lost_pet_link_preview", "lost_pet_id"),
        "adoption-posts": ("adoption_post_link_preview", "adoption_post_id"),
        "forum-topics": ("forum_topic_link_preview", "topic_id"),
    }[backend.split("/")[4]]
    assert app.url_path_for(route, **{parameter: "abc"}) == backend
