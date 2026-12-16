#!/usr/bin/env bash
# Mushukistan release, run ON the production server as root (docs/DEPLOYMENT.md).
#
#   release.sh dry-run  --plan-b64 B64 [--template-b64 B64]     read-only: checks + what it would do
#   release.sh run      --plan FILE --plan-id ID --artifact TAR [--image TAR] [--staged DIR]
#   release.sh status                                            read-only
#   release.sh rollback --release NAME                           back to the release before NAME
#
# A plan (scripts/release/release.py writes it) is one canonical JSON file; its SHA-256 is the plan
# id the owner approves. `run` refuses unless --plan-id is a prefix (>= 12 hex) of that hash, and
# then executes the whole plan without further questions:
#   preflight (live state equals the plan, disk, .env names, artifacts) -> database backup ->
#   stage a new release directory (.env links to shared/.env, overlay from the tracked template) ->
#   migrations (while the old backend serves) -> switch backend+worker and/or Nginx -> verify ->
#   on any failure after the switch: automatic rollback of the code (never of the database) ->
#   RELEASE_RECORD.json + Telegram summary.
# It prints no secret: .env is compared by key NAME only. It never runs `docker compose down`,
# never removes volumes, never builds images and never runs `alembic downgrade`.
# Offline tests: bash scripts/release/tests/test_release_sh.sh
set -euo pipefail

R="${REL_ROOT:-/opt/mushukistan-releases}"
SHARED="$R/shared"
DOCKER="${DOCKER_BIN:-docker}"
CURL="${CURL_BIN:-curl}"
BACKUP_DIR="${BACKUP_DIR:-/root/mushukistan-backups}"
LOG_DIR="${RELEASE_LOG_DIR:-/root/mushukistan-release-logs}"
API="${API_BASE:-https://api.mushukistan.uz/api/v1}"
SITE="${SITE_BASE:-https://mushukistan.uz}"
TLS_CHECK="${TLS_CHECK_SCRIPT:-/usr/local/lib/mushukistan-tls/check-tls.sh}"
TELEGRAM_API="${TELEGRAM_API:-https://api.telegram.org}"
MIN_FREE_MB="${RELEASE_MIN_FREE_MB:-2048}"
WAIT_SCALE="${RELEASE_WAIT_SCALE:-1}"          # tests shrink every wait loop
NGINX=mushukistan-nginx BACKEND=mushukistan-backend DB=mushukistan-db
F=docker-compose.notification-release.yml
TEMPLATE_REL=infrastructure/docker-compose.notification-release.example.yml
COMPOSE_NAMES="docker-compose.yml docker-compose.prod.yml docker-compose.notifications.yml $F"
SELF="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || echo /nonexistent)/$(basename "${BASH_SOURCE[0]:-$0}")"

FAILS=0; CHECKS=()
say()  { printf '%s\n' "$*"; }
IN_RUN=""
die()  { say "ERROR: $*" >&2; if [ -n "$IN_RUN" ]; then IN_RUN=""; on_failure "$*"; fi; exit 1; }
pass() { say "PASS  $1${2:+: $2}"; CHECKS+=("PASS|$1|${2:-}"); }
warn() { say "WARN  $1${2:+: $2}"; CHECKS+=("WARN|$1|${2:-}"); }
fail() { say "FAIL  $1${2:+: $2}"; CHECKS+=("FAIL|$1|${2:-}"); FAILS=$((FAILS+1)); }
step() { say ""; say "=============== $*"; }
pause() { sleep "$(awk "BEGIN{print $1 * $WAIT_SCALE}")"; }

# ------------------------------------------------------------------ plan helpers (python3, no deps)
PLAN_FILE=""; export PLAN_JSON=""
pj() {  # pj KEY[.SUB] -> value (lists space-separated, booleans true/false, missing -> "")
  python3 - "$1" <<'PY'
import json, os, sys
v = json.loads(os.environ["PLAN_JSON"])
for k in sys.argv[1].split("."):
    v = v.get(k, "") if isinstance(v, dict) else ""
if isinstance(v, bool): print("true" if v else "false")
elif isinstance(v, list): print(" ".join(str(x) for x in v))
else: print(v)
PY
}
plan_check() {  # validates structure and canonical form; prints the plan's SHA-256
  python3 - <<'PY'
import hashlib, json, os, re, sys
raw = os.environ["PLAN_JSON"].encode()
p = json.loads(raw)
canon = json.dumps(p, sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode()
if canon != raw: sys.exit("plan is not canonical JSON")
need = {"format", "release", "commit", "environment", "scope", "artifact_sha256", "image_sha256",
        "main_dart_js_sha256", "alembic_from", "alembic_to", "migrations", "non_additive",
        "env_required", "bootstrap", "base", "created_at"}
if set(p) != need: sys.exit(f"plan fields must be exactly {sorted(need)}")
if p["format"] != 1: sys.exit("unsupported plan format")
m = re.fullmatch(r"[0-9]{8}-([0-9a-f]{7})-[A-Za-z0-9._-]{1,40}", p["release"])
if not m or not re.fullmatch(r"[0-9a-f]{40}", p["commit"]) or m.group(1) != p["commit"][:7]:
    sys.exit("release name / commit invalid")
if not p["scope"] or any(s not in ("backend", "web") for s in p["scope"]) or len(set(p["scope"])) != len(p["scope"]):
    sys.exit("scope must be backend and/or web")
for k in ("artifact_sha256", "image_sha256", "main_dart_js_sha256"):
    if p[k] and not re.fullmatch(r"[0-9a-f]{64}", p[k]): sys.exit(f"{k} invalid")
if ("backend" in p["scope"]) != bool(p["image_sha256"]): sys.exit("image_sha256 is required exactly for backend scope")
if ("web" in p["scope"]) != bool(p["main_dart_js_sha256"]): sys.exit("main_dart_js_sha256 is required exactly for web scope")
rev = re.compile(r"[0-9]{8}_[0-9]{4}")
for k in ("alembic_from", "alembic_to"):
    if p[k] and not rev.fullmatch(p[k]): sys.exit(f"{k} invalid")
if not all(isinstance(x, str) and rev.fullmatch(x) for x in p["migrations"]): sys.exit("migrations invalid")
if "backend" not in p["scope"] and p["migrations"]: sys.exit("migrations need backend scope")
if not all(isinstance(x, str) and re.fullmatch(r"[A-Z_][A-Z0-9_]{0,80}", x) for x in p["env_required"]):
    sys.exit("env_required invalid")
if not isinstance(p["non_additive"], bool) or not isinstance(p["bootstrap"], bool): sys.exit("flags must be booleans")
if not isinstance(p["base"], dict): sys.exit("base must be an object")
for k, v in p["base"].items():
    if not isinstance(v, str) or not re.fullmatch(r"[A-Za-z0-9_./:@+-]{0,200}", v): sys.exit(f"base.{k} invalid")
print(hashlib.sha256(raw).hexdigest())
PY
}

# ------------------------------------------------------------------ live state (read-only)
label_dir()  { $DOCKER inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$1" 2>/dev/null || true; }
label_files(){ $DOCKER inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' "$1" 2>/dev/null || true; }
image_of()   { $DOCKER inspect -f '{{.Config.Image}}' "$1" 2>/dev/null || true; }
cid()        { $DOCKER inspect -f '{{.Id}}' "$1" 2>/dev/null | cut -c1-12 || true; }
health_of()  { $DOCKER inspect -f '{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$1" 2>/dev/null || echo missing; }
mount_src()  { $DOCKER inspect -f '{{range .Mounts}}{{.Destination}}={{.Source}}{{println}}{{end}}' "$NGINX" 2>/dev/null | sed -n "s#^$1=##p" | head -1; }
worker_name(){ $DOCKER ps --filter label=com.docker.compose.project=mushukistan --filter label=com.docker.compose.service=notification-worker --format '{{.Names}}' 2>/dev/null | head -1; }
db_sql()     { $DOCKER exec "$DB" sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -tAc "$0"' "$1" < /dev/null 2>/dev/null; }
served_js()  { $DOCKER exec "$NGINX" sha256sum /usr/share/nginx/html/main.dart.js 2>/dev/null | cut -d' ' -f1; }
code()       { $CURL -s -o /dev/null -m 15 -w '%{http_code}' "$@" 2>/dev/null || true; }
names()      { tr -d '\r' < "$1" | sed -n 's/^\(export \)\{0,1\}\([A-Za-z_][A-Za-z0-9_]*\)=.*/\2/p' | sort -u; }
ids()        { $DOCKER ps --filter label=com.docker.compose.project=mushukistan --format '{{.Names}} {{.ID}}' 2>/dev/null | sort; }

live_facts() {
  BACKEND_DIR="$(label_dir "$BACKEND")"; BACKEND_IMAGE="$(image_of "$BACKEND")"
  NGINX_DIR="$(label_dir "$NGINX")"; NGINX_FILES="$(label_files "$NGINX")"; BACKEND_FILES="$(label_files "$BACKEND")"
  local w l; w="$(mount_src /usr/share/nginx/html)"; l="$(mount_src /var/www/landing)"
  WEB_DIR="$( [ -n "$w" ] && readlink -f "$w" || true)"; LANDING_DIR="$( [ -n "$l" ] && readlink -f "$l" || true)"
  SERVED_JS="$(served_js || true)"
  ALEMBIC="$(db_sql 'select version_num from alembic_version' || true)"
  WORKER="$(worker_name || true)"
  CURRENT="$(readlink "$R/current" 2>/dev/null || true)"; PREVIOUS="$(readlink "$R/previous" 2>/dev/null || true)"
  if [ -f "$SHARED/.env" ]; then ENV_SRC="$SHARED/.env"; else ENV_SRC="$BACKEND_DIR/.env"; fi
  DISK_FREE_MB="$(df -Pm "$R" 2>/dev/null | awk 'NR==2{print $4}')"
  MEM_AVAIL_MB="$(awk '/MemAvailable/{print int($2/1024)}' /proc/meminfo 2>/dev/null || echo 0)"
}

print_facts() {
  say "FACT backend_dir=$BACKEND_DIR"
  say "FACT backend_image=$BACKEND_IMAGE"
  say "FACT nginx_dir=$NGINX_DIR"
  say "FACT web_dir=$WEB_DIR"
  say "FACT landing_dir=$LANDING_DIR"
  say "FACT served_main_js=$SERVED_JS"
  say "FACT alembic=$ALEMBIC"
  say "FACT worker=$WORKER"
  say "FACT current=$CURRENT"
  say "FACT previous=$PREVIOUS"
  say "FACT shared_env=$([ -f "$SHARED/.env" ] && echo present || echo absent)"
  say "FACT disk_free_mb=$DISK_FREE_MB"
  say "FACT mem_avail_mb=$MEM_AVAIL_MB"
}

missing_env() {  # names required by the plan but absent from the .env that the release will use
  local have; have="$(names "$ENV_SRC" 2>/dev/null || true)"
  for n in $(pj env_required); do grep -qx "$n" <<<"$have" || printf '%s ' "$n"; done
}

render_overlay() {  # render_overlay TEMPLATE TAG -> the per-release overlay (no comments)
  grep -v '^[[:space:]]*#' "$1" | sed "s/<sha7>/$2/g"
}
normalize_overlay() {  # what must be equal between the live overlay and the template (ignores APP_RELEASE)
  tr -d '\r' < "$1" | grep -v '^[[:space:]]*#' | grep -v '^[[:space:]]*$' | grep -v 'APP_RELEASE' | grep -vx '[[:space:]]*environment:' || true
}

common_checks() {  # checks shared by dry-run and run; appends PASS/WARN/FAIL
  local scope="$1" tag sha7 rel; rel="$(pj release)"; sha7="$(pj commit | cut -c1-7)"
  for c in "$DB" "$BACKEND" "$NGINX"; do
    local h; h="$(health_of "$c")"
    case "$h" in healthy|running) pass "container $c" "$h" ;; *) fail "container $c" "$h" ;; esac
  done
  [ -n "$WORKER" ] && pass "notification worker running" "$WORKER" || fail "notification worker running" "not running"
  case "$BACKEND_DIR" in "$R"/*) pass "backend working dir" "$(basename "$BACKEND_DIR")";; *) fail "backend working dir" "outside $R: $BACKEND_DIR";; esac
  case "$NGINX_DIR" in "$R"/*) pass "nginx working dir" "$(basename "$NGINX_DIR")";; *) fail "nginx working dir" "outside $R: $NGINX_DIR";; esac
  local want_files="" n; for n in $COMPOSE_NAMES; do want_files="$want_files,$BACKEND_DIR/$n"; done
  [ "$BACKEND_FILES" = "${want_files#,}" ] && pass "backend compose file set" "the 4 expected files" \
    || fail "backend compose file set" "unexpected: $BACKEND_FILES"
  # the plan was made against this exact live state
  local k v live
  for k in backend_dir backend_image nginx_dir web_dir served_main_js; do
    v="$(pj "base.$k")"; [ -n "$v" ] || continue
    case "$k" in backend_dir) live="$BACKEND_DIR";; backend_image) live="$BACKEND_IMAGE";; nginx_dir) live="$NGINX_DIR";;
                 web_dir) live="$WEB_DIR";; served_main_js) live="$SERVED_JS";; esac
    [ "$v" = "$live" ] && pass "live $k equals the plan" || fail "live $k equals the plan" "plan ${v##*/} live ${live##*/} (production changed: make a new plan)"
  done
  local from; from="$(pj alembic_from)"
  if [ -n "$from" ]; then
    [ "$ALEMBIC" = "$from" ] && pass "alembic current" "$ALEMBIC" || fail "alembic current" "live $ALEMBIC, plan expects $from"
  else
    say "INFO  alembic current: $ALEMBIC"
  fi
  if [ -e "$R/$rel" ] && [ "$(cat "$R/$rel/.release-plan" 2>/dev/null)" != "$PLAN_ID_FULL" ]; then
    fail "release directory free" "$R/$rel exists and was not staged by this plan"
  else
    pass "release directory" "$R/$rel"
  fi
  [ "${DISK_FREE_MB:-0}" -ge "$MIN_FREE_MB" ] && pass "disk free" "${DISK_FREE_MB} MB (need $MIN_FREE_MB)" \
    || fail "disk free" "${DISK_FREE_MB:-?} MB < $MIN_FREE_MB MB"
  [ "${MEM_AVAIL_MB:-0}" -ge 250 ] && pass "memory available" "${MEM_AVAIL_MB} MB" || warn "memory available" "${MEM_AVAIL_MB:-?} MB (low)"
  if [ -r "$ENV_SRC" ]; then
    local miss; miss="$(missing_env)"
    if [ -z "$miss" ]; then pass ".env names" "all $(pj env_required | wc -w) required names present in ${ENV_SRC#"$R/"} (values never read)"
    else fail ".env names" "missing in ${ENV_SRC#"$R/"}: $miss(add them, then run again)"; fi
  else
    fail ".env names" "cannot read $ENV_SRC"
  fi
  if [ "$(pj bootstrap)" = true ]; then
    [ -f "$SHARED/.env" ] && fail "bootstrap" "plan expects no shared/.env, but it exists (make a new plan)" \
      || say "INFO  bootstrap: shared/.env will be created from ${BACKEND_DIR#"$R/"}/.env (current/previous links added)"
  else
    [ -f "$SHARED/.env" ] && pass "shared .env" "$SHARED/.env" || fail "shared .env" "missing; the plan must include bootstrap"
  fi
  if [ "$(pj non_additive)" = true ]; then warn "migrations" "plan is approved as NON-ADDITIVE: a code rollback may not work; DB rollback = restore"; fi
  [ "$(code "$API/health")" = 200 ] && pass "API health" || fail "API health" "not 200"
}

overlay_check() {  # overlay_check TEMPLATE_FILE: the live overlay must equal the template with the live tag
  local tpl="$1" live_tag tmp; live_tag="${BACKEND_IMAGE##*:}"
  [ -f "$BACKEND_DIR/$F" ] || { fail "overlay" "$BACKEND_DIR/$F missing"; return; }
  [ "$(grep -c "mushukistan-backend:$live_tag" "$BACKEND_DIR/$F")" = 2 ] || { fail "overlay" "live overlay does not pin $live_tag twice"; return; }
  tmp="$(render_overlay "$tpl" "$live_tag")"
  if diff <(normalize_overlay "$BACKEND_DIR/$F") <(normalize_overlay /dev/stdin <<<"$tmp") > /dev/null; then
    pass "overlay template" "live overlay = template (image $live_tag); only APP_RELEASE is added"
  else
    fail "overlay template" "live overlay differs from the tracked template (no secrets in either):"
    diff <(normalize_overlay "$BACKEND_DIR/$F") <(normalize_overlay /dev/stdin <<<"$tmp") | sed 's/^/        /' || true
  fi
}

# ------------------------------------------------------------------ dry-run
cmd_dry_run() {
  local plan_b64="" tpl_b64=""
  while [ $# -gt 0 ]; do case "$1" in
    --plan-b64) plan_b64="${2:?}"; shift 2;; --template-b64) tpl_b64="${2:?}"; shift 2;; *) die "unknown argument $1";; esac; done
  [ -n "$plan_b64" ] || die "--plan-b64 is required"
  # read-only: the plan stays in memory (an environment variable); nothing is written
  PLAN_JSON="$(printf '%s' "$plan_b64" | base64 -d)"
  PLAN_ID_FULL="$(plan_check)" || die "plan rejected"
  local scope rel; scope="$(pj scope)"; rel="$(pj release)"
  say "DRY RUN for plan ${PLAN_ID_FULL:0:12} ($rel, scope: $scope). Read-only: nothing is written or restarted."
  live_facts
  print_facts
  step "checks"
  common_checks "$scope"
  if [ -n "$tpl_b64" ]; then overlay_check <(printf '%s' "$tpl_b64" | base64 -d); fi
  if [[ " $scope " == *" backend "* ]]; then
    local js; js="$(db_sql "select count(*) from notification_push_jobs where status = 'sending'" || echo '?')"
    say "INFO  push jobs in 'sending' now: $js"
    local tag; tag="mushukistan-backend:$(pj commit | cut -c1-7)"
    $DOCKER image inspect "$tag" > /dev/null 2>&1 && say "INFO  image $tag is already loaded" || say "INFO  image $tag will be loaded from the uploaded tarball"
  fi
  local bsize; bsize="$(db_sql 'select pg_database_size(current_database())' || echo 0)"
  # run creates $BACKUP_DIR; the read-only dry run measures its nearest existing parent instead
  # (df on a missing directory fails, and with pipefail that ended the dry run without a result)
  local bdir="$BACKUP_DIR"; while [ ! -d "$bdir" ] && [ "$bdir" != / ]; do bdir="$(dirname "$bdir")"; done
  local bfree; bfree="$(df -Pk "$bdir" 2>/dev/null | awk 'NR==2{print $4}')" || bfree=""
  [ "${bfree:-0}" -ge $(( ${bsize:-0} * 3 / 1024 + 1 )) ] && pass "backup space" "database $(( ${bsize:-0} / 1048576 )) MB, ${bfree:-?} KB free" \
    || fail "backup space" "need 3x database size in $BACKUP_DIR"
  step "what run would do (nothing of this happened)"
  say "1. lock $R/.release.lock; log to $LOG_DIR/$rel.log"
  say "2. preflight again (same checks), verify artifact SHA-256 values from the plan"
  say "3. backup: pg_dump -Fc -> $BACKUP_DIR/mushukistan-<time>-pre-release-$(pj commit | cut -c1-7).dump, pg_restore --list, .sha256"
  [ "$(pj bootstrap)" = true ] && say "4. bootstrap: mkdir -m 700 $SHARED; cp -p ${BACKEND_DIR}/.env $SHARED/.env (APP_RELEASE line dropped; it moves to the overlay)"
  say "5. snapshot $SHARED/.env -> $SHARED/env-history/<time>-pre-$rel.env (0600)"
  say "6. stage $R/$rel: extract, check RELEASE_COMMIT.txt, .env -> ../shared/.env, overlay from $TEMPLATE_REL"
  [[ " $scope " == *" web "* ]] || say "   web files: symlinks to the served $WEB_DIR and $LANDING_DIR (unchanged bytes)"
  [[ " $scope " == *" backend "* ]] && say "   docker load mushukistan-backend:$(pj commit | cut -c1-7); alembic heads must be $(pj alembic_to)" \
    || say "   overlay keeps the running image $BACKEND_IMAGE"
  say "   docker compose config --quiet; nginx -t in a throwaway container"
  if [ -n "$(pj migrations)" ]; then
    say "7. migrations $(pj alembic_from) -> $(pj alembic_to) ($(pj migrations)) in one transaction, old backend still serving;"
    say "   prod_preflight.py first; SQL re-checked for non-additive statements"
  else say "7. no migration"; fi
  [[ " $scope " == *" backend "* ]] && say "8. switch: stop worker, wait for 0 'sending' jobs, recreate backend, wait healthy + API 200, recreate worker"
  [[ " $scope " == *" web "* ]] && say "8. switch: recreate nginx from $R/$rel (a few seconds)"
  say "9. current -> $rel, previous -> ${CURRENT:-$BACKEND_DIR} (atomic rename)"
  say "10. verify: health, key endpoints, alembic = $(pj alembic_to), served main.dart.js, verify-public.sh, logs, container ids"
  say "11. any failure in 8-10: automatic rollback of the code to the previous dirs; the database is never downgraded"
  say "12. RELEASE_RECORD.json, $SHARED/releases.log, Telegram summary to TELEGRAM_OPS_CHAT_ID"
  say ""
  if [ "$FAILS" -eq 0 ]; then say "RESULT: DRY RUN OK (plan ${PLAN_ID_FULL:0:12})"; else say "RESULT: DRY RUN FOUND $FAILS PROBLEM(S)"; fi
  [ "$FAILS" -eq 0 ]
}

# ------------------------------------------------------------------ run helpers
REL=""; NEW=""; SHA7=""; TAG=""; START=""; PHASE="preflight"; SWITCHED=""; REPINNED=""; BACKUP_FILE=""
dc() { (cd "$1" && shift && $DOCKER compose $(for n in $COMPOSE_NAMES; do printf -- '-f %s ' "$n"; done) --profile notifications "$@" < /dev/null); }

wait_healthy() {
  local i s=starting
  for i in $(seq 1 60); do s="$(health_of "$BACKEND")"; [ "$s" = healthy ] && return 0; pause 3; done
  say "backend health: $s"; return 1
}
wait_api() {
  local i; for i in $(seq 1 30); do [ "$(code "$API/health")" = 200 ] && return 0; pause 2; done; return 1
}

do_backup() {
  local label="pre-release-$SHA7" out bytes free need entries
  bytes="$(db_sql 'select pg_database_size(current_database())')"; [[ "$bytes" =~ ^[0-9]+$ ]] || die "cannot read the database size"
  mkdir -p "$BACKUP_DIR"; chmod 700 "$BACKUP_DIR"
  free="$(df -Pk "$BACKUP_DIR" | awk 'NR==2{print $4}')"; need=$(( bytes * 3 / 1024 + 1 ))
  [ "$free" -ge "$need" ] || die "backup: ${free} KB free < ${need} KB"
  out="$BACKUP_DIR/mushukistan-$(date -u +%Y%m%d-%H%M%S)-$label.dump"
  [ ! -e "$out" ] || die "$out exists"
  ( umask 077
    $DOCKER exec "$DB" sh -c 'pg_dump -Fc -U "$POSTGRES_USER" "$POSTGRES_DB"' > "$out.partial" < /dev/null ) \
    || { rm -f "$out.partial"; die "pg_dump failed"; }
  [ -s "$out.partial" ] || { rm -f "$out.partial"; die "dump is empty"; }
  entries="$($DOCKER exec -i "$DB" pg_restore --list < "$out.partial" | wc -l)"
  [ "$entries" -gt 10 ] || { rm -f "$out.partial"; die "pg_restore --list shows only $entries entries"; }
  mv "$out.partial" "$out"
  (cd "$BACKUP_DIR" && sha256sum "$(basename "$out")" > "$out.sha256")
  BACKUP_FILE="$out"; BACKUP_SHA="$(cut -d' ' -f1 "$out.sha256")"; BACKUP_ENTRIES="$entries"
  say "backup: $out ($(stat -c %s "$out") bytes, $entries entries, sha256 ${BACKUP_SHA:0:16}...)"
  say "BACKUP_FILE=$out"
}

extract_artifact() {  # extract_artifact TAR: into $R/$REL via a hidden staging dir, refusing unsafe archives
  local tar="$1" top stage
  top="$(tar -tzf "$tar" | cut -d/ -f1 | sort -u)"
  [ "$top" = "$REL" ] || die "archive must contain only $REL/ (found: $(tr '\n' ' ' <<<"$top"))"
  tar -tzvf "$tar" | awk '{print substr($1,1,1)}' | grep -qv '^[-d]$' && die "archive contains links or special files"
  tar -tzf "$tar" | grep -qE '(^|/)\.\.(/|$)|^/' && die "archive contains unsafe paths"
  tar -tzf "$tar" | grep -qE "^$REL/(\.env|$F|\.release-plan|PREVIOUS_STATE\.(txt|json)|RELEASE_RECORD\.json)$" && die "archive contains a server-managed file"
  stage="$(mktemp -d "$R/.staging-$REL-XXXXXX")"
  tar -xzf "$tar" -C "$stage" --no-same-owner --no-same-permissions
  chmod -R u+rwX,go+rX,go-w "$stage/$REL"
  mv "$stage/$REL" "$R/$REL"; rmdir "$stage"
}

repin() {  # repin DIR OLD NEW: point DIR's overlay at image NEW (backup kept as .pre-NEW)
  local d="$1" old="$2" new="$3"
  [ -f "$d/$F" ] && [ "$d" != "$NEW" ] || return 0
  [ -e "$d/$F.pre-$new" ] && return 0
  [ "$(grep -c "mushukistan-backend:$old" "$d/$F" || true)" = 2 ] || { warn "re-pin $(basename "$d")" "overlay does not pin $old twice; left unchanged"; return 0; }
  cp -p "$d/$F" "$d/$F.pre-$new"
  sed -i "s/mushukistan-backend:$old/mushukistan-backend:$new/g; s/APP_RELEASE: \"$old\"/APP_RELEASE: \"$new\"/g" "$d/$F"
  REPINNED="$d"; say "re-pinned $(basename "$d")/$F to $new (original kept as $F.pre-$new)"
}

set_link() {  # set_link NAME TARGET: atomic symlink replacement
  ln -sfn "$2" "$R/.$1.tmp" && mv -T "$R/.$1.tmp" "$R/$1"
}

verify_release() {  # appends checks; FAILS counts failures of this phase
  FAILS=0
  local scope="$1"
  if [[ " $scope " == *" backend "* ]]; then
    [ "$(health_of "$BACKEND")" = healthy ] && pass "backend healthy" || fail "backend healthy" "$(health_of "$BACKEND")"
    [ "$(image_of "$BACKEND")" = "$TAG" ] && pass "backend image" "$TAG" || fail "backend image" "$(image_of "$BACKEND")"
    local w; w="$(worker_name)"
    [ -n "$w" ] && [ "$(image_of "$w")" = "$TAG" ] && pass "worker image" "$TAG" || fail "worker image" "${w:-not running} $(image_of "${w:-x}")"
    [ "$($DOCKER exec "$BACKEND" printenv APP_RELEASE 2>/dev/null)" = "$SHA7" ] && pass "APP_RELEASE" "$SHA7" || warn "APP_RELEASE" "not $SHA7"
    local errs; errs="$($DOCKER logs --since "$START" "$BACKEND" 2>&1 | grep -cE 'Traceback|CRITICAL|ERROR' || true)"
    [ "${errs:-0}" = 0 ] && pass "backend log errors since the switch" "0" || fail "backend log errors since the switch" "$errs"
  fi
  local a; a="$(db_sql 'select version_num from alembic_version')"
  [ "$a" = "$(pj alembic_to)" ] || [ -z "$(pj alembic_to)" ] && pass "alembic" "$a" || fail "alembic" "$a, expected $(pj alembic_to)"
  local p c
  for p in "health:200" "feed?filter=recent&limit=5:200" "cats?bbox=69.20,41.28,69.34,41.35&limit=100:200" \
           "lost-pets/map?bbox=69.20,41.28,69.34,41.35:200" "leaderboards/most_active?period=month&limit=10:200" \
           "forum/topics:200" "notifications:401"; do
    c="$(code "$API/${p%:*}")"
    [ "$c" = "${p##*:}" ] && pass "GET /${p%%\?*}" "$c" || fail "GET /${p%%\?*}" "HTTP $c, expected ${p##*:}"
  done
  local js; js="$(served_js)"
  if [[ " $scope " == *" web "* ]]; then
    [ "$js" = "$(pj main_dart_js_sha256)" ] && pass "served main.dart.js" "${js:0:16}... = build" || fail "served main.dart.js" "${js:0:16}... is not the build"
    [ "$(readlink -f "$(mount_src /usr/share/nginx/html)")" = "$R/$REL/frontend/build/web" ] && pass "nginx serves the new release" \
      || fail "nginx serves the new release" "$(mount_src /usr/share/nginx/html)"
    $DOCKER exec "$NGINX" nginx -t > /dev/null 2>&1 && pass "nginx -t" || fail "nginx -t"
  else
    [ "$js" = "$SERVED_JS" ] && pass "served main.dart.js unchanged" || fail "served main.dart.js unchanged" "${js:0:16}..."
  fi
  for p in "/:200" "/feed:200" "/en/:200"; do
    c="$(code "$SITE${p%:*}")"; [ "$c" = 200 ] && pass "GET $SITE${p%:*}" "$c" || fail "GET $SITE${p%:*}" "HTTP $c"
  done
  local vp="${VERIFY_SCRIPT:-$R/$REL/scripts/deploy/verify-public.sh}" webdir="$R/$REL/frontend/build/web"
  if [ -f "$vp" ]; then
    bash "$vp" --flutter-dir "$(readlink -f "$webdir")" > "$WORK/verify-public.txt" 2>&1 \
      && pass "verify-public.sh" "ALL CHECKS PASSED" || { fail "verify-public.sh" "see the log"; tail -15 "$WORK/verify-public.txt" | sed 's/^/        /'; }
  fi
  [ "$(cid "$DB")" = "$DB_ID_BEFORE" ] && pass "database container unchanged" "$DB_ID_BEFORE" || fail "database container unchanged" "$(cid "$DB")"
  [[ " $scope " == *" web "* ]] || { [ "$(cid "$NGINX")" = "$NGINX_ID_BEFORE" ] && pass "nginx container unchanged" || fail "nginx container unchanged"; }
  [[ " $scope " == *" backend "* ]] || { [ "$(cid "$BACKEND")" = "$BACKEND_ID_BEFORE" ] && pass "backend container unchanged" || fail "backend container unchanged"; }
  if [[ " $scope " == *" web "* ]] && [ -f "$TLS_CHECK" ]; then
    bash "$TLS_CHECK" --server > "$WORK/tls.txt" 2>&1 && pass "TLS renewal consistency" || warn "TLS renewal consistency" "see $TLS_CHECK --server"
  fi
  [ "$FAILS" -eq 0 ]
}

rollback_to() {  # rollback_to STATE_JSON: code back to the recorded previous dirs; never the database
  local st="$1" ok=0 bdir ndir changed
  bdir="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["previous_backend_dir"])' "$st")"
  ndir="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["previous_nginx_dir"])' "$st")"
  changed="$(python3 -c 'import json,sys;print(" ".join(json.load(open(sys.argv[1]))["changed"]))' "$st")"
  say "rollback: services [$changed] back to backend ${bdir##*/} / nginx ${ndir##*/}; the database stays as it is"
  if [[ " $changed " == *" backend "* ]]; then
    dc "$bdir" stop -t 60 notification-worker || ok=1
    dc "$bdir" up -d --no-deps --no-build --force-recreate backend || ok=1
    wait_healthy || ok=1
    wait_api || { $DOCKER exec "$NGINX" nginx -s reload > /dev/null 2>&1 || true; wait_api || ok=1; }
    dc "$bdir" up -d --no-deps --no-build --force-recreate notification-worker || ok=1
  fi
  if [[ " $changed " == *" nginx "* ]]; then
    dc "$ndir" up -d --no-deps --no-build --force-recreate nginx || ok=1
    pause 3
  fi
  local rp; rp="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1])).get("repinned",""))' "$st")"
  if [ -n "$rp" ]; then
    local tag7; tag7="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["release"].split("-")[1])' "$st")"
    [ -f "$rp/$F.pre-$tag7" ] && mv -f "$rp/$F.pre-$tag7" "$rp/$F" && say "restored $(basename "$rp")/$F"
  fi
  local pc pp
  pc="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["previous_current"])' "$st")"
  pp="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["previous_previous"])' "$st")"
  if [ -n "$pc" ]; then set_link current "$pc"; else rm -f "$R/current"; fi
  if [ -n "$pp" ]; then set_link previous "$pp"; else rm -f "$R/previous"; fi
  [ "$(code "$API/health")" = 200 ] || ok=1
  local want_js; want_js="$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["previous_served_js"])' "$st")"
  [ "$(served_js)" = "$want_js" ] || { say "served main.dart.js is not the previous one"; ok=1; }
  return $ok
}

write_record() {  # write_record RESULT
  local result="$1" rec="$R/$REL/RELEASE_RECORD.json"
  [ -d "$R/$REL" ] || rec="$WORK/RELEASE_RECORD.json"
  printf '%s\n' "${CHECKS[@]}" > "$WORK/checks.txt"
  RESULT="$result" REC="$rec" PLAN="$PLAN_FILE" PLAN_ID="$PLAN_ID_FULL" START="$START" \
  BACKUP_FILE="$BACKUP_FILE" BACKUP_SHA="${BACKUP_SHA:-}" BACKUP_ENTRIES="${BACKUP_ENTRIES:-}" \
  ALEMBIC_BEFORE="$ALEMBIC" ALEMBIC_AFTER="$(db_sql 'select version_num from alembic_version' || true)" \
  PREV_BACKEND="$BACKEND_DIR" PREV_NGINX="$NGINX_DIR" PREV_IMAGE="$BACKEND_IMAGE" PREV_JS="$SERVED_JS" \
  IDS_BEFORE="$IDS_BEFORE" IDS_AFTER="$(ids)" SERVED="$(served_js || true)" LOG="$LOG_FILE" CHECKS_FILE="$WORK/checks.txt" \
  python3 - <<'PY'
import json, os
e = os.environ
plan = json.loads(e["PLAN_JSON"])
checks = [dict(zip(("status", "name", "detail"), l.split("|", 2))) for l in open(e["CHECKS_FILE"]).read().splitlines() if l]
rec = {"release": plan["release"], "commit": plan["commit"], "plan_id": e["PLAN_ID"], "scope": plan["scope"],
       "result": e["RESULT"], "started_utc": e["START"], "finished_utc": __import__("datetime").datetime.now(__import__("datetime").timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
       "alembic_before": e["ALEMBIC_BEFORE"], "alembic_after": e["ALEMBIC_AFTER"], "migrations": plan["migrations"],
       "non_additive": plan["non_additive"], "bootstrap": plan["bootstrap"],
       "backup": {"file": e["BACKUP_FILE"], "sha256": e["BACKUP_SHA"], "entries": e["BACKUP_ENTRIES"]},
       "previous": {"backend_dir": e["PREV_BACKEND"], "nginx_dir": e["PREV_NGINX"], "backend_image": e["PREV_IMAGE"], "served_main_js": e["PREV_JS"]},
       "served_main_js": e["SERVED"], "containers_before": e["IDS_BEFORE"].splitlines(), "containers_after": e["IDS_AFTER"].splitlines(),
       "checks": checks, "log": e["LOG"]}
with open(e["REC"], "w") as fh:
    json.dump(rec, fh, indent=1, sort_keys=True)
PY
  chmod 644 "$rec"
  mkdir -p "$SHARED" && printf '%s %s %s %s %s\n' "$(date -u +%FT%TZ)" "$REL" "$(pj scope | tr ' ' '+')" "$result" "${PLAN_ID_FULL:0:12}" >> "$SHARED/releases.log"
  say "record: $rec"
}

notify() {  # Telegram summary; the token is read from the .env file and never printed
  local text="$1" envf="$SHARED/.env" tok chat
  [ -f "$envf" ] || envf="$BACKEND_DIR/.env"
  tok="$(grep -E '^TELEGRAM_BOT_TOKEN=' "$envf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d "\"' \r" || true)"
  chat="$(grep -E '^TELEGRAM_OPS_CHAT_ID=' "$envf" 2>/dev/null | head -1 | cut -d= -f2- | tr -d "\"' \r" || true)"
  if [ -z "$tok" ] || [ -z "$chat" ]; then say "telegram: not configured (TELEGRAM_BOT_TOKEN / TELEGRAM_OPS_CHAT_ID)"; return 0; fi
  local c
  c="$(printf 'url = "%s/bot%s/sendMessage"\n' "$TELEGRAM_API" "$tok" | $CURL -s -m 15 -o /dev/null -w '%{http_code}' -K - \
        --data-urlencode "chat_id=$chat" --data-urlencode "text=$text" 2>/dev/null || true)"
  say "telegram: HTTP ${c:-000}"
}

finish() {  # finish RESULT EXITCODE
  local result="$1" rc="$2" summary
  write_record "$result" || say "WARN  could not write the release record"
  summary="$( [ "$rc" = 0 ] && echo "✅" || echo "🚨") RELEASE $REL ($(pj scope | tr ' ' '+'))
Result: $result
Commit: ${SHA7} · plan ${PLAN_ID_FULL:0:12}
Alembic: ${ALEMBIC:-?} -> $(db_sql 'select version_num from alembic_version' || echo '?')
Backup: $(basename "${BACKUP_FILE:-none}")
Checks: $(printf '%s\n' "${CHECKS[@]}" | grep -c '^PASS' || true) passed, $(printf '%s\n' "${CHECKS[@]}" | grep -c '^FAIL' || true) failed"
  notify "$summary"
  say ""
  say "RESULT: $result"
  rm -rf "${WORK:-/nonexistent-release-work}"
  exit "$rc"
}

on_exit() {  # `set -e` stopped the run somewhere unexpected: still record, roll back if needed, notify
  local rc=$?
  if [ -n "$IN_RUN" ]; then IN_RUN=""; on_failure "unexpected failure (exit $rc)"; fi
  rm -rf "${WORK:-/nonexistent-release-work}"
}
on_failure() {  # before the switch nothing changed; after it, roll the code back
  say "ERROR: $1 (phase: $PHASE)"
  if [ -n "$SWITCHED" ]; then
    if rollback_to "$R/$REL/PREVIOUS_STATE.json"; then finish "ROLLED BACK (failed during $PHASE)" 1
    else finish "ROLLBACK FAILED - inspect production now (ROLLBACK.md in $R/$REL)" 3; fi
  fi
  finish "FAILED BEFORE SWITCH during $PHASE (production code unchanged$( [ "$PHASE" = migrate ] && echo '; check alembic current'))" 1
}

# ------------------------------------------------------------------ run
cmd_run() {
  local plan="" plan_id="" artifact="" image="" staged=""
  while [ $# -gt 0 ]; do case "$1" in
    --plan) plan="${2:?}"; shift 2;; --plan-id) plan_id="${2:?}"; shift 2;; --artifact) artifact="${2:?}"; shift 2;;
    --image) image="${2:?}"; shift 2;; --staged) staged="${2:?}"; shift 2;; *) die "unknown argument $1";; esac; done
  [ "$(id -u)" = 0 ] || [ -n "${RELEASE_ALLOW_NON_ROOT:-}" ] || die "run as root"
  [ -f "$plan" ] || die "--plan FILE is required"
  [[ "$plan_id" =~ ^[0-9a-f]{12,64}$ ]] || die "--plan-id must be the approved plan id (12-64 hex)"
  PLAN_FILE="$(readlink -f "$plan")"; PLAN_JSON="$(cat "$PLAN_FILE")"
  PLAN_ID_FULL="$(plan_check)" || die "plan rejected"
  case "$PLAN_ID_FULL" in "$plan_id"*) ;; *) die "plan id mismatch: this plan is ${PLAN_ID_FULL:0:12}, approved was $plan_id. Nothing changed.";; esac
  REL="$(pj release)"; SHA7="$(pj commit | cut -c1-7)"; local scope; scope="$(pj scope)"

  # detach so that a dropped SSH session cannot stop a half-done switch; follow the log meanwhile
  LOG_FILE="$LOG_DIR/$REL.log"
  if [ -z "${RELEASE_FOREGROUND:-}" ]; then
    mkdir -p "$LOG_DIR"; chmod 700 "$LOG_DIR"
    # create the log before the child does: tail -f gives up at once on a file that does not exist yet,
    # and the first release then showed no progress and no RESULT line (it still waited and exited right)
    touch "$LOG_FILE"; chmod 600 "$LOG_FILE"
    RELEASE_FOREGROUND=1 setsid nohup bash "$SELF" run --plan "$PLAN_FILE" --plan-id "$plan_id" \
      ${artifact:+--artifact "$(readlink -f "$artifact")"} ${image:+--image "$(readlink -f "$image")"} \
      ${staged:+--staged "$staged"} >> "$LOG_FILE" 2>&1 < /dev/null &
    local pid=$!
    say "release running as pid $pid; log $LOG_FILE (closing this session does not stop it)"
    tail -n +1 -f --pid="$pid" "$LOG_FILE" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    tail -n 50 "$LOG_FILE" | grep -qE '^RESULT: (RELEASED|ALREADY RELEASED)' && return 0
    return 1
  fi
  [ -n "${RELEASE_LOG_TO:-}" ] && LOG_FILE="$RELEASE_LOG_TO"

  exec 9> "$R/.release.lock"
  flock -n 9 || die "another release is running (lock $R/.release.lock)"
  WORK="$(mktemp -d)"; trap on_exit EXIT
  START="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  say "== release $REL, plan ${PLAN_ID_FULL:0:12}, scope [$scope], started $START"
  live_facts
  IDS_BEFORE="$(ids)"; DB_ID_BEFORE="$(cid "$DB")"; NGINX_ID_BEFORE="$(cid "$NGINX")"; BACKEND_ID_BEFORE="$(cid "$BACKEND")"
  NEW="$R/$REL"
  if [ "$(readlink "$R/current" 2>/dev/null)" = "$NEW" ] && [ -f "$NEW/RELEASE_RECORD.json" ] \
     && grep -q '"result": "RELEASED' "$NEW/RELEASE_RECORD.json"; then
    say "RESULT: ALREADY RELEASED ($REL is current)"; exit 0
  fi
  IN_RUN=1

  step "1. PREFLIGHT"
  PHASE=preflight
  common_checks "$scope"
  [ -n "$artifact$staged" ] || fail "artifact" "--artifact or --staged is required"
  if [ -n "$artifact" ]; then
    [ "$(sha256sum "$artifact" | cut -d' ' -f1)" = "$(pj artifact_sha256)" ] && pass "artifact SHA-256" || fail "artifact SHA-256" "does not match the plan"
  fi
  if [[ " $scope " == *" backend "* ]]; then
    [ -f "$image" ] && [ "$(sha256sum "$image" | cut -d' ' -f1)" = "$(pj image_sha256)" ] && pass "image SHA-256" || fail "image SHA-256" "missing or does not match the plan"
  fi
  [ "$FAILS" -eq 0 ] || { IN_RUN=""; finish "FAILED BEFORE SWITCH: preflight found $FAILS problem(s); nothing changed" 1; }

  step "2. BACKUP"
  PHASE=backup
  do_backup

  step "3. STAGE"
  PHASE=stage
  if [ "$(pj bootstrap)" = true ] && [ ! -f "$SHARED/.env" ]; then
    install -d -m 700 "$SHARED"
    cp -p "$BACKEND_DIR/.env" "$SHARED/.env.new"; sed -i '/^APP_RELEASE=/d' "$SHARED/.env.new"; chmod 600 "$SHARED/.env.new"
    mv "$SHARED/.env.new" "$SHARED/.env"
    say "bootstrap: $SHARED/.env created from $(basename "$BACKEND_DIR")/.env ($(names "$SHARED/.env" | wc -l) names, APP_RELEASE moved to the overlay)"
    ENV_SRC="$SHARED/.env"
  fi
  install -d -m 700 "$SHARED/env-history"
  cp -p "$SHARED/.env" "$SHARED/env-history/$(date -u +%Y%m%d-%H%M%S)-pre-$REL.env"
  if [ -n "$staged" ]; then
    [ "$staged" = "$NEW" ] && [ -d "$NEW" ] || die "--staged must be $NEW"
  elif [ -d "$NEW" ]; then
    [ "$(cat "$NEW/.release-plan" 2>/dev/null)" = "$PLAN_ID_FULL" ] || die "$NEW exists and was not staged by this plan"
    say "re-using $NEW (staged by this plan in an earlier attempt)"
  else
    extract_artifact "$artifact"
  fi
  printf '%s\n' "$PLAN_ID_FULL" > "$NEW/.release-plan"
  [ "$(tr -d '\r\n' < "$NEW/RELEASE_COMMIT.txt")" = "$(pj commit)" ] || die "RELEASE_COMMIT.txt does not match the plan"
  cp "$PLAN_FILE" "$NEW/RELEASE_PLAN.json"
  [ -e "$NEW/.env" ] || ln -s ../shared/.env "$NEW/.env"
  [ "$(readlink "$NEW/.env")" = ../shared/.env ] || die "$NEW/.env must link to ../shared/.env"
  if [[ " $scope " == *" backend "* ]]; then
    TAG="mushukistan-backend:$SHA7"
    $DOCKER image inspect "$TAG" > /dev/null 2>&1 || gunzip -c "$image" | $DOCKER load
    local heads; heads="$($DOCKER run --rm --entrypoint alembic "$TAG" heads < /dev/null 2>/dev/null | grep '(head)' || true)"
    [ "$heads" = "$(pj alembic_to) (head)" ] || die "image alembic heads '$heads' != plan $(pj alembic_to)"
  else
    TAG="$BACKEND_IMAGE"
  fi
  render_overlay "$NEW/$TEMPLATE_REL" "${TAG##*:}" > "$NEW/$F"
  if [[ " $scope " != *" web "* ]]; then
    for n in docker-compose.yml docker-compose.prod.yml docker-compose.notifications.yml infrastructure/nginx/default.conf; do
      cmp -s "$NGINX_DIR/$n" "$NEW/$n" || die "$n differs from the served release: Nginx would change, so plan this release with --web"
    done
    if [ ! -e "$NEW/frontend/build/web" ]; then
      mkdir -p "$NEW/frontend/build" "$NEW/website"
      ln -s "$WEB_DIR" "$NEW/frontend/build/web"; ln -s "$LANDING_DIR" "$NEW/website/dist"
      say "web files: links to the served $WEB_DIR and $LANDING_DIR"
    fi
  else
    [ "$(sha256sum "$NEW/frontend/build/web/main.dart.js" | cut -d' ' -f1)" = "$(pj main_dart_js_sha256)" ] || die "staged main.dart.js is not the planned build"
  fi
  dc "$NEW" config --quiet && say "compose config: OK"
  local net nimg; net="$($DOCKER inspect -f '{{range $k,$v := .NetworkSettings.Networks}}{{$k}} {{end}}' "$NGINX" | awk '{print $1}')"
  nimg="$(image_of "$NGINX")"
  $DOCKER run --rm --pull=never --network "$net" -v "$NEW/infrastructure/nginx/default.conf:/etc/nginx/conf.d/default.conf:ro" \
    -v "$(readlink -f "$NEW/frontend/build/web"):/usr/share/nginx/html:ro" -v "$(readlink -f "$NEW/website/dist"):/var/www/landing:ro" \
    -v /etc/letsencrypt:/etc/letsencrypt:ro "$nimg" nginx -t < /dev/null > "$WORK/nginx-t.txt" 2>&1 \
    && say "nginx -t (throwaway container): OK" || { cat "$WORK/nginx-t.txt"; die "nginx -t failed for the new config"; }
  cat > "$NEW/ROLLBACK.md" <<EOF
Rollback of $REL (code only; never alembic downgrade). Run as root:
  bash $R/$REL/scripts/release/release.sh rollback --release $REL
It recreates the changed services from the directories recorded in PREVIOUS_STATE.json and
restores the current/previous links. Database restore: only by owner decision, from
$BACKUP_FILE (rehearse on a scratch database first; data written since the release is lost).
EOF

  if [[ " $scope " == *" backend "* ]]; then
    step "4. PREFLIGHT CONFIG + MIGRATIONS"
    PHASE=migrate
    # .env is a link to ../shared/.env, which does not exist inside the container: mount the real file
    dc "$NEW" run --rm --no-deps -T -v "$NEW:/repo:ro" -v "$(readlink -f "$NEW/.env"):/run/release.env:ro" \
      --entrypoint python backend /repo/backend/scripts/prod_preflight.py --env-file /run/release.env \
      > "$WORK/preflight.txt" 2>&1 || { tail -20 "$WORK/preflight.txt"; die "prod_preflight.py failed (names only above)"; }
    tail -3 "$WORK/preflight.txt"
    local now_rev; now_rev="$(db_sql 'select version_num from alembic_version')"
    if [ "$now_rev" != "$(pj alembic_to)" ]; then
      dc "$NEW" run --rm --no-deps -T backend alembic upgrade "$now_rev:head" --sql > "$WORK/migration.sql" 2>/dev/null \
        || die "could not render the migration SQL"
      if grep -qiE 'DROP TABLE|DROP COLUMN|RENAME|ALTER COLUMN [^;]* TYPE|SET NOT NULL|TRUNCATE|DELETE FROM|DROP TYPE' "$WORK/migration.sql" \
         && [ "$(pj non_additive)" != true ]; then
        die "the migration SQL is non-additive but the plan was not approved as non-additive"
      fi
      say "migrating $now_rev -> $(pj alembic_to) while ${BACKEND_IMAGE} still serves"
      dc "$NEW" run --rm --no-deps -T backend alembic upgrade head
      [ "$(db_sql 'select version_num from alembic_version')" = "$(pj alembic_to)" ] || die "alembic is not at $(pj alembic_to) after the upgrade"
      say "alembic: $(pj alembic_to)"
    else
      say "no migration needed (alembic already $(pj alembic_to))"
    fi
  fi

  step "5. SWITCH"
  PHASE=switch
  local changed=""
  [[ " $scope " == *" backend "* ]] && changed="backend"
  [[ " $scope " == *" web "* ]] && changed="$changed nginx"
  REPIN_TARGET=""; [[ " $scope " == *" backend "* && " $scope " != *" web "* ]] && REPIN_TARGET="$NGINX_DIR"
  python3 - "$NEW/PREVIOUS_STATE.json" <<PY
import json, sys
json.dump({"release": "$REL", "plan_id": "$PLAN_ID_FULL", "changed": "$changed".split(),
           "previous_backend_dir": "$BACKEND_DIR", "previous_backend_image": "$BACKEND_IMAGE",
           "previous_nginx_dir": "$NGINX_DIR", "previous_served_js": "$SERVED_JS",
           "previous_current": "$CURRENT", "previous_previous": "$PREVIOUS",
           "repinned": "$REPIN_TARGET"}, open(sys.argv[1], "w"), indent=1)
PY
  if [[ " $scope " == *" web "* ]]; then  # same format as activate-web-release.sh: release-web rollback keeps working
    printf 'recorded_utc=%s\napproval_id=%s\nprevious_working_dir=%s\nprevious_config_files=%s\nprevious_web=%s\nprevious_landing=%s\nrollback=bash %s/scripts/release/release.sh rollback --release %s\ncontainer_ids_before:\n%s\n' \
      "$START" "${RELEASE_APPROVAL_ID:-none}" "$NGINX_DIR" "$NGINX_FILES" "$WEB_DIR" "$LANDING_DIR" "$NEW" "$REL" "$IDS_BEFORE" > "$NEW/PREVIOUS_STATE.txt"
  fi
  SWITCHED=1
  if [[ " $scope " == *" backend "* ]]; then
    local t0 n i; t0=$(date +%s)
    dc "$NEW" stop -t 60 notification-worker; say "old worker stopped in $(( $(date +%s) - t0 )) s"
    for i in $(seq 1 30); do n="$(db_sql "select count(*) from notification_push_jobs where status = 'sending'")"; [ "$n" = 0 ] && break; pause 2; done
    say "push jobs still 'sending': $n"
    dc "$NEW" up -d --no-deps --no-build --force-recreate backend
    wait_healthy || die "backend did not become healthy"
    if wait_api; then say "API 200 again without an Nginx reload"
    else $DOCKER exec "$NGINX" nginx -s reload; wait_api || die "API not 200 after the backend swap"; fi
    dc "$NEW" up -d --no-deps --no-build --force-recreate notification-worker
    repin "$REPIN_TARGET" "${BACKEND_IMAGE##*:}" "$SHA7"
  fi
  if [[ " $scope " == *" web "* ]]; then
    dc "$NEW" up -d --no-deps --no-build --force-recreate nginx
    pause 3
  fi
  set_link previous "${CURRENT:-$BACKEND_DIR}"
  set_link current "$NEW"
  say "current -> $REL, previous -> $(basename "${CURRENT:-$BACKEND_DIR}")"

  step "6. VERIFY"
  PHASE=verify
  pause 5
  if verify_release "$scope"; then
    IN_RUN=""
    finish "RELEASED $REL" 0
  fi
  IN_RUN=""
  step "7. AUTOMATIC ROLLBACK ($FAILS check(s) failed)"
  PHASE=rollback
  if rollback_to "$NEW/PREVIOUS_STATE.json"; then finish "ROLLED BACK: $FAILS check(s) failed after the switch; code restored, database kept at $(pj alembic_to)" 1
  else finish "ROLLBACK FAILED - inspect production now (see $NEW/ROLLBACK.md)" 3; fi
}

cmd_status() {
  live_facts; print_facts
  say "containers:"; ids | sed 's/^/  /'
  [ -f "$SHARED/releases.log" ] && { say "last releases:"; tail -5 "$SHARED/releases.log" | sed 's/^/  /'; }
  return 0
}

cmd_rollback() {
  local rel=""
  while [ $# -gt 0 ]; do case "$1" in --release) rel="${2:?}"; shift 2;; *) die "unknown argument $1";; esac; done
  [[ "$rel" =~ ^[0-9]{8}-[0-9a-f]{7}-[A-Za-z0-9._-]{1,40}$ ]] || die "--release NAME is required"
  [ "$(readlink "$R/current")" = "$R/$rel" ] || die "$rel is not current; only the current release can be rolled back"
  [ -f "$R/$rel/PREVIOUS_STATE.json" ] || die "$R/$rel/PREVIOUS_STATE.json missing"
  exec 9> "$R/.release.lock"; flock -n 9 || die "another release is running"
  PLAN_FILE="$R/$rel/RELEASE_PLAN.json"; PLAN_JSON="$(cat "$PLAN_FILE")"; REL="$rel"; live_facts
  if rollback_to "$R/$rel/PREVIOUS_STATE.json"; then
    printf '%s %s rollback OK\n' "$(date -u +%FT%TZ)" "$rel" >> "$SHARED/releases.log"; notify "↩️ ROLLBACK of $rel: OK (database unchanged)"; say "RESULT: ROLLED BACK $rel"
  else
    notify "🚨 ROLLBACK of $rel FAILED"; say "RESULT: ROLLBACK FAILED"; return 3
  fi
}

verb="${1:-}"; shift || true
case "$verb" in
  dry-run) cmd_dry_run "$@" ;;
  run) cmd_run "$@" ;;
  status) cmd_status ;;
  rollback) cmd_rollback "$@" ;;
  *) sed -n '2,20p' "$SELF" 2>/dev/null || true; die "usage: release.sh dry-run|run|status|rollback" ;;
esac
