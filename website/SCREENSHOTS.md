# Application screenshot publication review

The four homepage screenshots (`map`, `feed`, `leaderboard`, `profile`) show the
design B app. Each page language has its own set, with the application interface
in that language: Russian on `/`, English on `/en/`, Uzbek on `/uz/`. They are
captures of the web build in the phone layout (390 x 799 at 3x, 1170 x 2397 PNG)
running against a local stack with demo data. The inputs live in the ignored
`.data/redesign-b-qa/site-captures/<lang>/` and are not committed.

## Review: 2026-12-14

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

## Repeatable processing

```powershell
python -m pip install -r website/tool/requirements-assets.txt
python website/tool/prepare_screenshots.py --input .data/redesign-b-qa/site-captures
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
into hashed `/landing-assets/` filenames; it never copies the inputs or the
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
