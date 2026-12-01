# Self-hosted tiles: client switch plan (+18)

Status (2026-12-01): **implemented; web live, Android pending.**
- Code: PR #29, merged as `main` commit `2a7b2ed`.
- Web: released as `20261130-2a7b2ed-self-hosted-tiles` on 2026-12-01, verified (see the release
  record in `docs/DEPLOYMENT.md`).
- Android: still on OpenStreetMap until **+18** (see "Android: how the tiles reach +18" below).
- Operations: `docs/maps/TILES_RUNBOOK.md`.

The plan below is kept as written on 2026-11-30, with three changes made in the implementation:
- **Branch:** an own branch from `main` (`feat/self-hosted-tiles`) and an early web release, not
  `feat/analytics-funnel` (owner decision).
- **Fade-in:** turned off.
- **`tileBounds`:** set to the coverage, so tiles outside it are never requested.

## Android: how the tiles reach +18

There is **no +18 build for now** (owner, 2026-12-01). The tiles reach Android only through +18,
built together with the analytics work.
- **Before the +18 build, `feat/analytics-funnel` must contain `main` with the tiles commits**
  (`2a7b2ed` or later): merge `main` into it, or build +18 from `main` after the analytics PR is
  merged. A +18 built from the analytics branch alone would still load OpenStreetMap.
- **Merge check, 2026-12-01:** `git merge-tree` of the local `feat/analytics-funnel` (`0eb36b7`)
  with `main` `2a7b2ed` gave **no conflicts**. The analytics changes do not touch the map files.
- **Not on GitHub:** on 2026-12-01 `feat/analytics-funnel` existed only in the owner's local
  checkout. Push it before relying on it.
- **Checks on the +18 build:**
  - its `main.dart.js` (web) and APK contain `tiles.mushukistan.uz/bright-ru`;
  - `flutter test test/features/map/map_tiles_test.dart` passes on the merged tree;
  - then the device QA in section 5.


**What is live:** `https://tiles.mushukistan.uz/bright-ru/{z}/{x}/{y}.webp`, uploaded to R2 bucket
`mushukistan-tiles`.
- Style: OSM Bright, Russian labels, its POI icons hidden, metro stations shown.
- Coverage: z10–17, 26,410 tiles, 158.8 MB.
- The edge gate (`verify_edge.sh`) passed on 2026-11-30. No app uses the host yet.

Labels: **From code** = read in this repository or in the flutter_map 8.3.1 / http package
source; **Verified**; **Not checked**.

## 0. Branch

The work goes on **`feat/analytics-funnel`** as separate commits (one PR), as the owner asked. No
blocker, with three notes:

1. **Release coupling.** That branch waits for the owner's full analytics list before any release.
   - So the tiles switch waits too, during the Instagram promotion, which is when the OSM risk is
     highest.
   - The tiles commits touch only map files, the attribution widget, nginx CSP and new scripts.
     None of them overlap the analytics changes (From code: the branch changes backend analytics,
     auth, notifications, site and privacy files).
   - **If the analytics release slips, the tiles commits can be cherry-picked onto a small branch
     from main for an earlier web release.** No conflicts are expected.
2. The main worktree on that branch has unrelated uncommitted changes (`.gitignore`, untracked
   `docs/qa/` and `loadtest/`). Only the tiles files are staged.
3. The agent cannot fetch from GitHub, so it cannot confirm that the local branch equals the pushed
   one. The owner checks before the agent commits (`git log -1 origin/feat/analytics-funnel` on
   their side).

## 1. Tile URL and config

- **One build-time setting:** `--dart-define=MUSHUKISTAN_TILE_BASE_URL`, defaulting to
  `https://tiles.mushukistan.uz/bright-ru`.
  - The client appends `/{z}/{x}/{y}.webp`.
  - A `latin` set (`.../bright-latin`) or a dated prefix (`.../bright-ru-20270101`) is a change to
    that value only.
  - It is still **build-time**: web takes effect with the next web release, Android with the next
    build.
  - A runtime switch (for example served by the API) would be an architecture change. It is not
    part of this plan.
- **New file `lib/features/map/application/map_tiles.dart`** holds:
  - the base URL;
  - the fallback template `https://tile.openstreetmap.org/{z}/{x}/{y}.png`;
  - the coverage constants (z10–17, bounds);
  - the HTTP client (section 3);
  - **one factory**, `buildMapTileLayer()`.
- **All three `TileLayer`s** use that factory: `map_screen.dart`,
  `add_observation_location_screen.dart` and `lost_pet_create_screen.dart`. The three copies of the
  URL disappear.
- **Layer settings:**
  - `maxNativeZoom: 17` (z18 shows z17 scaled up);
  - `minNativeZoom: 10`;
  - `userAgentPackageName` unchanged;
  - `NetworkTileProvider(httpClient: <our client>, silenceExceptions: true,
    attemptDecodeOfHttpErrorResponses: false)`.
- **Web CSP:** add `https://tiles.mushukistan.uz` to `connect-src` in
  `infrastructure/nginx/default.conf`.
  - Keep `https://tile.openstreetmap.org` for the fallback.
  - `img-src` already allows `https:`.
  - The CSP ships with the web release: `activate-web-release.sh` mounts the release's own
    `default.conf` (From code).
- **Optional, owner decides:** `tileDisplay: TileDisplay.instantaneous()`. Cached tiles then
  appear without the 100 ms fade, which made them look as if they were downloading.

## 2. Coverage: the camera stays inside the tiles

- **The camera already stays inside** (From code). All three maps use
  `CameraConstraint.contain`:
  - main map: `tashkentMapBounds`, zoom 12.5–18;
  - pickers: the same south, west and north, east 69.42 (inside), zoom 11–18.
  - So the tiles needed are z11–17 plus scaled z17. The tile set covers z10–17 with a margin of
    2 tiles (z10–13) and 1 tile (z14–17).
- **Change:** a `mapTileCoverage` constant (bounds + zoom range). A test asserts each map's camera
  bounds lie inside it and its `minZoom` ≥ 10.
- **Behaviour is unchanged:** no camera bound moves. The pickers' narrower east edge stays.
- **Very wide desktop browsers at the lowest zoom** can see past the margin. Those tiles return
  404 and show as **transparent** (the map's grey background), never OSM (section 3).

## 3. Fallback only on network errors, 5xx and timeouts, never on 404

**What flutter_map 8.3.1 does by itself** (From code, `image_provider.dart` lines 255–330):
- `fallbackUrl` is used after **any** failure:
  - a `ClientException` (network);
  - a non-200 status, which throws `NetworkImageLoadException`, **a 404 included**;
  - a decode error.
- So `fallbackUrl` alone would send every 404 to OSM. It cannot tell the cases apart.
- **The one path without a fallback:** a `RequestAbortedException` (from `package:http`).
  flutter_map treats it as a planned abort and returns a transparent tile. That tile has no
  fallback and is not cached, on disk or in memory.

**Our approach:** a small `http.BaseClient` wrapper, `CoverageAwareTileClient`. It is passed as
`httpClient` to `NetworkTileProvider` and wraps `RetryClient(Client())`, flutter_map's own default.

| Case | What the wrapper does | Result in the app |
|---|---|---|
| Our host returns 200 or 304 | passes it through | tile shown, cached 7 days (disk on Android, browser cache on web) |
| Our host returns **any 4xx** (404 outside coverage or missing, 403, 429) | reads and drops the body, throws `RequestAbortedException` | **transparent tile, no OSM request**, retried the next time the tile is needed |
| Our host returns **5xx** | passes it through (`RetryClient` first retries 503 three times) | flutter_map throws, so **OSM fallback for that tile** |
| **Network error**: DNS, TLS, connection reset; on web also CORS or a blocked request | the `ClientException` propagates | **OSM fallback for that tile** |
| **Timeout**: no response headers within 8 s | throws `TimeoutException` | **OSM fallback for that tile** |
| A request to OSM (the fallback itself) | passes it through unchanged | an OSM error gives a transparent tile (`silenceExceptions`) |

- **Package:** `RequestAbortedException` and `RetryClient` come from `package:http` 1.6.0.
  - It is already in the lock file as a transitive dependency.
  - The wrapper needs it as a **direct** dependency in `pubspec.yaml`, at the same locked version,
    so no new code enters the build.
  - `RequestAbortedException` extends `ClientException`. flutter_map catches it first (From code),
    so it never reaches the fallback branch.
- **Tiles on screen at once** are capped by flutter_map's `abortObsoleteRequests`, which the
  wrapper keeps: the abort trigger stays on the same request object.
- **Other 4xx statuses** (403, 429) count as "no fallback". This follows "only network errors, 5xx
  and timeouts".
- **Fallback tiles are never written to the disk cache** (From code: `cachePut` returns when
  `useFallback`). So OSM only sees requests while our host is failing.
- **Cloudflare and 404s:** the cache rule's 1-month edge TTL may also cache 404 responses. A tile
  that was briefly missing could then stay 404 at the edge.
  - Owner setup: in the tiles cache rule, set a status-code TTL for 404 of about 60 s.
  - Whether this is possible on our plan: **Not checked**.
  - Otherwise, purge after every upload (section 7 does this anyway).

## 4. Attribution

- **`OsmAttribution`** (`lib/core/widgets/osm_attribution.dart`) gets a second entry, so the credit
  reads **"© OpenMapTiles"** (link `https://openmaptiles.org/`) and **"© OpenStreetMap
  contributors"** (link unchanged).
  - It is already on all three maps (From code), so no screen changes.
  - The 5-second open-on-start behaviour stays.
- **(i) button overlap (cheap):** `RichAttributionWidget` defaults to the bottom right, under the
  main map's locate button. That is the overlap in the spike screenshots.
  - Set `alignment: AttributionAlignment.bottomLeft`, one parameter.
  - The bottom-left corner is free on the main map (Verified in the spike screenshots).
  - The two pickers are checked in widget tests (no overlap with their confirm button) and in
    QA.

## 5. Tests

**Automatic** (Flutter test suite, no network):
1. `CoverageAwareTileClient` with a fake inner client, one test per row of the section 3 table:
   - 200 and 304 pass through;
   - 404, 403 and 429 on our host give `RequestAbortedException`;
   - 500 and 503 pass through;
   - `SocketException` / `ClientException` propagate;
   - a slow response gives `TimeoutException` after 8 s (fake async);
   - an OSM host passes through unchanged.
2. **End to end through flutter_map** (`NetworkTileImageProvider` with our client and a recording
   fake):
   - a 404 on our host gives a transparent tile and **zero OSM requests**;
   - a 503, an error or a timeout gives exactly **one** request to the OSM URL;
   - a 200 WebP tile decodes. **Must-pass**: it proves the engine's WebP decoder, the same one
     Android uses.
3. **Factory:**
   - URL template = base URL + `/{z}/{x}/{y}.webp`, and the default base URL;
   - `maxNativeZoom` 17, `minNativeZoom` 10, the fallback template, `userAgentPackageName`.
4. **Coverage:** all three maps' camera bounds lie inside `mapTileCoverage`, with `minZoom` ≥ 10.
5. **Attribution:**
   - both credits present, both links opening the right URL;
   - alignment bottom left;
   - shown on all three maps (extends the existing `osm_attribution_test.dart`).
6. **Existing tests stay green:** `map_performance_test`, the map focus and picker tests, and
   `flutter analyze`.
7. **CSP:** an nginx config test (or a grep in CI) that `connect-src` contains the tiles host.

**WebP must-pass before the +18 release** (local, after the owner frees memory):
- **Web:**
  - a local build with our WebP tiles and every second tile column forced to fail;
  - the fallback serves Positron PNG from disk, so no OSM traffic;
  - screenshots in **Chrome** and **Firefox** show both, side by side;
  - Safari: by support table (14+, iOS 14+) unless someone tests it.
- **Engine:** test 2 above.
- **Real Android:** device QA below.

**Device QA for +18:**

| Platform | Check |
|---|---|
| Android | Map opens on our tiles: OSM Bright look, Russian labels, metro names visible. All three maps: main map, add-observation picker, lost-pet picker. |
| Android | Pan and zoom across the city, z12.5 to z18: no grey holes inside the bounds; at the edge, the camera stops before any transparent area. |
| Android | Airplane mode after one visit: the visited area shows from the disk cache; unvisited areas stay grey (OSM is unreachable too). No crash, no error text. |
| Android | Forced error: a QA build with `MUSHUKISTAN_TILE_BASE_URL=https://tiles-invalid.mushukistan.uz/bright-ru` (no DNS) shows OSM tiles everywhere, which proves the fallback. |
| Android | Forced 404: a QA build with base `.../does-not-exist` shows grey tiles and **no** OSM requests (proxy or logcat). |
| Android | Attribution: open on start, collapses to (i) bottom left, no overlap with the locate button or the pickers' buttons; both links open. |
| Android | Low-end phone: scroll smoothness similar to +17 (WebP decode cost). |
| Web | Chrome and Firefox (desktop + Android Chrome): map opens on our tiles; DevTools shows `.webp` from `tiles.mushukistan.uz`, `cf-cache-status: HIT` on reload, no CSP errors; no requests to `tile.openstreetmap.org` in normal use. |
| Web | Safari / iOS, if anyone has a device: map renders. |
| Both | Language switch to uz/en: still `bright-ru` (expected, ru only). |

## 6. Monthly rebuild in the repo

Files (no secrets, no production pins or screenshots):
- `scripts/tiles/`:
  - `make_style.py`, `render_full.py`, `upload_tiles.py`, `verify_edge.sh`;
  - a new `rebuild.sh` that chains: download + MD5 → Planetiler → tileserver-gl → render + checks
    → upload dry run → typed confirmation → upload → `verify_edge.sh`;
  - Docker images pinned by digest.
- `infrastructure/tiles/`:
  - `bright-patch.json` (hidden POI layers, metro filter);
  - `config.json` for tileserver-gl;
  - `sources.lock`: the style repo commit and the font zip SHA-256. Both are downloaded and
    verified, not committed.
- **Token:** `upload_tiles.py` reads the token path from `MUSHUKISTAN_TILES_TOKEN_FILE` and the
  account id from `R2_ACCOUNT_ID`. No hard-coded personal path.
- `.gitignore`: add `.r2-tiles.env*` and `build/tiles/`.
- **Runbook:** `docs/maps/TILES_RUNBOOK.md`, with a pointer from `docs/DEPLOYMENT.md`.

**Runbook entry (who and how):**
1. **Who:** the owner, or the agent on the owner's go, on the laptop. Never on the production
   server. Once a month, or after a style change.
2. `bash scripts/tiles/rebuild.sh`: downloads the extract, renders `bright-ru` and runs the checks
   (count per zoom, sizes, ±30% total). Docker is needed; peak about 2 GB of RAM, about 10 min.
3. The upload runs after the dry-run counts and a typed confirmation, using the scoped tiles token
   only. It writes changed tiles only and never deletes.
4. The owner purges `tiles.mushukistan.uz` in Cloudflare (Caching → Custom purge → hostname).
5. `verify_edge.sh` must print `GATE PASSED`. The date and the extract timestamp go into the
   private production notes.

**Rollback of a bad rebuild:** keep the previous `build/tiles/<date>/` locally, upload it again
with `upload_tiles.py`, then purge.

## 7. Rollback after the release

| What went wrong | Web | Android +18 |
|---|---|---|
| Tiles look wrong, or are missing in an area | re-upload the previous or fixed set + purge (no client change) | same: devices revalidate within 7 days. Faster: the kill switch below |
| Our tiles break the map | `release-web rollback` to the previous web release: back to OSM URL and old CSP in minutes (owner runs `approve-rollback`) | **kill switch:** remove the custom domain `tiles.mushukistan.uz` from the bucket. The host stops resolving, every request is a network error, and each tile falls back to OSM. Already cached tiles keep showing. Then fix, re-add the domain, and the app returns to our tiles by itself |
| A client bug in the tile code | `release-web rollback` | the kill switch above, then an Android +19 |

- **The kill switch relies on a network error, not a 4xx.** A Cloudflare block rule (403) would
  give a **grey map**, not OSM: 4xx never falls back.
- After the switch, DNS caches may answer for a few minutes (proxied records, TTL ~5 min,
  Estimate).
- The kill switch has **not been tested in production**. QA tests the same path with the
  forced-error build (section 5).
- While it is on, all new tiles come from OSM. That is the traffic we are moving away from, so
  keep it short.

## 8. Order of work, after the owner's go

1. Code on `feat/analytics-funnel` as separate commits:
   - (a) `map_tiles.dart` + client + factory + the three screens;
   - (b) attribution + alignment;
   - (c) CSP;
   - (d) tests;
   - (e) `scripts/tiles` + `infrastructure/tiles` + `.gitignore` + runbook.
2. The WebP must-pass (web Chrome/Firefox + engine test), once memory is free.
3. Full Flutter suite + analyze; CI green on the PR.
4. Device QA (section 5) on a QA build of +18.
5. Release with the analytics PR, under the usual gates: backend before web/AAB, as that branch
   requires. Afterwards, check `cf-cache-status` and the R2 Class B count on the dashboard.
