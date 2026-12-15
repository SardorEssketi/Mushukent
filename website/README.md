# Public homepage

`website/` builds a static, Russian-default homepage for `/`, `/en/`, and `/uz/`.
The build uses Python 3.10+ and the standard library. No package install or
production runtime is needed. The checked-in logo and social cards derive from
the real app icon in `frontend/assets/app_icon.png`. The page follows the warmth
pass, direction «Соседи» (`docs/design/DESIGN_SYSTEM.md`, section "Homepage"); the
section below lists its structure.
Two variable fonts are bundled and served from `/landing-assets/`, never from a third
party: Nunito for headings, numbers, buttons and badges (`src/nunito.ttf`, SIL OFL 1.1,
licence in `src/OFL-Nunito.txt`; the app's patched file, with the Uzbek ʻ and ʼ
narrowed) and Onest for body text (`src/onest.ttf`, licence in `src/OFL.txt`, the same
file as `frontend/assets/fonts/Onest.ttf`).
`website/tool/render_social.py` can regenerate the small logo and social cards
with Pillow if the brand artwork changes.

```powershell
python website/build.py
python -m unittest discover -s website -p 'test_*.py' -v
node website/test_interactions.js  # optional interaction check; not needed to build
python website/tool/check_flutter_bundle.py frontend/build/web
python website/tool/check_nginx_http.py --flutter frontend/build/web --website website/dist --report .data/nginx-http.json
python -m http.server 8091 --directory website/dist
```

Open `http://localhost:8091/`, `/en/`, or `/uz/` for a site-only preview. This
Python server does not provide Flutter routes, API proxying, or production
headers. The generated output is `website/dist/` (ignored by Git): `index.html`,
`en/index.html`, `uz/index.html`, `robots.txt`, `sitemap.xml`, `favicon.ico`, and
hashed files under `landing-assets/`. A build recreates only that ignored directory. Do not
copy its contents into `frontend/build/web`.

The HTML includes all content and metadata before JavaScript. The small script
only toggles the menu and theme, and stores the chosen theme in local storage.
Language selection is represented by a stable URL, so bookmarks and copied
links retain the chosen language without JavaScript. The homepage does not
register a service worker and does not use the Flutter manifest. The existing
manifest launches the installed web app at `/feed`.

Nginx mounts `website/dist` at `/var/www/landing` and serves exact homepage
routes from it, plus `/favicon.ico`. `/landing-assets/` is the only landing asset prefix. Flutter
stays under `/usr/share/nginx/html`, with its existing route fallback, API and
media proxies, legal files, and CanvasKit assets. Homepage HTML is `no-store`;
successful hashed assets are immutable; missing landing assets are `no-store`.
The production CSP is inherited unchanged by
landing responses, and there are no new external origins. The JSON-LD block is
non-executable structured data.

Search Console is an operator task after release: verify
`https://mushukistan.uz/` ownership, submit
`https://mushukistan.uz/sitemap.xml`, inspect the three canonical homepage
URLs, and monitor indexing. No Search Console access or verification is part of
this implementation. The sitemap contains only the three homepage URLs. The
robots file allows existing legal pages; the Flutter shell has `noindex,follow`
to avoid indexing many deep links with identical startup HTML.

For integrated local testing, build a Flutter web bundle in this worktree and
use an isolated Nginx container with `infrastructure/nginx/local.conf`, mounting
both generated outputs read-only. Use a private port and a disposable container
name. Do not recreate the shared Compose project or mount its live release.

## Page structure

All copy lives in `CONTENT` in `build.py`, once per language with the same keys.

| # | Section | What it shows | Links |
|---|---|---|---|
| 1 | Header | The app icon and the Nunito wordmark with the accent dot, «Как это работает», «Карта», «Форум», language switch, theme switch, "Open" pill. Sticky; a hairline appears after scrolling | `#how`, `/map`, `/forum`, `/feed` |
| 2 | Hero | Eyebrow with a paw sticker, the only `h1` («Соседи помогают кошкам.»), the lead, two actions, and on desktop a QR code for Google Play. Beside it the notice board: the feed capture in a phone, the mascot peeking over it, three pinned demo posts (Lost straight on a tack; Needs help and Looking for a home tilted, drifting) | Google Play, `/feed` |
| 3 | «Кому нужна помощь прямо сейчас» (`#statuses`, oat band) | Three tiles, each a badge with its word, one line of what it means, and a demo post. The lost post is the large one: photo, where it was last seen, one full-width ink button | `/map`, `/feed` |
| 4 | «Как это работает» (`#how`) | Three steps, each shown: a fragment of the map capture, a comment exchange, two notifications | |
| 5 | Closing band (`#get`) | Dark band «Кто живёт в вашем дворе?» with «Открыть карту», and the cat-head download card: the QR code (desktop), the nearby lost-pet alerts, the Google Play button | `/map`, Google Play |
| 6 | Footer | Legal links, account deletion, contact, languages | |

Cut in the warmth pass, to keep the page focused: the map section (it repeated the hero and
now step 1), community (feed, forum, leaderboard) and mission. The map and the forum stay in
the header, the menu and the footer; the leaderboard link is no longer on the homepage. The
tests that checked them now check that they are gone.

Rules the tests enforce (`test_site.py`, `test_showcase.py`, `tool/check_browser.py`):

- A status colour always comes with its word: every badge is generated from the same
  `CONTENT["statuses"]` entry. The words are the app's own (`feedStatusLost`,
  `feedStatusNeedsHelp`, `feedStatusLookingForHome` in
  `frontend/lib/core/localization/app_strings.dart`). Home green is `#087F58` (white text
  5.02:1); `#0E9F6E` must not come back.
- Serious mode: the lost posts have no sticker, no mascot, no tilt and no motion; no sticker
  is drawn within 24 px of a lost or help post; at most three stickers per section, in the
  chrome only.
- Demo content says so in the photo descriptions only; the page shows no visible demo notes (owner
  decision, 2026-12-15).
- No number, count, review or partner appears on the page. Add one only with a source. The
  one figure, "500 m", is the fixed radius of the nearby lost-pet alerts
  (`NEARBY_RADIUS_METERS`, privacy policy); they are Android only and opt-in, as the card says.
- The QR code is a real code for `PLAY_URL` (`src/qr-play.svg`, generated once by
  `tool/make_qr.py`, which documents how to regenerate it); never a dashed placeholder.
- Motion is CSS only (two posts drift) and stops under `prefers-reduced-motion`.
- Shadows only on the phone and the pinned posts. No inline styles, no external origin in
  the markup or the stylesheet.
- The icon is one file: `src/logo.png` (the app icon as it is, never recoloured) is the header
  mark and feeds the favicon and the JSON-LD logo. The mascot (`src/mascot.png`) is the icon's cat
  in the icon's own colours, cut out by `python frontend/tool/make_mascot.py
  frontend/assets/app_icon.png website/src/mascot.png 360`; it is never redrawn. To change the icon, replace `frontend/assets/app_icon.png` and run
  `python website/tool/render_social.py`, which rewrites `src/logo.png` and the three social
  cards.

District chips («Чиланзар», «Юнусабад» …) in the closing band are a proposal, not built: the web
app's `/map` takes only `lat`, `lon`, `lostPetId` and `focus` and opens a point at street zoom,
so there is no way to open the map on a district today.

The page shows two reviewed captures (`feed` in the hero phone, a fragment of `map` in step 1)
and three Pexels photographs in the demo posts (`src/photos/`, see `SOURCES.md`;
`tool/prepare_photos.py` makes the 400/800 px WebP and JPEG files). Captures that would improve
it are listed in `SCREENSHOTS.md`.

## Favicon

Each homepage declares exactly one icon: `<link rel="icon" type="image/png">` pointing to the
hashed `landing-assets/logo.<hash>.png`, a copy of `src/logo.png` (192x192, the current app icon;
192 is a multiple of 48 as Google recommends). The URL changes only when the logo itself changes.
The build also writes `dist/favicon.ico`: the same PNG wrapped, unchanged, in a one-image ICO
container. Nginx serves it at `/favicon.ico` (`public, max-age=86400`) from the landing root, so
that path never falls through to the Flutter shell, which used to answer it with HTML. The Flutter
app keeps its own `favicon.png` and manifest icons; the two web roots share no favicon file.

The new Nginx location ships with the next web release (the release package includes
`infrastructure/nginx/default.conf`); nothing changes until then. After that release:

- `curl -sI https://mushukistan.uz/favicon.ico` must show `200` and `content-type: image/x-icon`
  (`website/tool/check_production_http.py` checks it with the other artifacts).
- Cloudflare may serve a cached copy of the old HTML answer at `/favicon.ico` for up to its edge TTL;
  the old response was sent with `no-store`, so it should not be cached. Purging that one URL is an
  optional operator step.
- In Search Console, use URL Inspection on `https://mushukistan.uz/` and request indexing. Google
  refreshes search-result favicons on its own schedule (often days to weeks); it cannot be forced.

## Real application captures

The app previews use only the reviewed derivatives under
`src/screenshots/`, one set per page language. They are captures of the design B
web build with demo data, and every image description says so. See `SCREENSHOTS.md` for the review, the source
handling, and the exact reproduction command, and `SOURCES.md` for the stock
photographs that appear in them. The static build verifies their review hashes and copies an explicit
allowlist; it does not publish the source captures or review manifest.
WebP/JPEG sources at 270px and 540px use native image ratios and
reserved dimensions. The hero capture loads eagerly; the others are lazy-loaded.
There is no carousel, script or autoplay.

The browser gate requires Chrome and the small development dependency in
`tool/requirements-browser.txt`:

```powershell
python -m pip install -r website/tool/requirements-assets.txt -r website/tool/requirements-browser.txt
python -m unittest discover -s website -p 'test_*.py' -v
node website/test_interactions.js
python website/tool/check_browser.py --report .data/browser-after/results.json
python website/tool/check_browser.py --origin https://mushukistan.uz --capture-only --report .data/browser-before/results.json
```

The browser gate starts an isolated static preview when `--origin` is omitted.
It checks EN/RU/UZ at desktop, tablet, and touch-sized viewports, measures hero
CTA visibility, text contrast (at least 4.5:1 in both themes) and touch targets
(at least 44 px), checks that the pinned posts stay inside the page, that only help and home
drift and every animation stops under reduced motion, that no sticker sits within 24 px of a
lost or help post, checks image geometry and layout shifts, loads each page with JavaScript
disabled, and saves light/dark screenshots of every section.
`--capture-only` records a baseline of a deployed page without requiring the new sections to exist.
Use `--chrome` if Chrome has a different local path. After deployment, run it
against the real HTTPS origin without `--capture-only`.

For this website-only refinement, preserve the complete deployed Flutter bundle
and verify all its hashes instead of rebuilding Flutter. Mount that preserved
directory in the HTTP gate. See the website-only procedure in
`docs/DEPLOYMENT_MANUAL.md`; unrelated application services must not be replaced.

The HTTP harness above tests the production HTTPS configuration against complete
built artifacts on random localhost ports. It requires Docker, Python
`cryptography`, and the Nginx/Python images listed in `docs/DEPLOYMENT_MANUAL.md`.
After an authorized release, `website/tool/check_production_http.py` accepts
the same artifact/report arguments and compares the real public HTTPS
responses to the validated release. Neither harness uses account credentials.
