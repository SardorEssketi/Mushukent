#!/usr/bin/env bash
# Monthly rebuild of the self-hosted basemap (docs/maps/TILES_RUNBOOK.md).
# Runs on the owner's workstation with Docker. NEVER on the production server.
#
#   bash scripts/tiles/rebuild.sh --fetch-only  # download the pinned inputs, verify their MD5/SHA-256,
#                                            # build the style; no Docker, no render, no bucket access
#   bash scripts/tiles/rebuild.sh            # render + checks + upload DRY RUN (default)
#   bash scripts/tiles/rebuild.sh --upload   # same, then asks you to type the set name to upload,
#                                            # then runs the edge gate (verify_edge.sh)
#
# Environment:
#   TILES_LABEL_SET               ru (default) | latin   -> tile set bright-<set>
#   TILES_WORKDIR                 work folder (default: build/tiles, gitignored)
#   MUSHUKISTAN_TILES_TOKEN_FILE  scoped tiles token file (needed for the dry run and the upload)
# Peak memory ~2 GB, ~10 min. Never deletes anything in the bucket.
set -euo pipefail
export MSYS_NO_PATHCONV=1   # Git Bash: keep /data container paths as they are

# Windows (Git Bash): use D:/... paths so Windows Python and Docker read them; plain pwd elsewhere.
ROOT=$(cd "$(dirname "$0")/../.." && { pwd -W 2>/dev/null || pwd; })
# shellcheck disable=SC1091
source <(grep -E '^[A-Z0-9_]+=' "$ROOT/infrastructure/tiles/sources.lock")
SET=${TILES_LABEL_SET:-ru}
STYLE_DIR="bright-$SET"                                   # style folder built by make_style.py
STYLE_SET="bright-$SET${TILES_STYLE_VERSION:+-$TILES_STYLE_VERSION}"  # bucket prefix, e.g. bright-ru-v2
W=${TILES_WORKDIR:-$ROOT/build/tiles}
DATE=$(date +%Y%m%d)
OUT="$W/out/$DATE"
UPLOAD=${1:-}
SERVER=tiles-rebuild-server

step() { printf '\n== %s\n' "$*"; }
need() { command -v "$1" >/dev/null || { echo "missing: $1"; exit 1; }; }
sha_ok() { [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ] || { echo "SHA-256 mismatch: $1"; exit 1; }; }
for c in curl python unzip sha256sum md5sum; do need "$c"; done
if [ "$UPLOAD" != "--fetch-only" ]; then
  need docker
  docker info >/dev/null 2>&1 || { echo "Docker is not running"; exit 1; }
fi
mkdir -p "$W/data" "$W/styles/osm-bright" "$W/serve/styles" "$W/out"

step "1/7 OSM extract"
curl -sSL -o "$W/data/extract.osm.pbf" "$OSM_EXTRACT_URL"
curl -sSL -o "$W/data/extract.osm.pbf.md5" "$OSM_EXTRACT_URL.md5"
[ "$(md5sum "$W/data/extract.osm.pbf" | cut -d' ' -f1)" = "$(cut -d' ' -f1 "$W/data/extract.osm.pbf.md5")" ] \
  || { echo "extract MD5 mismatch"; exit 1; }
ls -l "$W/data/extract.osm.pbf"

step "2/7 style, sprites, fonts (pinned)"
S="$W/styles/osm-bright"
curl -sSfL -o "$S/style.json" "$STYLE_REPO/$STYLE_COMMIT/style.json"; sha_ok "$S/style.json" "$STYLE_JSON_SHA256"
curl -sSfL -o "$S/sprite.json" "$STYLE_REPO/$SPRITE_COMMIT/sprite.json"; sha_ok "$S/sprite.json" "$SPRITE_JSON_SHA256"
curl -sSfL -o "$S/sprite.png" "$STYLE_REPO/$SPRITE_COMMIT/sprite.png"; sha_ok "$S/sprite.png" "$SPRITE_PNG_SHA256"
curl -sSfL -o "$S/sprite@2x.json" "$STYLE_REPO/$SPRITE_COMMIT/sprite@2x.json"; sha_ok "$S/sprite@2x.json" "$SPRITE2X_JSON_SHA256"
curl -sSfL -o "$S/sprite@2x.png" "$STYLE_REPO/$SPRITE_COMMIT/sprite@2x.png"; sha_ok "$S/sprite@2x.png" "$SPRITE2X_PNG_SHA256"
if [ ! -d "$W/serve/fonts/Noto Sans Regular" ]; then
  curl -sSfL -o "$W/data/fonts.zip" "$FONTS_ZIP_URL"; sha_ok "$W/data/fonts.zip" "$FONTS_ZIP_SHA256"
  unzip -q -o "$W/data/fonts.zip" "Noto Sans Regular/*" "Noto Sans Bold/*" "Noto Sans Italic/*" -d "$W/serve/fonts"
  rm -f "$W/data/fonts.zip"
fi
python -I "$ROOT/scripts/tiles/make_style.py" "$S" bright "$SET" "$W/serve/styles" \
  "$HIDDEN_LAYERS" "$ROOT/infrastructure/tiles/bright-patch.json"
cat > "$W/serve/config.json" <<JSON
{
  "options": { "paths": { "root": "/data", "fonts": "fonts", "styles": "styles", "mbtiles": "." },
               "serveAllFonts": true },
  "styles": { "$STYLE_SET": { "style": "$STYLE_DIR/style.json" } },
  "data": { "tashkent": { "mbtiles": "tashkent.mbtiles" } }
}
JSON
if [ "$UPLOAD" = "--fetch-only" ]; then
  echo "FETCH-ONLY OK: extract MD5, style/sprite/font SHA-256 verified; style $STYLE_SET built in $W/serve/styles"
  exit 0
fi

step "3/7 vector tiles (Planetiler)"
docker run --rm -e JAVA_TOOL_OPTIONS=-Xmx2g -v "$W/data:/data" "$PLANETILER_IMAGE" \
  --osm-path=/data/extract.osm.pbf --download --bounds="$PLANETILER_BOUNDS" \
  --output=/data/tashkent.mbtiles --force >"$W/out/planetiler-$DATE.log" 2>&1 \
  || { tail -20 "$W/out/planetiler-$DATE.log"; exit 1; }
cp "$W/data/tashkent.mbtiles" "$W/serve/tashkent.mbtiles"

step "4/7 raster render ($STYLE_SET, WebP, z10-17) + checks"
docker rm -f "$SERVER" >/dev/null 2>&1 || true
docker run -d --name "$SERVER" -p 127.0.0.1:8080:8080 -v "$W/serve:/data" "$TILESERVER_IMAGE" \
  --config /data/config.json >/dev/null
trap 'docker rm -f "$SERVER" >/dev/null 2>&1 || true' EXIT
for _ in $(seq 1 60); do curl -sf -o /dev/null "http://127.0.0.1:8080/styles/$STYLE_SET/style.json" && break; sleep 2; done
rm -rf "$OUT"
python -I "$ROOT/scripts/tiles/render_full.py" http://127.0.0.1:8080 "$STYLE_SET" webp "$OUT"
docker rm -f "$SERVER" >/dev/null

step "5/7 size check against the previous build (+-30%)"
PREV=$(ls -1d "$W"/out/2* 2>/dev/null | grep -v "/$DATE\$" | tail -1 || true)
if [ -n "$PREV" ] && [ -f "$PREV/manifest.json" ]; then
  python -I - "$PREV/manifest.json" "$OUT/manifest.json" <<'PY'
import json, sys
old, new = (json.load(open(p))["total_mb"] for p in sys.argv[1:3])
print(f"previous {old} MB, now {new} MB")
sys.exit(0 if 0.7 * old <= new <= 1.3 * old else "total size changed by more than 30%: look before uploading")
PY
else
  echo "no previous build to compare (first run)"
fi
echo "Spot check before uploading: open a few tiles under $OUT/$STYLE_SET/15 and /17."

step "6/7 upload"
VENV="$W/venv"
[ -d "$VENV" ] || python -m venv "$VENV"
PY=$(ls "$VENV"/Scripts/python.exe "$VENV"/bin/python 2>/dev/null | head -1)
"$PY" -c "import boto3" 2>/dev/null || "$PY" -m pip install -q boto3==1.43.55
"$PY" -I "$ROOT/scripts/tiles/upload_tiles.py" "$OUT" "$STYLE_SET"
if [ "$UPLOAD" != "--upload" ]; then
  echo "Dry run only. Rerun with --upload to upload this build."
  exit 0
fi
read -r -p "Type '$STYLE_SET' to upload this build: " typed
[ "$typed" = "$STYLE_SET" ] || { echo "not confirmed; nothing uploaded"; exit 1; }
"$PY" -I "$ROOT/scripts/tiles/upload_tiles.py" "$OUT" "$STYLE_SET" --apply "$STYLE_SET"

step "7/7 edge gate"
bash "$ROOT/scripts/tiles/verify_edge.sh" tiles.mushukistan.uz "$STYLE_SET"
echo "Now purge the hostname tiles.mushukistan.uz in Cloudflare (Caching > Configuration > Custom purge)."
