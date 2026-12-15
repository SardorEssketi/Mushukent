# Self-hosted map tiles on Cloudflare R2: plan

Status: **built and live on the web since 2026-12-01** (Android with +18). Operations: `TILES_RUNBOOK.md`; client: `TILES_CLIENT_PLAN.md`. Originally: plan only, nothing built (2026-11-30). It replaces load-300 audit item P2 (deferred
2026-11-28) and supersedes the draft `docs/audits/load-300/TILES_SELFHOST_PLAN.md` on branch
`perf/fixes` (commit 75b1fa9). The provider comparison and the per-session tile measurement stay in
`TILE_PROVIDERS.md` on the same branch.

**Why:** all three maps load their basemap from `tile.openstreetmap.org`. The OSM tile usage policy
does not allow heavy app traffic. With Instagram promotion running, traffic can grow suddenly, and
if OSM blocks us the map goes blank for every user at once.

**Rule:** every tile is **rendered by us** from OpenStreetMap data (the Geofabrik Uzbekistan extract,
clipped to Tashkent). We never bulk-download tiles from `tile.openstreetmap.org` or any other
provider. OSM tiles are used only as an on-error fallback for single tiles (section 5).

Labels: **Verified** = measured, calculated or checked on 2026-11-30; **From code** = read in this
repository or in the flutter_map 8.3.1 package source; **Estimate**; **Not checked** (the spike in
section 9 closes these).

## 1. Format: raster XYZ PNG (recommended)

| | Raster XYZ (PNG/WebP) | Vector (PMTiles / MVT) |
|---|---|---|
| flutter_map support | built in (`TileLayer`), the same as today. Only the URL changes | needs a plugin. `vector_map_tiles` 8.0.0 (the latest, 2024-08) depends on `flutter_map ^7.0.2`. **We are on 8.3.1, so it does not resolve** (Verified, pub.dev) |
| Client change | URL template + `maxNativeZoom` + `fallbackUrl` | new dependency, style JSON, fonts and sprites in the app, on-device rendering |
| Low-end Android | decoding a PNG, which is cheap | rendering on the CPU, which needs device QA. Known to be heavy on low-end phones (Estimate) |
| Web | works today (CanvasKit fetches the tiles) | the plugin's web support would need its own test |
| Label language | baked into the tile: one tile set per language | switchable on the device from one data set |
| Size (Tashkent) | ~26k tiles per language, 0.3–0.8 GB (section 2) | one file, tens of MB (Estimate) |
| Rebuild | render + upload of changed tiles | one file upload |

**Recommendation: raster, 256-px PNG, z10–z17**, one set per label language.
- It is the only option that works with our flutter_map version without a dependency downgrade or
  a fork.
- WebP is about 25–35% smaller (Estimate) and Flutter decodes it on Android and on web. The spike
  measures both; PNG stays the default unless WebP saves at least 30%.
- `@2x` (512-px) tiles for sharper text on dense screens are a later option. Today's OSM tiles are
  also 256 px, so this is no regression.

### Look and labels

- **Style:** OSM Bright (OpenMapTiles), the closest open style to today's OSM look. Positron is the
  quieter alternative, so cat and lost-pet markers stand out more. **Owner decides.**
  - Rejected: openstreetmap-carto with Mapnik (the exact OSM look). It needs a PostGIS import and
    renderd; too heavy for one city.
- **Name coverage in Tashkent** (Overpass count, named `highway` ways in the map bounds, Verified):

  | Tag | Ways | Share |
  |---|---|---|
  | `name` | 13,841 | 100% |
  | `name:ru` | 13,349 | 96% |
  | `name:en` | 10,139 | 73% |
  | `name:uz` | 3,165 | **23%** |

  Which language the plain `name` tag is in: **mixed**. On an Overpass mirror with data from
  2026-07, `name` equals `name:ru` on 1,130 ways and `name:uz` on 2,885. So for most streets
  `name` matches neither, and the `ru` set needs `name:ru` first. The spike confirms this on
  current data.
- **The OpenMapTiles schema has no `uz`** in its 80-language list (Verified, `openmaptiles.yaml`).
  It does carry `name:ru`, `name:en` and the computed `name:latin`.
- **What is realistic:**
  - **`ru` set:** `coalesce(name:ru, name)`, Cyrillic, 96% coverage. For the app's default language
    (Russian).
  - **`latin` set:** `coalesce(name:latin, name)`, Latin script. For `uz` and `en`. Uzbek is
    officially written in Latin script, and `name:en` / `name:latin` fill most gaps.
  - **A true `uz` set:** only 23% of streets have `name:uz`. It would also need Planetiler's
    language list extended (Not checked). **Not worth it now**; revisit if coverage grows.
- **Recommendation:** two sets, `ru` and `latin`, chosen from the app language.

## 2. Coverage

- **Bounds** (From code):
  - main map `tashkentMapBounds`: lat 41.18–41.43, lon 69.05–69.47, min zoom 12.5;
  - observation and lost-pet pickers: same latitudes, but lon 69.05–**69.42**, min zoom **11**.
    Two separate copies of the bounds; the switch merges all three into one shared constant.
- **Render area:** the union of those bounds, plus a margin, because flutter_map loads tiles beyond
  the visible edge (`panBuffer` 1):
  - 2 extra tiles per side at z10–13, which also covers wide desktop browsers at the lowest zoom;
  - 1 extra tile per side at z14–17.
- **Zoom z10–z17:**
  - z10 is a safety margin; the pickers stop at z11 and the main map at 12.5.
  - **z18 is not rendered.** The maps allow zoom 18, and with `maxNativeZoom: 17` flutter_map shows
    z17 tiles scaled 2×. That would nearly quadruple the tile count (+75,705) for a slight
    sharpness gain.

| Zoom | Tiles in bounds | With margin | Cumulative |
|---|---|---|---|
| 10 | 4 | 36 | 36 |
| 11 | 12 | 56 | 92 |
| 12 | 24 | 80 | 172 |
| 13 | 80 | 168 | 340 |
| 14 | 320 | 396 | 736 |
| 15 | 1,209 | 1,353 | 2,089 |
| 16 | 4,697 | 4,977 | 7,066 |
| 17 | 18,788 | 19,344 | **26,410** |
| (18, not rendered) | 74,601 | 75,705 | (102,115) |

(Verified by calculation, Web Mercator, from the bounds above.)

- **Size (Estimate):** 10–30 KB per tile, i.e. 0.26–0.8 GB per language set and **0.5–1.6 GB for
  `ru` + `latin`**. One OSM z13 tile over the city is 20.5 KB (Verified, a single header check).
  The spike measures our own sizes.
- **Panning outside the bounds:** all three maps use `CameraConstraint.contain`, so the camera stays
  inside (From code) and the margin covers the extra tiles loaded at the edge. If a tile is still
  missing, our host answers 404, flutter_map loads that one tile from the fallback (section 5), and
  the map never shows a hole.

## 3. Free-tier fit

### Current R2 usage (read-only check, 2026-11-30)

- **Storage:** under 0.1 GB, about 1% of the free 10 GB. Verified with a single `ListObjectsV2`
  listing of the media bucket from the workstation; totals only.
- **Monthly Class A / Class B operations:** **Not checked**. The S3 API does not report them; they
  are on the Cloudflare dashboard (R2 → Overview) or its analytics API, which needs a token we do
  not have. The owner reads them off the dashboard.
- Media reads go through the Cloudflare-proxied media domain with cache rules (production record,
  not re-verified), so their Class B count should be low.

### Projected tile traffic

Planning figure from the measurement in `TILE_PROVIDERS.md`: **200 tiles per phone map session**,
cold (no disk cache). On Android, flutter_map's disk cache serves repeat sessions, so these numbers
are an upper bound.

| Daily active map users | 1 session/day | 3 sessions/day |
|---|---|---|
| 30 | 180k tiles/month | 540k |
| 300 | 1.8M | 5.4M |
| 3,000 | 18M | 54M |

| Free tier (per account) | Limit | Tiles in R2 | Within the free tier? |
|---|---|---|---|
| Storage | 10 GB-month | 0.5–1.6 GB (2 sets), plus under 0.1 GB of media | **yes**, ~6× headroom |
| Class A (writes) | 1M/month | first upload ~53k PUTs (2 × 26,410) plus ~60 list calls. A monthly rebuild writes only changed tiles, at most ~53k | **yes**, ≤ 6% |
| Class B (reads), **with** the Cloudflare cache | 10M/month | only cache misses: about distinct tiles × sets × edge locations × refills ≈ 0.1–0.5M/month at any user count (Estimate) | **yes** |
| Class B (reads), **without** the cache | 10M/month | every tile request | yes at 30 and 300 users; **no at 3,000**: 18M is ~$2.9/month, 54M ~$15.8/month ($0.36 per extra million) |
| Egress | free on R2 | | yes |

**Where the free tier ends:**
- **Reads:** only if the edge cache is bypassed. That happens with an `r2.dev` URL or a missing
  cache rule, at about 1,700 daily users with one session each.
- **Storage:** only if the bounds grow to the whole Tashkent region (5–15 GB per set, section 8).
- **Writes:** only if a region-sized set is fully rewritten every month.

So the cache rule in section 4 is what keeps this free.

## 4. Serving: separate bucket behind a custom domain

- **Separate bucket `mushukistan-tiles`, not a prefix in the media bucket.**
  - `rclone sync` deletes whatever is not in the source. Aimed at the wrong prefix of the media
    bucket, it would delete user photos.
  - A separate bucket also gets its own API token, so the tile job can never touch media.
  - The free tier is per account, so a second bucket costs nothing extra.
- **Custom domain `tiles.mushukistan.uz`** (free: no DNS record exists, Verified 2026-11-30).
  It is connected from the bucket's settings, on the Cloudflare zone the site already uses.
  - **`r2.dev` stays disabled.** It is rate-limited, not meant for production, and is never cached
    by Cloudflare.
- **Layout:** `/<style>-<set>/{z}/{x}/{y}.png`, e.g. `/bright-ru/15/21961/12216.png`.
  - Paths stay the same across monthly rebuilds, so old Android builds keep working.
  - A new style gets a new name (`positron-ru`, ...), and the old set is deleted once no client
    uses it.
- **Object headers** (set on upload): `Content-Type: image/png`,
  `Cache-Control: public, max-age=604800` (7 days).
  - These are the same 7 days OSM sends today. flutter_map's disk cache on Android and browsers
    both honour them (From code).
  - After 7 days the app revalidates with `If-None-Match` and gets a small 304.
- **Cloudflare cache rule** (free plan) for hostname `tiles.mushukistan.uz`:
  - eligible for cache;
  - edge TTL 30 days (ignore origin);
  - browser TTL "respect origin".
- **CORS:** the web build fetches tiles from script, so the response must carry
  `Access-Control-Allow-Origin`.
  - **Gotcha:** R2 adds the CORS headers only when the request has an `Origin` header. If an Android
    request (no `Origin`) fills the edge cache first, the cached copy has no CORS header and the web
    map breaks.
  - **Fix:** a Cloudflare **response header transform rule** on the tiles host that always sets
    `Access-Control-Allow-Origin: *`. The tiles are public and sent without credentials.
  - Also add a bucket CORS policy (`GET`, `HEAD`, origin `*`).
  - Behaviour on cached responses: **Not checked**. The spike tests it: one request without
    `Origin`, then one with.
- **CSP** (`infrastructure/nginx/default.conf`, a web release): add `https://tiles.mushukistan.uz`
  to `connect-src`.
  - Keep `https://tile.openstreetmap.org` while the fallback exists.
  - `img-src` already allows `https:`.
- **No public listing or writing:**
  - R2 buckets are private by default.
  - A custom domain serves `GET`/`HEAD` of single objects only; listing works only through the S3
    API with credentials.
  - **Writes** use one API token: **Object Read & Write, scoped to `mushukistan-tiles` only**. It is
    kept in a gitignored file on the render machine and is never the media token.
  - The spike checks that `GET /` and `PUT` on the custom domain fail.

## 5. Client switch

- **One shared constant** for the bounds, and the tile URL from
  `--dart-define=MUSHUKISTAN_TILE_URL`, defaulting to
  `https://tiles.mushukistan.uz/bright-{set}/{z}/{x}/{y}.png`.
  - `{set}` is `ru` for Russian and `latin` for Uzbek and English. Passed via
    `additionalOptions`.
  - The language decides the URL, so switching language reloads the tiles.
- **All three `TileLayer`s** (`map_screen.dart`, `add_observation_location_screen.dart`,
  `lost_pet_create_screen.dart`) get:
  - the URL;
  - `maxNativeZoom: 17`;
  - `fallbackUrl: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png'`;
  - the existing `userAgentPackageName`.
- **Fallback behaviour** (From code, flutter_map 8.3.1):
  - When our tile fails (error, 404, timeout), flutter_map retries that one tile from `fallbackUrl`.
  - Fallback tiles are **not written to the disk cache**, so OSM only sees requests while our host
    is failing.
  - Fallback tiles show OSM's look and labels, so a partial outage looks patchy but never blank.
  - The URL with a fallback also skips flutter_map's in-memory tile cache (draft plan's reading of
    the package source).
  - **OpenFreeMap cannot be the fallback:** it serves vector tiles only ("not providing raster tile
    hosting", Verified, project README), so it would need the vector plugin we cannot use.
  - So the fallback is OSM, on error only. That is light, occasional use, which the policy allows.
- **Optional, same change:** `tileDisplay: TileDisplay.instantaneous()`, so tiles from the disk
  cache appear without the 100 ms fade. The fade made cached tiles look as if they were downloading
  (finding of 2026-11-30).
- **Tests:** a widget test pins the URL template per language, `maxNativeZoom`, `fallbackUrl` and
  the attribution on all three maps.
- **Riding on Android +18: yes**, on one condition: the tiles host must be live and verified **before**
  +18 is rolled out.
  - Otherwise every tile first fails on our host and then loads from OSM: slower than today, though
    it still works.
  - Web ships in a `release-web` release with the CSP change. Backend and API are not involved.

## 6. Monthly rebuild

**Where: the owner's laptop** (Docker is installed), not the Oracle VM.
- The render is small: ~53k tiles, an estimated 20–40 min a month.
- The official Planetiler and tileserver-gl images are x86-64. arm64 images for an Ampere VM are
  **Not checked**.
- The write token stays on one machine the owner controls, and no new host has to be secured.
- **Memory:** run it when no load test is active. Planetiler for a city fits in a 1–2 GB heap
  (Estimate), within the laptop's usual 2.5 GB free.
- The Oracle VM becomes worth it only for an unattended cron once arm64 works. That is a later
  option.

**Never on the production server.**

**Toolchain:** everything runs in Docker, with versions pinned by digest in the script.
1. **Data:** `https://download.geofabrik.de/asia/uzbekistan/uzbekistan-latest.osm.pbf`.
   - 126 MB on 2026-11-30, rebuilt daily (Verified). Check its `.md5`.
2. **Vector tiles:** Planetiler with the OpenMapTiles profile, run directly on the country extract
   with `--bounds=69.0,41.13,69.52,41.48` (the bounds plus ~5 km), giving an `.mbtiles`.
   - No osmium step is needed.
   - Planetiler's one-time extra sources (water polygons, Natural Earth) are about 1 GB (Estimate)
     and are cached between runs.
3. **Raster:** tileserver-gl serves that `.mbtiles` with our style (`bright-ru`, `bright-latin`)
   on `localhost` only.
   - A small script (Python, `scripts/tiles/render.py`) requests every tile of section 2 from that
     local server and writes `build/tiles/<YYYYMMDD>/<style>-<set>/{z}/{x}/{y}.png`.
4. **Checks**, each one stops the run:
   - the tile count per zoom equals the table in section 2;
   - no tile is under 100 bytes;
   - the total size is within ±30% of last month's;
   - 5 fixed sample tiles per set are saved as PNGs for a quick visual look.
5. **Upload:** `rclone sync --checksum` to the tiles bucket.
   - First a `--dry-run` that prints the number of changed tiles.
   - Rendering is deterministic for unchanged data (Estimate), so only changed tiles are written.
   - `--checksum` compares the MD5 in the listing, so there is no per-object HEAD.
   - The object headers of section 4 are set with `--header-upload`.
6. **Purge** the tiles hostname from the Cloudflare cache.
   - Purge by hostname is reportedly on all plans; **Not checked** on our account. Otherwise
     "purge everything" works and also clears the web app's cached assets, which is harmless.
7. **Smoke:** fetch 3 tiles per set through the public URL: 200, `image/png`, CORS header present.

**Script:** `scripts/tiles/rebuild.sh` (to write). Dry-run by default; the upload asks for a typed
confirmation, like the deploy scripts. The style JSON, fonts and sprites are versioned in
`infrastructure/tiles/`.

**Rollback:**
- The last two builds stay on the laptop under `build/tiles/` (gitignored).
- Rollback = `rclone sync` of the previous build, then a purge. Minutes, and within the free tier.
- Devices that cached a bad tile keep it until their 7-day freshness runs out. That is why step 4
  checks before every upload.
- **Emergency:** delete the bad set. Every tile then falls back to OSM until the fixed set is
  uploaded. Keep that short; it is the heavy OSM use we are moving away from.

**When:**
- monthly (calendar reminder; Geofabrik data is daily, so any day works);
- after a style change;
- not during a promotion peak.

**Record:** the date and the extract's timestamp go into the private production notes, not the repo.

## 7. Attribution and licences

- **"© OpenStreetMap contributors"**, linked to openstreetmap.org/copyright, is already on all three
  maps (`OsmAttribution`, From code on main). It stays: the tiles are still OSM data (ODbL).
- **Add "© OpenMapTiles"** as a second line in the same widget. The OSM Bright / Positron styles and
  the OpenMapTiles schema are CC-BY and ask for it. The exact required wording is **Not checked**
  (spike: read `LICENSE.md` of the chosen style).
- The Lost Pet form's small embedded map uses a compact, always-visible line «© OpenMapTiles ©
  OpenStreetMap» (tap: the OSM licence page) instead of the five-second popup, which covered a third
  of that map (QA P18). The Map tab and the location picker keep the popup.
- The app also ships the 13 Tashkent district boundaries from OpenStreetMap (relations listed in
  `frontend/lib/core/location/tashkent_districts_data.dart`, simplified to about 30 m) to name a
  picked point offline (QA P15). That file is a derived database: it carries the ODbL notice and
  stays public in the repository under the same licence; the map credit already names OpenStreetMap.
- Noto fonts (OFL), Planetiler (Apache-2.0) and tileserver-gl (BSD-2) need no on-map attribution.
- **ODbL:**
  - PNG tiles are a Produced Work, so share-alike does not apply to them.
  - The `.mbtiles` stays on the laptop and is never published. Publishing it later would mean
    offering it under ODbL.

## 8. Risks

| Risk | Effect | Mitigation |
|---|---|---|
| R2 or the tiles domain is down | our tiles fail | Per-tile fallback to OSM. Android also has its disk cache. The web app itself is behind Cloudflare, so a full Cloudflare outage takes the site down regardless. |
| The cache rule is missing or broken | every tile read is a Class B op | free up to ~1,700 daily users. The smoke checks `cf-cache-status: HIT` on a second request |
| Cached response without CORS | web map blank, Android fine | response header transform rule (section 4), tested in the spike |
| A rebuild fails half-way | nothing changes: the upload only runs after all checks pass | the previous set stays live |
| A bad set is uploaded | wrong or ugly tiles, which the fallback does **not** catch (it only covers errors) | pre-upload checks and sample PNGs; rollback from the local copy |
| The laptop is lost | no rebuilds; tiles keep serving | the style is in the repo and the token can be revoked and recreated |
| The token leaks | someone can overwrite tiles (not media) | bucket-scoped token, revoke it |
| Bounds grow beyond Tashkent | Tashkent region: 557k tiles per set, 5–15 GB. That passes the free 10 GB with 2 sets (~$0.1–0.3/month over) and takes a few hours to render | Region: same approach. All of Uzbekistan: pre-render z10–14 country-wide plus cities at z15–17, or move to vector once the plugin supports flutter_map 8. Decide when the bounds change. |
| OSM blocks us before the switch | blank map | this plan; the fallback is not a defence before we are on our own tiles |

## 9. Effort and order

| # | Step | Who | Effort |
|---|---|---|---|
| 1 | **Spike:** toolchain in Docker; render z14–15 of `bright-ru` and `bright-latin`; measure PNG vs WebP size; look at the labels; read the style licence | agent | **S** (½ day) |
| 2 | **Owner setup:** bucket, custom domain, cache rule, response header transform rule, bucket CORS, scoped token (section 10) | owner | **S** (1 h) |
| 3 | Spike part 2: upload z14–15 to the bucket, then test CORS with and without `Origin`, cache HIT, listing and `PUT` refused | agent | **S** |
| 4 | `rebuild.sh` + `render.py` with checks; first full render and upload of both sets | agent | **M** (1 day) |
| 5 | Client: shared bounds, URL per language, `maxNativeZoom`, `fallbackUrl`, second attribution line, CSP, tests | agent | **S–M** (½ day) |
| 6 | QA: low-end Android and web, both sets, all three maps, offline/airplane mode, tiles host blocked (fallback) | owner + agent | **S** (½ day) |
| 7 | Release: web (`release-web`, with CSP), then Android +18 | owner gates | **S** |

Total **~3 days of work**, then ~30 min a month. Steps 1 and 2 can run in parallel. Nothing on the
API server changes.
