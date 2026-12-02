#!/usr/bin/env bash
# Gate before ANY client change: proves Cloudflare caches the tiles and that a tile first requested
# WITHOUT an Origin header (as Android does) still carries the CORS header when the web app asks.
# Read-only: GET/HEAD only, plus one refused PUT. Run only after the owner's Cloudflare setup and a
# test upload. usage: verify_edge.sh [host] [style-set]
set -u
HOST=${1:-tiles.mushukistan.uz}
SET=${2:-bright-ru-v2}
ORIGIN=https://mushukistan.uz
UA_ANDROID="Dart/3.9 (dart:io)"
fail=0
hdr() { tr -d '\r' | grep -i "^$1:" | head -1 | cut -d' ' -f2- ; }
check() { if [ "$2" = "$3" ]; then echo "PASS $1 ($2)"; else echo "FAIL $1: got '$2', want '$3'"; fail=1; fi; }

# Tiles never requested before in this run: a fresh query string forces a cache MISS first.
# (Cache rule must keep the query string in the cache key, the Cloudflare default.)
BUST="gate=$(date +%s)"
for T in 13/5672/3061 15/22689/12247 17/90759/48991; do
  URL="https://$HOST/$SET/$T.webp?$BUST"
  echo "== $URL"
  # 1. Android first: no Origin header.
  H1=$(curl -sS -D - -o /dev/null -A "$UA_ANDROID" "$URL")
  check "android status" "$(echo "$H1" | head -1 | awk '{print $2}')" "200"
  check "content-type" "$(echo "$H1" | hdr content-type)" "image/webp"
  check "cache-control from object" "$(echo "$H1" | hdr cache-control)" "public, max-age=604800"
  check "CORS on no-Origin request" "$(echo "$H1" | hdr access-control-allow-origin)" "*"
  echo "     first cf-cache-status: $(echo "$H1" | hdr cf-cache-status) (MISS expected)"
  # 2. Repeat from Android: must now be served by the edge.
  H2=$(curl -sS -D - -o /dev/null -A "$UA_ANDROID" "$URL")
  check "repeat cf-cache-status" "$(echo "$H2" | hdr cf-cache-status)" "HIT"
  echo "     android colos: $(echo "$H1" | hdr cf-ray | sed 's/.*-//') then $(echo "$H2" | hdr cf-ray | sed 's/.*-//')"
  # 3. Web app (Origin header) on its own fresh cache key: MISS then HIT, CORS header on both.
  #    (Requests with Origin may be cached separately; the header comes from the zone transform rule.)
  WURL="https://$HOST/$SET/$T.webp?$BUST&web=1"
  H3=$(curl -sS -D - -o /dev/null -H "Origin: $ORIGIN" "$WURL")
  check "web first cf-cache-status" "$(echo "$H3" | hdr cf-cache-status)" "MISS"
  check "web CORS on first (MISS)" "$(echo "$H3" | hdr access-control-allow-origin)" "*"
  H4=$(curl -sS -D - -o /dev/null -H "Origin: $ORIGIN" "$WURL")
  check "web repeat cf-cache-status" "$(echo "$H4" | hdr cf-cache-status)" "HIT"
  check "web CORS on repeat (HIT)" "$(echo "$H4" | hdr access-control-allow-origin)" "*"
  echo "     web colos: $(echo "$H3" | hdr cf-ray | sed 's/.*-//') then $(echo "$H4" | hdr cf-ray | sed 's/.*-//')"
  # 4. Revalidation the app does after 7 days: 304 with the ETag.
  ETAG=$(echo "$H2" | hdr etag)
  check "conditional GET" "$(curl -s -o /dev/null -w '%{http_code}' -H "If-None-Match: $ETAG" "$URL")" "304"
done

# 5. The bucket cannot be listed or written through the public host.
check "no listing at /" "$(curl -s -o /dev/null -w '%{http_code}' "https://$HOST/")" "404"
code=$(curl -s -o /dev/null -w '%{http_code}' -X PUT --data-binary 'x' "https://$HOST/$SET/gate-test.webp")
case $code in 401|403|405) echo "PASS public PUT refused ($code)";; *) echo "FAIL public PUT: $code"; fail=1;; esac
# 6. A tile outside the set is a plain 404 (the app then uses its per-tile fallback).
check "missing tile" "$(curl -s -o /dev/null -w '%{http_code}' "https://$HOST/$SET/17/1/1.webp")" "404"

[ $fail = 0 ] && echo "GATE PASSED" || { echo "GATE FAILED: no client change"; exit 1; }
