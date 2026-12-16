#!/usr/bin/env bash
# Offline tests for scripts/release/release.sh: stub docker/curl, throwaway directories. Never
# contacts a server, a Docker daemon or the network. Needs Linux (GNU coreutils, util-linux flock,
# GNU tar, python3). On Windows: bash scripts/release/tests/run_in_container.sh
#   bash scripts/release/tests/test_release_sh.sh
set -uo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../../.." && pwd)"
RS="$REPO/scripts/release/release.sh"
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
fails=0; total=0
OLD=aaaaaaa NEWC=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb NEW7=bbbbbbb
CANARY=supersecret-canary-value-123

ok()   { total=$((total+1)); echo "PASS  $1"; }
bad()  { total=$((total+1)); fails=$((fails+1)); echo "FAIL  $1"; [ -n "${2:-}" ] && echo "$2" | tail -25 | sed 's/^/        /'; }
expect() { # description, condition (string evaluated by bash), output for diagnostics
  if eval "$2"; then ok "$1"; else bad "$1" "${3:-}"; fi
}

# ------------------------------------------------------------------ fixture
setup() {  # setup [web|backend|both] -> fresh production model + artifact + plan
  local scope="${1:-both}"
  rm -rf "$T/w"; mkdir -p "$T/w"; W="$T/w"; R="$W/releases"; F="$W/flags"; mkdir -p "$R" "$F" "$W/backups" "$W/logs" "$W/bin"
  B="$R/20261206-$OLD-backend"; N="$R/20261208-$OLD-web"
  for d in "$B" "$N"; do
    mkdir -p "$d/infrastructure/nginx"
    for f in docker-compose.yml docker-compose.prod.yml docker-compose.notifications.yml; do echo "services: {} # $f" > "$d/$f"; done
    echo "server {}" > "$d/infrastructure/nginx/default.conf"
    cat > "$d/docker-compose.notification-release.yml" <<EOF
# legacy overlay
services:
  backend:
    image: mushukistan-backend:$OLD
    command: ["uvicorn", "app.main:app", "--host", "0.0.0.0", "--port", "8000"]
    healthcheck:
      start_interval: 2s
  notification-worker:
    image: mushukistan-backend:$OLD
EOF
    printf 'APP_ENV=production\nAPP_RELEASE=%s\nPOSTGRES_PASSWORD=%s\nJWT_SECRET_KEY=%s\nTELEGRAM_BOT_TOKEN=TESTTOKEN\nTELEGRAM_OPS_CHAT_ID=42\n' "$OLD" "$CANARY" "$CANARY" > "$d/.env"
    chmod 600 "$d/.env"
  done
  mkdir -p "$N/frontend/build/web" "$N/website/dist"
  echo "old bundle" > "$N/frontend/build/web/main.dart.js"; echo old > "$N/frontend/build/web/index.html"; echo landing > "$N/website/dist/index.html"
  mkdir -p "$B/frontend/build" "$B/website"; ln -s "$N/frontend/build/web" "$B/frontend/build/web"; ln -s "$N/website/dist" "$B/website/dist"
  # docker model
  python3 - "$W/docker.json" "$B" "$N" <<PY
import json, sys
st, b, n = sys.argv[1:]
files = ["docker-compose.yml", "docker-compose.prod.yml", "docker-compose.notifications.yml", "docker-compose.notification-release.yml"]
c = lambda **k: dict(running=True, health="healthy", files=files, env={}, **k)
json.dump({"alembic": "20261202_0038", "images": ["mushukistan-backend:$OLD"],
  "heads": {"mushukistan-backend:$OLD": "20261202_0038", "mushukistan-backend:$NEW7": "20261208_0040"},
  "containers": {
    "mushukistan-db": c(id="d00000000001", image="postgis", workdir=b),
    "mushukistan-backend": c(id="b00000000001", image="mushukistan-backend:$OLD", workdir=b),
    "mushukistan-notification-worker-1": c(id="e00000000001", image="mushukistan-backend:$OLD", workdir=b, service="notification-worker"),
    "mushukistan-nginx": c(id="a00000000001", image="nginx:1.27-alpine", workdir=n,
        mounts={"/usr/share/nginx/html": n + "/frontend/build/web", "/var/www/landing": n + "/website/dist"})}}, open(st, "w"))
PY
  printf '#!/usr/bin/env bash\nexec python3 %s "$@"\n' "$HERE/stub_docker.py" > "$W/bin/docker"
  printf '#!/usr/bin/env bash\nexec python3 %s "$@"\n' "$HERE/stub_curl.py" > "$W/bin/curl"
  printf '#!/usr/bin/env bash\necho "ALL CHECKS PASSED"\n' > "$W/bin/verify.sh"
  chmod +x "$W/bin/"*
  # artifact (source + web for web scope)
  REL="20261211-$NEW7-test"; S="$W/src/$REL"
  mkdir -p "$S/infrastructure/nginx" "$S/scripts/release" "$S/backend/scripts"
  for f in docker-compose.yml docker-compose.prod.yml docker-compose.notifications.yml; do cp "$N/$f" "$S/$f"; done
  cp "$N/infrastructure/nginx/default.conf" "$S/infrastructure/nginx/default.conf"
  cp "$REPO/infrastructure/docker-compose.notification-release.example.yml" "$S/infrastructure/"
  cp "$RS" "$S/scripts/release/release.sh"; echo "# preflight" > "$S/backend/scripts/prod_preflight.py"
  echo "$NEWC" > "$S/RELEASE_COMMIT.txt"
  local js=""
  if [ "$scope" != backend ]; then
    mkdir -p "$S/frontend/build/web" "$S/website/dist"; echo "new bundle" > "$S/frontend/build/web/main.dart.js"
    echo new > "$S/frontend/build/web/index.html"; echo landing2 > "$S/website/dist/index.html"
    js="$(sha256sum "$S/frontend/build/web/main.dart.js" | cut -d' ' -f1)"
  fi
  ART="$W/$REL.tar.gz"; tar -C "$W/src" -czf "$ART" "$REL"
  IMG="$W/image.tar.gz"; echo "mushukistan-backend:$NEW7" | gzip > "$IMG"
  local sc='["backend","web"]' img_sha to='20261208_0040' migs='["20261206_0039","20261208_0040"]'
  img_sha="$(sha256sum "$IMG" | cut -d' ' -f1)"
  case "$scope" in backend) sc='["backend"]';; web) sc='["web"]'; img_sha=""; to=''; migs='[]';; esac
  PLAN="$W/plan.json"
  SCOPE_JSON="$sc" IMG_SHA="$img_sha" JS="$js" TO="$to" MIGS="$migs" ART_SHA="$(sha256sum "$ART" | cut -d' ' -f1)" \
  B="$B" N="$N" REQ="${REQ:-[\"APP_ENV\",\"JWT_SECRET_KEY\"]}" python3 - "$PLAN" <<'PY'
import json, os, sys
e = os.environ
p = {"format": 1, "release": "20261211-bbbbbbb-test", "commit": "b" * 40, "environment": "production",
     "scope": json.loads(e["SCOPE_JSON"]), "artifact_sha256": e["ART_SHA"], "image_sha256": e["IMG_SHA"],
     "main_dart_js_sha256": e["JS"], "alembic_from": "20261202_0038", "alembic_to": e["TO"] or "20261202_0038",
     "migrations": json.loads(e["MIGS"]), "non_additive": False, "env_required": json.loads(e["REQ"]),
     "bootstrap": True, "base": {"backend_dir": e["B"], "backend_image": "mushukistan-backend:aaaaaaa",
     "nginx_dir": e["N"], "web_dir": e["N"] + "/frontend/build/web", "served_main_js": ""},
     "created_at": "2026-12-11T10:00:00Z"}
open(sys.argv[1], "wb").write(json.dumps(p, sort_keys=True, separators=(",", ":")).encode())
PY
  PID="$(sha256sum "$PLAN" | cut -d' ' -f1)"
  export STUB_STATE="$W/docker.json" STUB_FLAGS="$F" DOCKER_BIN="$W/bin/docker" CURL_BIN="$W/bin/curl" REL_ROOT="$R" \
         BACKUP_DIR="$W/backups" RELEASE_LOG_DIR="$W/logs" VERIFY_SCRIPT="$W/bin/verify.sh" TLS_CHECK_SCRIPT="$W/none" \
         RELEASE_MIN_FREE_MB=1 RELEASE_WAIT_SCALE=0 RELEASE_FOREGROUND=1 RELEASE_ALLOW_NON_ROOT=1
}
snapshot() { (cd "$W" && find releases backups logs -printf '%p %s %m %l\n' 2>/dev/null | sort; md5sum docker.json); }
run_release() { bash "$RS" run --plan "$PLAN" --plan-id "${1:-$PID}" --artifact "$ART" --image "$IMG" 2>&1; }
dry_run() { bash "$RS" dry-run --plan-b64 "$(base64 -w0 "$PLAN")" --template-b64 "$(base64 -w0 "$REPO/infrastructure/docker-compose.notification-release.example.yml")" 2>&1; }
img_of() { python3 -c "import json;print(json.load(open('$W/docker.json'))['containers']['$1']['image'])"; }
cid_of() { python3 -c "import json;print(json.load(open('$W/docker.json'))['containers']['$1']['id'])"; }
alembic_now() { python3 -c "import json;print(json.load(open('$W/docker.json'))['alembic'])"; }

bash -n "$RS" && ok "syntax: release.sh" || bad "syntax: release.sh"

# ------------------------------------------------------------------ dry run
setup both
before="$(snapshot)"; out="$(dry_run)"; rc=$?
expect "dry-run: passes on a healthy legacy layout" '[ $rc -eq 0 ] && grep -q "RESULT: DRY RUN OK" <<<"$out"' "$out"
expect "dry-run: reports facts" 'grep -q "^FACT alembic=20261202_0038" <<<"$out" && grep -q "^FACT shared_env=absent" <<<"$out"' "$out"
expect "dry-run: overlay template matches the legacy overlay" 'grep -q "PASS  overlay template" <<<"$out"' "$out"
expect "dry-run: changes nothing (files, docker state)" '[ "$before" = "$(snapshot)" ]'
expect "dry-run: no docker command that changes state" '! grep -qE "^(compose|load|run|stop)|pg_dump" "$W/docker.json.log"' "$(cat "$W/docker.json.log")"
expect "dry-run: never prints a .env value" '! grep -q "$CANARY" <<<"$out"'

REQ='["APP_ENV","NEW_REQUIRED_KEY"]' setup both
out="$(dry_run)"; rc=$?
expect "dry-run: a missing .env name fails and is listed by name" '[ $rc -ne 0 ] && grep -q "FAIL  .env names.*NEW_REQUIRED_KEY" <<<"$out"' "$out"

setup both
rm -rf "$W/backups"   # a server that never had a release under this process
out="$(dry_run)"; rc=$?
expect "dry-run: a missing backup directory still ends with a result" '[ $rc -eq 0 ] && grep -q "PASS  backup space" <<<"$out" && grep -q "RESULT: DRY RUN OK" <<<"$out"' "$out"
expect "dry-run: does not create the backup directory" '[ ! -e "$W/backups" ]'

setup both
sed -i 's/start_interval: 2s/start_interval: 5s/' "$B/docker-compose.notification-release.yml"
out="$(dry_run)"
expect "dry-run: an overlay that differs from the template fails" 'grep -q "FAIL  overlay template" <<<"$out"' "$out"

# ------------------------------------------------------------------ run: refusals before any change
setup both
before="$(snapshot)"; out="$(run_release deadbeefdeadbeef)"; rc=$?
expect "run: wrong plan id refused, nothing changed" '[ $rc -ne 0 ] && grep -q "plan id mismatch" <<<"$out" && [ "$before" = "$(snapshot)" ]' "$out"

setup both
python3 - "$W/docker.json" <<'PY'
import json, sys; s = json.load(open(sys.argv[1])); s["containers"]["mushukistan-backend"]["image"] = "mushukistan-backend:ccccccc"; json.dump(s, open(sys.argv[1], "w"))
PY
out="$(run_release)"; rc=$?
expect "run: production changed since the plan -> stops before the backup" \
  '[ $rc -ne 0 ] && grep -q "FAILED BEFORE SWITCH: preflight" <<<"$out" && [ -z "$(ls "$W/backups")" ]' "$out"

setup both
echo tampered >> "$ART"
out="$(run_release)"; rc=$?
expect "run: artifact checksum mismatch refused" '[ $rc -ne 0 ] && grep -q "FAIL  artifact SHA-256" <<<"$out"' "$out"

# ------------------------------------------------------------------ run: happy path, backend + web, two migrations, bootstrap
setup both
out="$(run_release)"; rc=$?
expect "run: backend+web with 0039+0040 releases" '[ $rc -eq 0 ] && grep -q "RESULT: RELEASED 20261211-bbbbbbb-test" <<<"$out"' "$out"
expect "run: alembic at 0040 (both migrations)" '[ "$(alembic_now)" = 20261208_0040 ]'
expect "run: backend and worker run the new image" '[ "$(img_of mushukistan-backend)" = mushukistan-backend:$NEW7 ] && [ "$(img_of mushukistan-notification-worker-1)" = mushukistan-backend:$NEW7 ]'
expect "run: database container untouched" '[ "$(cid_of mushukistan-db)" = d00000000001 ]'
expect "run: shared .env created 0600 without APP_RELEASE" '[ "$(stat -c %a "$R/shared/.env")" = 600 ] && ! grep -q APP_RELEASE "$R/shared/.env"'
expect "run: release .env links to the shared file" '[ "$(readlink "$R/$REL/.env")" = ../shared/.env ]'
expect "run: overlay rendered with image and APP_RELEASE" '[ "$(grep -c "mushukistan-backend:$NEW7" "$R/$REL/docker-compose.notification-release.yml")" = 2 ] && grep -q "APP_RELEASE: \"$NEW7\"" "$R/$REL/docker-compose.notification-release.yml"'
expect "run: current/previous links" '[ "$(readlink "$R/current")" = "$R/$REL" ] && [ "$(readlink "$R/previous")" = "$B" ]'
expect "run: backup written with checksum" 'ls "$W"/backups/*pre-release-$NEW7.dump >/dev/null && ls "$W"/backups/*.dump.sha256 >/dev/null'
expect "run: record JSON written" 'python3 -c "import json;r=json.load(open(\"$R/$REL/RELEASE_RECORD.json\"));assert r[\"result\"].startswith(\"RELEASED\"), r"'
expect "run: legacy-compatible PREVIOUS_STATE.txt for release-web rollback" 'grep -q "^previous_working_dir=$N$" "$R/$REL/PREVIOUS_STATE.txt"'
expect "run: Telegram summary sent with the token only in the curl config" 'grep -q "RELEASE 20261211-bbbbbbb-test" "$F/telegram.txt" && grep -q token-in-config "$F/telegram.txt"'
expect "run: no secret in the output, log or record" '! grep -q "$CANARY" <<<"$out" && ! grep -rq "$CANARY" "$R/$REL/RELEASE_RECORD.json" && ! grep -q TESTTOKEN <<<"$out"'
expect "run: env history snapshot kept" '[ -n "$(ls "$R/shared/env-history")" ]'
out2="$(run_release)"
expect "run: re-run of a released plan is a no-op" 'grep -q "ALREADY RELEASED" <<<"$out2"' "$out2"

# ------------------------------------------------------------------ run: failure after the switch -> automatic rollback
setup both
touch "$F/bad-feed-$NEW7"
out="$(run_release)"; rc=$?
expect "run: failed check after the switch rolls back" '[ $rc -ne 0 ] && grep -q "RESULT: ROLLED BACK" <<<"$out"' "$out"
expect "rollback: backend and worker back on the old image" '[ "$(img_of mushukistan-backend)" = mushukistan-backend:$OLD ] && [ "$(img_of mushukistan-notification-worker-1)" = mushukistan-backend:$OLD ]'
expect "rollback: nginx back on the old web release" 'python3 -c "import json;s=json.load(open(\"$W/docker.json\"));assert s[\"containers\"][\"mushukistan-nginx\"][\"workdir\"]==\"$N\""'
expect "rollback: database kept migrated (never downgraded)" '[ "$(alembic_now)" = 20261208_0040 ]'
expect "rollback: links restored" '[ ! -e "$R/current" ] && [ ! -e "$R/previous" ]'
expect "rollback: Telegram alert sent" 'grep -q "ROLLED BACK" "$F/telegram.txt"'

setup both
echo "$REL" > "$F/up-fail-nginx"
out="$(run_release)"; rc=$?
expect "run: a command failing during the switch (set -e) still rolls back" \
  '[ $rc -eq 1 ] && grep -q "RESULT: ROLLED BACK" <<<"$out" && [ "$(img_of mushukistan-backend)" = mushukistan-backend:$OLD ]' "$out"

setup both
touch "$F/up-fail-nginx"
out="$(run_release)"; rc=$?
expect "run: a rollback that cannot complete says so (exit 3, alert)" \
  '[ $rc -eq 3 ] && grep -q "RESULT: ROLLBACK FAILED" <<<"$out" && grep -q "ROLLBACK FAILED" "$F/telegram.txt"' "$out"

setup both
out="$(RELEASE_FOREGROUND= bash "$RS" run --plan "$PLAN" --plan-id "$PID" --artifact "$ART" --image "$IMG" 2>&1)"; rc=$?
expect "run: detached mode follows the log and returns the result" \
  '[ $rc -eq 0 ] && grep -q "closing this session does not stop it" <<<"$out" && grep -q "RESULT: RELEASED" "$W/logs/$REL.log"' "$out"
expect "run: detached mode shows the progress and the RESULT line, also on the first release (no log yet)" \
  'grep -q "^== release $REL" <<<"$out" && grep -q "^RESULT: RELEASED" <<<"$out"' "$out"

# ------------------------------------------------------------------ run: failures before the switch
setup both
touch "$F/migrate-fail"
out="$(run_release)"; rc=$?
expect "run: migration failure stops before the switch" '[ $rc -ne 0 ] && grep -q "FAILED BEFORE SWITCH during migrate" <<<"$out"' "$out"
expect "run: old backend still serving after a failed migration" '[ "$(img_of mushukistan-backend)" = mushukistan-backend:$OLD ] && [ "$(cid_of mushukistan-backend)" = b00000000001 ]'

setup both
echo "ALTER TABLE users DROP COLUMN phone;" > "$F/migration.sql"
out="$(run_release)"; rc=$?
expect "run: non-additive SQL refused unless approved" '[ $rc -ne 0 ] && grep -q "non-additive" <<<"$out" && [ "$(alembic_now)" = 20261202_0038 ]' "$out"

setup both
touch "$F/preflight-fail"
out="$(run_release)"; rc=$?
expect "run: prod_preflight failure stops before migrating" '[ $rc -ne 0 ] && grep -q "prod_preflight.py failed" <<<"$out" && [ "$(alembic_now)" = 20261202_0038 ]' "$out"

# ------------------------------------------------------------------ backend only / web only
setup backend
out="$(run_release)"; rc=$?
expect "backend-only: releases" '[ $rc -eq 0 ]' "$out"
expect "backend-only: nginx container untouched" '[ "$(cid_of mushukistan-nginx)" = a00000000001 ]'
expect "backend-only: web files are links to the served release" '[ "$(readlink -f "$R/$REL/frontend/build/web")" = "$N/frontend/build/web" ]'
expect "backend-only: served nginx overlay re-pinned, original kept" '[ "$(grep -c "mushukistan-backend:$NEW7" "$N/docker-compose.notification-release.yml")" = 2 ] && [ -f "$N/docker-compose.notification-release.yml.pre-$NEW7" ]'
out="$(bash "$RS" rollback --release "$REL" 2>&1)"; rc=$?
expect "rollback verb: back to the previous backend" '[ $rc -eq 0 ] && [ "$(img_of mushukistan-backend)" = mushukistan-backend:$OLD ]' "$out"
expect "rollback verb: re-pinned overlay restored" '[ "$(grep -c "mushukistan-backend:$OLD" "$N/docker-compose.notification-release.yml")" = 2 ]'

setup web
out="$(run_release)"; rc=$?
expect "web-only: releases" '[ $rc -eq 0 ] && grep -q "RESULT: RELEASED" <<<"$out"' "$out"
expect "web-only: backend and worker untouched" '[ "$(cid_of mushukistan-backend)" = b00000000001 ] && [ "$(cid_of mushukistan-notification-worker-1)" = e00000000001 ]'
expect "web-only: overlay keeps the running image" '[ "$(grep -c "mushukistan-backend:$OLD" "$R/$REL/docker-compose.notification-release.yml")" = 2 ]'

setup backend
sed -i 's/server {}/server { listen 81; }/' "$W/src/$REL/infrastructure/nginx/default.conf"
tar -C "$W/src" -czf "$ART" "$REL"; python3 - "$PLAN" "$(sha256sum "$ART" | cut -d' ' -f1)" <<'PY'
import json, sys; p = json.load(open(sys.argv[1])); p["artifact_sha256"] = sys.argv[2]
open(sys.argv[1], "wb").write(json.dumps(p, sort_keys=True, separators=(",", ":")).encode())
PY
PID="$(sha256sum "$PLAN" | cut -d' ' -f1)"
out="$(run_release)"; rc=$?
expect "backend-only: an Nginx config change is refused (plan --web)" '[ $rc -ne 0 ] && grep -q "plan this release with --web" <<<"$out"' "$out"

echo
echo "$((total-fails))/$total passed"
[ "$fails" -eq 0 ]
