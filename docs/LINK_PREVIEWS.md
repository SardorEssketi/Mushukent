# Link previews (Open Graph cards for shared links)

Status: implemented on branch `feat/share-link-previews` (ADR-0032). Production gets it only with a
release that carries **both** the backend and the nginx config (see "Release" below).

## Why

A shared link (`https://mushukistan.uz/posts/<id>?src=share`, `/lost-pets/<id>`,
`/adoption-posts/<id>`, `/forum/topics/<id>`) used to return the Flutter `index.html`, which has no
`og:` tags. Telegram, WhatsApp and other messengers showed a bare link without a title or photo.
They never run the app's JavaScript, so the card has to come from the server.

## How it works

1. nginx (`infrastructure/nginx/default.conf`) maps the `User-Agent` to `$link_preview_bot`.
2. A regex location for exactly the four detail paths (`/posts/<id>`, `/lost-pets/<id>`,
   `/adoption-posts/<id>`, `/forum/topics/<id>`, optional trailing slash) does, for a crawler only:
   `rewrite ... /api/v1/link-preview/<kind>/<id>? last` (the query string, such as `?src=share`, is
   dropped). The rewritten request is proxied by the existing `location /api/`. Everyone else gets
   `try_files $uri $uri/ /index.html`, exactly what `location /` serves. Other paths
   (`/posts/<id>/edit`, `/feed`, the homepage, the API host) are not touched.
3. The backend answers `GET /api/v1/link-preview/{posts|lost-pets|adoption-posts|forum-topics}/{id}`
   (`backend/app/api/v1/routes/link_previews.py`, `backend/app/features/link_previews/previews.py`)
   with a small HTML page: `<title>`, `og:site_name`, `og:locale`, `og:type`, `og:title`,
   `og:description`, `og:url`, `og:image` (with `og:image:width`/`height` for the default image),
   `twitter:card summary_large_image`, `robots noindex`, a canonical link and a plain link to the
   page for a person who lands there.

Crawler list (case-insensitive substring of the `User-Agent`; keep it short, only crawlers that build
a link card): `TelegramBot`, `WhatsApp`, `facebookexternalhit`, `Facebot`, `Twitterbot`,
`Slackbot-LinkExpanding`, `Discordbot`, `LinkedInBot`, `vkShare`, `SkypeUriPreview`. Search engines
are not in it: the app pages stay `noindex`.

## Privacy and visibility rules

- **Visibility is the anonymous detail read.** Each route calls the same service method as the
  anonymous `GET /posts/{id}`, `/lost-pets/{id}`, `/adoption-posts/{id}`, `/forum/topics/{id}`, so
  every rule applies unchanged: deleted, not public, a removed or merged cat, a suspended author
  (`exclude_blocked`, docs/BLOCKING.md). No rule is duplicated.
- **One generic card** («Mushukistan», the homepage description and social image, `og:url` the site
  root) for a missing, hidden or removed publication and for an invalid id. It is byte-for-byte the
  same in every case, so a preview never tells whether something exists.
- **The Authorization header is ignored.** The card is the same for every caller (an owner or a
  moderator does not see more), so it may be cached: `Cache-Control: public, max-age=300`. No
  cookie is set. A publication that is hidden shows the generic card within five minutes.
- **Structured fields only.** Titles come from the cat name (or «Кошка на Mushukistan»), the post
  kind («Кошке нужна помощь»), the pet name with the lost-pet or rehoming status («Пропал питомец:
  …», «Питомец нашёлся: …», «… ищет дом», «…: нашёл новый дом») and the Forum topic title (cut to
  100 characters). Descriptions are a fixed sentence per type. **Never** included: phone numbers,
  Telegram usernames, coordinates or addresses, free-text descriptions, the Forum topic body,
  comments, the author's name. Free text is left out because it may hold a phone number.
- **Escaping.** Every value is HTML-escaped (`html.escape`, quotes included).
- **Image.** The first photo of the publication (an absolute URL; a local-storage `/media/...` path
  is joined to `PUBLIC_APP_BASE_URL`). Without a photo: the homepage social image
  `website/src/social-ru.png` (1200x630), served by the landing build at
  `/landing-assets/social-ru.<first 12 hex of its SHA-256>.png`. `DEFAULT_IMAGE_PATH` in
  `previews.py` names that file; `tests/test_link_previews.py` fails if the image changes without it.
- **Language.** Russian only (the primary audience). nginx drops the query string, so a `?lang=`
  parameter could not reach the backend anyway.
- **Rate limit.** The preview routes share the public-read bucket (`core/rate_limit.py`), because
  messenger crawlers come from a few addresses.

Unchanged: the Flutter `index.html` (still `noindex,follow`, no `og:` tags), the landing pages and
every response a person gets.

## Release

The backend and the nginx config must go out **in the same release** (`release.ps1 plan --backend
--web`): nginx alone would send crawlers to a route that does not exist yet (404 JSON, no card); the
backend alone is harmless but unused. No migration and no new environment variable;
`PUBLIC_APP_BASE_URL` is already required in production. Rollback is the normal code rollback.

## How to verify after a release

Use a real public id (a post that is visible to a guest) in place of `<id>`:

```bash
# A crawler gets the card (status 200, text/html, og:title with the cat or pet name):
curl -s -A "TelegramBot (like TwitterBot)" "https://mushukistan.uz/posts/<id>?src=share" | grep 'og:'
curl -s -A "WhatsApp/2.23.20.0" "https://mushukistan.uz/lost-pets/<id>" | grep 'og:'
curl -sI -A "TelegramBot (like TwitterBot)" "https://mushukistan.uz/forum/topics/<id>"   # cache-control: public, max-age=300
# A browser still gets the app (the Flutter shell, Cache-Control no-store):
curl -s -A "Mozilla/5.0" "https://mushukistan.uz/posts/<id>" | grep -c flutter
# An unknown id gives the generic card:
curl -s -A "TelegramBot" "https://mushukistan.uz/posts/00000000-0000-0000-0000-000000000000" | grep og:title
```

Then share a link in Telegram and in WhatsApp. Telegram caches a preview per URL; to refresh one,
send the link to `@WebpageBot`. Cloudflare must keep not caching these HTML paths (its default for
URLs without a file extension); otherwise a crawler's card could be served to a person or the other
way round. Check that `cf-cache-status` is absent or `DYNAMIC` on `/posts/<id>`.

## Tests

- `backend/tests/test_link_previews.py` (database): each kind, titles per kind and status, no
  contacts/coordinates/free text even when the owner filled them, escaping of a hostile Forum title,
  one generic card for every hidden case (deleted, not public, removed or merged cat, suspended
  author, unknown or invalid id) with and without a token, headers, the default image hash.
- `backend/tests/test_nginx_config.py`: the crawler list, `if` holds only `rewrite ... last`, the
  human fallback equals `location /`, the location order, and the rewrites reach the backend routes.
- `backend/tests/test_rate_limit_buckets.py`: the preview routes use the public-read bucket.
- `website/tool/check_nginx_http.py` (Docker, run before a web release): with the real config, a
  `TelegramBot` request for each of the four pages reaches `/api/v1/link-preview/<kind>/<id>` with
  no query string, and the same paths without a crawler agent still serve the Flutter shell.
- Before merging, `nginx -t` and a local run of the config (nginx:1.27-alpine, a stub upstream and the
  real backend) were done by hand: crawlers reached the preview, and for a browser, Googlebot and
  curl every compared response (headers and body) was identical to the previous config.

## Known limits

- Real Telegram and WhatsApp cards can only be checked after a release.
- WhatsApp may skip large images; the card uses the full photo (up to 1920 px). If WhatsApp shows
  no photo, switching to the thumbnail (480 px) is a one-line change in `previews.py`.
- A crawler that sends `HEAD` gets 405 from the backend; the listed crawlers use `GET`.
- `infrastructure/nginx/local.conf` (local development) has no crawler routing.
