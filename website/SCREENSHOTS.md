# Application screenshot publication review

The four homepage screenshots (`map`, `feed`, `leaderboard`, `profile`) show the
app after its warmth pass («Соседи»: oat board, ear pins, cat-head Add button). Each page
language has its own set, with the application interface in that language: Russian on `/`,
English on `/en/`, Uzbek on `/uz/`. They are captures of the web build in the phone layout
(390 x 799 at 3x, 1170 x 2397 PNG, light theme) running against a local stack with demo data.
The inputs live in the ignored `.data/warmth-qa/site-captures/<lang>/` and are not committed.

## Review: 2026-12-15 (warmth recapture)

- The captures replace the design B set of 2026-12-14, so the hero phone and the map fragment
  in "How it works" match the page's warmth palette and the app's ear pins.
- Source: the warmth web build of `feat/warmth-neighbours` (the local preview on port 18480),
  with its `/api` and `/media` requests routed to a throwaway local API with an empty database
  per language (`mushukent-e2e-warmthcap`, loopback only, every external service empty). Each
  language was seeded on its own: five demo accounts (Bobur, Sabina, Malika, Jasur, Kamila;
  Cyrillic names on the Russian set), the same posts, lost and adoption listings written in
  the page's language, and the free-licence photographs of `SOURCES.md`. Chrome headless, light
  theme, `Asia/Tashkent` time zone, no geolocation.
- The demo posts now sit inside the map's default view (fallback centre, zoom 13.6), so the map
  capture shows twelve photo pins with ears: white rings for ordinary cats, an amber ring for
  the help post, red rings for the two lost pets. No current-position dot and no coordinates.
  The basemap labels are Russian in every set (the tile set is `bright-ru-v2`).
- Every account is a demo account; the demo phone numbers needed by the lost and adoption
  listings are not visible in any capture. No real user, user photograph, contact or location
  is shown, so nothing is cropped or redacted.
- The image descriptions in the three page languages still say that the data is demo data.

## Review: 2026-12-14 (design B, replaced)

- The captures replace the set reviewed on 2026-12-13, which showed the Uzbek
  interface on every page and generated placeholder pictures.
- Every account is a demo account. The cat photographs are free-licence stock
  photographs, listed in `SOURCES.md`. No real user, user photograph, contact
  or location is shown, so nothing is cropped or redacted.
- Recaptured later on 2026-12-14: the demo posts, pet names and account names
  are now written in the page's language (Russian, English, Uzbek), each set
  from its own fresh local database.
- Map: the public basemap of Tashkent with demo pins, which show the post
  photographs (map photo pins). The demo pins sit in the map's default view.
  No current-position dot and no coordinates.
- The image descriptions in the three page languages say that the data is demo
  data.
- Owner follow-up: replace the stock photographs with captures that show real,
  permitted photographs of Tashkent cats when such content is available.

## Use on the page, and captures still missing (2026-12-15)

The homepage of the warmth pass (direction «Соседи», 2026-12-15) publishes two of the reviewed
captures: `feed` in the hero phone and `map` as a fragment (cropped by CSS) in "How it works",
step 1. `leaderboard` and `profile` stay reviewed in `src/screenshots/` but are no longer copied
to `dist/`. The demo posts around the phone and in "Кому нужна помощь прямо сейчас", the comment
exchange and the notifications in "How it works", and the example topic of the forum card
(«Спросите соседей», 2026-12-16) are drawn in HTML with demo names and the Pexels photographs of
`SOURCES.md`; the photo descriptions say that they show demo data. The forum card publishes no
capture: `leaderboard` was considered and left out (it is not the forum, half of it is empty
screen, and it shows post counts). Since
2026-12-15 the captures show the app after its warmth pass (review above).

These captures would make the page better. Each needs the three languages, the recipe
below (new entries in `SOURCES` of `tool/prepare_screenshots.py`), the stock-photo rows in
`SOURCES.md`, and a visual and privacy review before it is published:

| Capture | Route on the local stack | Where it would go |
|---|---|---|
| Create post | `/add` | "How it works", step 1 |
| Post with comments | `/posts/<id>` | "How it works", step 2 |
| Lost-pet listing | `/lost-pets/<id>` | "How it works", step 3, or the Lost card |
| Forum | `/forum` | The forum card (`#forum`), instead of the example topic drawn in HTML |
| Map, desktop layout (about 1440 x 800) | `/map` | A sharper, truly wide map section |
| Dark theme set | same routes, `color_scheme="dark"` | Shown when the page is dark |

How to produce them: start the local stack with demo data (the e2e stack of `e2e/`, seeded
with demo accounts and the free-licence photographs), then capture each route at 390 x 799,
device scale factor 3, per language, as the existing four were captured (the scripts of the
2026-12-15 recapture are `.data/warmth-qa/site_captures.py` and `fresh.sh`, ignored and not
committed). Unreviewed QA captures of these screens in the warmth build exist under
`.data/warmth-qa/app/` (Russian, Uzbek and English; light and dark; 780 x 1688 and 1280 x 800);
they are a preview of the result, not publishable inputs.

## Repeatable processing

```powershell
python -m pip install -r website/tool/requirements-assets.txt
python website/tool/prepare_screenshots.py --input .data/warmth-qa/site-captures
python website/build.py
```

The recipe verifies exact source SHA-256 values and dimensions before writing
any derivative, then applies Lanczos resizing and fixed encoder options. If an
input changes, processing fails and requires a fresh visual and privacy review.
Pillow 11.2.1 is pinned for the asset workflow. No image dependency is needed
for the static site build itself.

Only 270px/540px WebP and progressive JPEG derivatives, plus a review manifest,
live under `website/src/screenshots/`: 48 images, 16 per language. Image
metadata is discarded. The builder copies an explicit allowlist of these images
into hashed `/landing-assets/` filenames (today the `feed` and `map` sets only); it never copies the inputs or the
review manifest. A page loads only the images of its own language. WebP is
preferred, JPEG is the fallback, and below-fold images are lazy-loaded. No
runtime image service or external asset origin is added.

## Refinement integration decision

This branch starts at the deployed `27adc4c` revision. Changes stay in the static
website and its documentation/tests. Nginx, Compose, Flutter, API, notification
services, and database remain unchanged. For deployment, copy the complete
validated production Flutter directory byte-for-byte into the new versioned
release, validate its file hashes, and replace only the website artifacts and
reviewed website source. Recreate only Nginx after automated gates pass. Retain
the current release as the rollback target; never modify active artifacts.
