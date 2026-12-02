# Map tiles runbook

The app's basemap is our own: raster WebP tiles rendered from OpenStreetMap data (Geofabrik
Uzbekistan extract) with the OSM Bright style, changed by `infrastructure/tiles/bright-patch.json`:
Russian labels, muted POIs (main places from z16, all other named places from z17, utility features
hidden, no vets or pet shops), metro stations, parking "P", footpaths, small-street names and stronger
land-use colours. It covers z10–z17 over the map bounds plus a margin: 26,410 tiles, about 160 MB.

- **Bucket:** R2 `mushukistan-tiles`. Current prefix **`bright-ru-v2/`** (style v2, since the dense
  style). `bright-ru/` (style v1) stays in the bucket as the rollback target of the previous web
  release; delete it only when no released build uses it.
- **Served from:** `https://tiles.mushukistan.uz/bright-ru-v2/{z}/{x}/{y}.webp` through the Cloudflare
  cache (cache rule: edge TTL 1 month; response header rule: `Access-Control-Allow-Origin: *`).
  The `r2.dev` URL is off.
- **Objects:** `Content-Type: image/webp`, `Cache-Control: public, max-age=604800`.
- **The app:** `frontend/lib/features/map/application/map_tiles.dart`, base URL from
  `MUSHUKISTAN_TILE_BASE_URL`.
- **Fallback:** a tile falls back to OpenStreetMap only on a network error, a 5xx or an 8 s
  timeout, never on a 4xx.
- **Never render on the production server.** The server is not involved at all.

## Monthly rebuild

1. **Who and when:** the owner, or the agent on the owner's go, on the workstation with Docker.
   Once a month, after a style change, or when the bounds change. Not during a promotion peak.
2. **Render:** `MUSHUKISTAN_TILES_TOKEN_FILE=<path to .r2-tiles.env.txt> bash scripts/tiles/rebuild.sh`.
   - To check only that the pinned inputs still download and match (no Docker, no bucket):
     `bash scripts/tiles/rebuild.sh --fetch-only`.
   - It downloads the extract (MD5-checked) and the pinned style, sprites and fonts
     (SHA-256-checked, `infrastructure/tiles/sources.lock`).
   - It runs Planetiler, renders `bright-ru-v2` and checks the count per zoom, the minimum tile size
     and the total size (±30% of last month).
   - It ends with an upload **dry run**.
   - Peak about 2 GB of RAM, about 10 min.
3. **Spot check:** open a few tiles under `build/tiles/out/<date>/bright-ru-v2/15` and `/17`, then run
   it again with `--upload`.
   - Type the set name to confirm.
   - Only new or changed tiles are written; nothing is ever deleted.
   - It uses **only the scoped tiles token**, never the media keys.
4. **Purge:** in Cloudflare → Caching → Configuration → Custom purge → hostname
   `tiles.mushukistan.uz`.
5. **Gate:** `rebuild.sh --upload` ends with `scripts/tiles/verify_edge.sh`, which must print
   `GATE PASSED`.
   - It checks: status, WebP type, the 7-day header, CORS on Android-style and web-style requests,
     edge HIT on repeat, 304 on revalidation, no listing, public PUT refused, 404 for a missing
     tile.
   - Record the date and the extract timestamp in the private production notes.

**Missing tiles and the Cloudflare 404 cache:** a 404 may be cached at the edge as long as the
cache rule allows.
- In the tiles cache rule, check **Edge TTL → Status code TTL**. If the dashboard offers it on our
  plan, set **404 → 60 seconds**. (The Cloudflare docs do not say which plans have it; checked
  2026-11-30.)
- If it is not offered: always upload the **whole** set first, then purge (step 4). A purge
  clears any 404 cached during the upload.
- Never point the app at a prefix before its full upload has finished.

**Prefix rule: a new prefix only for a style change.** The prefix is
`bright-<label set>-<TILES_STYLE_VERSION>` (`sources.lock`), now `bright-ru-v2`.
- **Monthly data refresh:** keep the version; `rebuild.sh --upload` overwrites the same prefix, then
  purge. Differences are small, so a short mix of old and new tiles in caches does not show.
- **Style change** (`bright-patch.json`, a new upstream pin, a new label set):
  1. Bump `TILES_STYLE_VERSION` (v2 → v3) together with the style change.
  2. Render and upload the **whole** set to the new prefix, then run `verify_edge.sh` against it.
  3. Change the app's default `MUSHUKISTAN_TILE_BASE_URL` (`map_tiles.dart` + its test) in the same
     PR, then a web release; Android follows with its next build.
  4. Keep the old prefix until no released web or Android build uses it.
  This switches every user at once (new URLs, no mix with cached tiles), and `release-web rollback`
  returns to the old prefix.
- **Patch file:** zoom levels in `bright-patch.json` are **style** zooms. tileserver-gl renders a
  256-px tile *z* at style zoom *z − 1*, so `minzoom` N shows from app zoom N + 1. Entries change
  single `layout`/`paint` properties, `add` inserts layers, `null` removes a layer.
- `TILES_LABEL_SET=latin` writes `bright-latin-v2/`, a second prefix; the app picks it up only
  through `MUSHUKISTAN_TILE_BASE_URL`.

## Rollback

| Problem | Action |
|---|---|
| A rebuild looks wrong after upload | Upload the previous build again: `upload_tiles.py build/tiles/out/<previous date> bright-ru-v2 --apply bright-ru-v2` (keep the last two builds), then purge. Devices revalidate within 7 days. |
| A new style looks wrong after its release | `release-web rollback` to the previous web release: it uses the previous prefix (e.g. `bright-ru`), which stays untouched in the bucket. |
| Our tiles break the web map | `release-web rollback` to the previous web release: the old tile URL and old CSP return in minutes (owner runs `approve-rollback`). |
| Our tiles break the Android map | **Kill switch:** remove the custom domain `tiles.mushukistan.uz` from the bucket (R2 → bucket → Settings). The host stops resolving, every tile is a network error and falls back to OpenStreetMap; tiles already cached on the phone keep showing. Fix, re-add the domain, and the app returns by itself. Keep it short: all new tiles then load from OpenStreetMap. |
| Never | A Cloudflare **block** rule (403) on the tiles host: a 4xx never falls back, so users would see a **grey map**. |

The kill switch has not been tested in production. QA tests the same path with a build whose
base URL does not resolve.

## Attribution

Every map shows "© OpenMapTiles" (link `openmaptiles.org`) and "© OpenStreetMap contributors"
(link `openstreetmap.org/copyright`). The OSM Bright design (CC-BY 4.0) and the OpenMapTiles
schema ask for the first; the OpenStreetMap data (ODbL) needs the second. `osm_attribution_test.dart`
fails if a map draws tiles without them.
