#!/usr/bin/env bash
# Release rehearsal with real Docker. Runs ONLY on a disposable GitHub Actions runner
# (.github/workflows/release-rehearsal.yml, started by hand). It never runs on a server or the
# owner's PC, and it reaches nothing outside the runner.
#
# It builds a copy of production's layout on the runner (separate backend and Nginx working
# dirs, a real .env inside the backend dir, a private overlay pinned to the base image, the
# database at the base commit's Alembic head, self-signed certificates for the real host names),
# then drives the real release.sh the way the owner does:
#   1. release TARGET (backend + web): bootstrap shared/.env, backup, all pending migrations in
#      one release, switch, verification            -> RELEASED
#   2. the same plan again                          -> ALREADY RELEASED, nothing changes
#   3. a second release whose verification fails    -> ROLLED BACK to release 1 automatically
#   4. `release.sh rollback` of release 1           -> code back to the base dirs; the database
#                                                      stays at the new head (never downgraded)
# Fake secrets only: every key and certificate is generated here and thrown away with the runner.
#
#   bash scripts/release/tests/rehearsal.sh BASE_SHA TARGET_SHA
set -euo pipefail
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "rehearsal.sh runs only on a GitHub Actions runner" >&2; exit 2; }
# sudo-rs on current runner images ignores -E: pass the variables this script reads by name.
[ "$(id -u)" = 0 ] || exec sudo env "PATH=$PATH" "GITHUB_ACTIONS=$GITHUB_ACTIONS" "RUNNER_TEMP=${RUNNER_TEMP:-/tmp}" "ALLOW_NON_ADDITIVE=${ALLOW_NON_ADDITIVE:-false}" bash "$0" "$@"
git config --global --add safe.directory "$(pwd)"   # root works in the runner user's checkout

BASE="$(git rev-parse --verify "${1:?BASE_SHA}^{commit}")"
TARGET="$(git rev-parse --verify "${2:?TARGET_SHA}^{commit}")"
B7="${BASE:0:7}"; T7="${TARGET:0:7}"
REPO="$(git rev-parse --show-toplevel)"; cd "$REPO"
R=/opt/mushukistan-releases
W="${RUNNER_TEMP:-/tmp}/rehearsal"; rm -rf "$W"; mkdir -p "$W/bin" "$W/out"
FILES="-f docker-compose.yml -f docker-compose.prod.yml -f docker-compose.notifications.yml -f docker-compose.notification-release.yml"
TEMPLATE=infrastructure/docker-compose.notification-release.example.yml
FAILS=0
ok()   { echo "PASS  $*"; }
bad()  { echo "FAIL  $*"; FAILS=$((FAILS+1)); }
step() { echo; echo "######## $*"; }
expect() { local what="$1" want="$2" got="$3"; [ "$got" = "$want" ] && ok "$what = $want" || bad "$what: want '$want', got '$got'"; }

# ---------------------------------------------------------------- tooling the release script uses
cat > "$W/bin/curl" <<'EOF'
#!/usr/bin/env bash
# the real host names resolve to this runner; the certificates are self-signed
exec /usr/bin/curl --resolve mushukistan.uz:443:127.0.0.1 --resolve www.mushukistan.uz:443:127.0.0.1 \
  --resolve api.mushukistan.uz:443:127.0.0.1 -k "$@"
EOF
printf '#!/usr/bin/env bash\nexit 0\n' > "$W/bin/verify-ok.sh"
printf '#!/usr/bin/env bash\necho "rehearsal: forced public verification failure"; exit 1\n' > "$W/bin/verify-fail.sh"
chmod +x "$W/bin/"*
export CURL_BIN="$W/bin/curl" TLS_CHECK_SCRIPT=/nonexistent RELEASE_LOG_DIR="$W/logs" BACKUP_DIR=/root/mushukistan-backups

# ---------------------------------------------------------------- images and artifacts
fake_web() {  # fake_web MARK: a minimal web build that passes package-release.sh's checks
  rm -rf frontend/build/web website/dist
  mkdir -p frontend/build/web/canvaskit website/dist/en website/dist/uz
  printf '/* rehearsal %s */ const api="https://api.mushukistan.uz/api/v1/";\n' "$1" > frontend/build/web/main.dart.js
  printf '_flutter.loader.load({config:{"useLocalCanvasKit":true}});\n' > frontend/build/web/flutter_bootstrap.js
  printf '<!doctype html><title>app %s</title>\n' "$1" > frontend/build/web/index.html
  : > frontend/build/web/canvaskit/canvaskit.wasm
  for d in website/dist website/dist/en website/dist/uz; do printf '<!doctype html><title>landing</title>\n' > "$d/index.html"; done
}
package() {  # package SHA LABEL MARK -> prints the artifact path
  fake_web "$3" >&2
  bash scripts/deploy/package-release.sh --label "$2" --sha "$1" >&2
  ls "$REPO"/release/*-"${1:0:7}"-"$2".tar.gz
}
step "build backend images (one at a time)"
for s in "$BASE" "$TARGET"; do
  [ -f "release/mushukistan-backend-${s:0:7}.tar.gz" ] || bash scripts/deploy/build-backend-image.sh --sha "$s"
done
ART_BASE="$(package "$BASE" base base)"
ART_1="$(package "$TARGET" rehearsal one)"; JS_1="$(sha256sum frontend/build/web/main.dart.js | cut -d' ' -f1)"
ART_2="$(package "$TARGET" rehearsal-fail two)"; JS_2="$(sha256sum frontend/build/web/main.dart.js | cut -d' ' -f1)"
IMG="release/mushukistan-backend-$T7.tar.gz"
docker image rm "mushukistan-backend:$T7" > /dev/null   # release.sh must load it from the tarball

# ---------------------------------------------------------------- fake production secrets
step "fake secrets, certificates and the base layout"
mkdir -p /opt/rehearsal-secrets /etc/letsencrypt/live/mushukistan.uz /var/www/certbot
openssl genrsa -out /opt/rehearsal-secrets/fcm.pem 2048 2>/dev/null
python3 - "$REPO/.env.example" "$B7" > "$W/base.env" <<'PY'
import base64, json, os, secrets, sys
key = open("/opt/rehearsal-secrets/fcm.pem").read()
json.dump({"type": "service_account", "project_id": "rehearsal", "private_key_id": "0" * 40, "private_key": key,
           "client_email": "rehearsal@rehearsal.iam.gserviceaccount.com", "client_id": "1",
           "token_uri": "https://oauth2.googleapis.com/token"}, open("/opt/rehearsal-secrets/firebase.json", "w"))
os.chmod("/opt/rehearsal-secrets/firebase.json", 0o644)
pw = secrets.token_hex(16)
over = {"APP_ENV": "production", "POSTGRES_PASSWORD": pw,
        "DATABASE_URL": f"postgresql+psycopg://mushukistan:{pw}@db:5432/mushukistan",
        "JWT_SECRET_KEY": secrets.token_hex(32), "CORS_ALLOWED_ORIGINS": "https://mushukistan.uz",
        "PUBLIC_APP_BASE_URL": "https://mushukistan.uz", "RESEND_API_KEY": "re_rehearsal_not_a_key",
        "GOOGLE_OAUTH_CLIENT_ID": "rehearsal.apps.googleusercontent.com", "R2_ACCOUNT_ID": "rehearsal",
        "R2_ACCESS_KEY_ID": "rehearsal", "R2_SECRET_ACCESS_KEY": "rehearsal",
        "R2_PUBLIC_BASE_URL": "https://media.invalid", "FIREBASE_PROJECT_ID": "rehearsal",
        "FIREBASE_CREDENTIALS_HOST_PATH": "/opt/rehearsal-secrets/firebase.json",
        "FIREBASE_CREDENTIALS_FILE": "/run/secrets/firebase-admin.json",
        "PUSH_TOKEN_ENCRYPTION_KEY": base64.urlsafe_b64encode(os.urandom(32)).decode(),
        "POSTHOG_PROJECT_TOKEN": "", "APP_RELEASE": sys.argv[2]}
for line in open(sys.argv[1], encoding="utf-8"):
    if "=" in line and not line.lstrip().startswith("#"):
        name = line.split("=", 1)[0].strip()
        print(f"{name}={over.get(name, line.split('=', 1)[1].strip())}")
PY
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=mushukistan.uz" \
  -addext "subjectAltName=DNS:mushukistan.uz,DNS:www.mushukistan.uz,DNS:api.mushukistan.uz" \
  -keyout /etc/letsencrypt/live/mushukistan.uz/privkey.pem -out /etc/letsencrypt/live/mushukistan.uz/fullchain.pem 2>/dev/null

# ---------------------------------------------------------------- base layout (like production today)
rm -rf "$R"; mkdir -p "$R"
BASE_NAME="$(basename "$ART_BASE" .tar.gz)"
BASE_BE="$R/$BASE_NAME-backend"; BASE_WEB="$R/$BASE_NAME-web"
for d in "$BASE_BE" "$BASE_WEB"; do
  tar -xzf "$ART_BASE" -C "$W"; mv "$W/$BASE_NAME" "$d"
  install -m 0600 "$W/base.env" "$d/.env"
  grep -v '^[[:space:]]*#' "$TEMPLATE" | sed "s/<sha7>/$B7/g" > "$d/docker-compose.notification-release.yml"
done
docker load -q -i "release/mushukistan-backend-$B7.tar.gz"
(cd "$BASE_BE" && docker compose $FILES --profile notifications up -d db)
for _ in $(seq 60); do [ "$(docker inspect -f '{{.State.Health.Status}}' mushukistan-db 2>/dev/null)" = healthy ] && break; sleep 2; done
(cd "$BASE_BE" && docker compose $FILES --profile notifications run --rm --no-deps -T backend alembic upgrade head)
(cd "$BASE_BE" && docker compose $FILES --profile notifications up -d --no-deps backend notification-worker)
for _ in $(seq 90); do [ "$(docker inspect -f '{{.State.Health.Status}}' mushukistan-backend 2>/dev/null)" = healthy ] && break; sleep 2; done
(cd "$BASE_WEB" && docker compose $FILES --profile notifications up -d --no-deps nginx)
sleep 3
expect "base API health" 200 "$("$CURL_BIN" -s -o /dev/null -w '%{http_code}' https://api.mushukistan.uz/api/v1/health)"
BASE_HEAD="$(docker exec mushukistan-db psql -U mushukistan -d mushukistan -tAc 'select version_num from alembic_version')"
echo "base Alembic revision: $BASE_HEAD"

# ---------------------------------------------------------------- plans, made with release.py's own code
make_plan() {  # make_plan ARTIFACT SCOPE JS_SHA OUT -> prints the plan id; the final dry run must pass
  python3 - "$TARGET" "$1" "$2" "$3" "$4" "$IMG" <<'PY'
import base64, hashlib, os, subprocess, sys
from pathlib import Path
sys.path.insert(0, "scripts/release")
import release as r
sha, art, scope, js, out, img = sys.argv[1:]
h = lambda p: hashlib.sha256(Path(p).read_bytes()).hexdigest()
chain = r.alembic_chain(sha)
plan = r.base_plan(sha, scope.split(","), "x", r.required_env(sha), r.head_of(chain))
# the owner's `plan --allow-non-additive` (release.sh refuses non-additive SQL without it)
plan["non_additive"] = os.environ.get("ALLOW_NON_ADDITIVE") == "true"
plan.update(release=Path(art).name[:-len(".tar.gz")], artifact_sha256=h(art), main_dart_js_sha256=js,
            image_sha256=h(img) if "backend" in plan["scope"] else "")
tpl = base64.b64encode(r.TEMPLATE.read_bytes()).decode()
def dry(p):
    proc = subprocess.run(["bash", "scripts/release/release.sh", "dry-run", "--plan-b64",
                           base64.b64encode(r.canonical(p)).decode(), "--template-b64", tpl], capture_output=True, text=True)
    print(proc.stdout + proc.stderr, file=sys.stderr)
    return proc.returncode, proc.stdout.splitlines()
_, log = dry(plan)
plan = r.complete_with_facts(plan, r.facts(log), chain)
rc, _ = dry(plan)
if rc != 0:
    sys.exit("final dry run failed")
Path(out).write_bytes(r.canonical(plan))
print(r.plan_id(plan))
PY
}
run_release() {  # run_release PLAN ID ARTIFACT -> release.sh's exit code; output in $W/out/<id>.txt
  local rc=0
  bash scripts/release/release.sh run --plan "$1" --plan-id "$2" --artifact "$3" --image "$IMG" > "$W/out/$2.txt" 2>&1 || rc=$?
  cat "$W/out/$2.txt"; return $rc
}
live_image() { docker inspect -f '{{.Config.Image}}' "$1"; }
nginx_web() { docker inspect -f '{{range .Mounts}}{{if eq .Destination "/usr/share/nginx/html"}}{{.Source}}{{end}}{{end}}' mushukistan-nginx; }
alembic_now() { docker exec mushukistan-db psql -U mushukistan -d mushukistan -tAc 'select version_num from alembic_version'; }

# ---------------------------------------------------------------- 1. the release
step "1. release $T7 (backend + web, pending migrations, shared .env bootstrap)"
PLAN1="$W/plan1.json"; ID1="$(make_plan "$ART_1" backend,web "$JS_1" "$PLAN1")"
REL1="$(basename "$ART_1" .tar.gz)"
python3 -c "import json,sys;p=json.load(open(sys.argv[1]));print('migrations:',p['migrations'],'bootstrap:',p['bootstrap'])" "$PLAN1"
rc=0; export VERIFY_SCRIPT="$W/bin/verify-ok.sh"; run_release "$PLAN1" "$ID1" "$ART_1" || rc=$?
expect "release 1 exit code" 0 "$rc"
grep -q "^RESULT: RELEASED $REL1" "$W/out/$ID1.txt" && ok "RESULT: RELEASED" || bad "no RELEASED result"
expect "backend image" "mushukistan-backend:$T7" "$(live_image mushukistan-backend)"
expect "worker image" "mushukistan-backend:$T7" "$(live_image mushukistan-notification-worker-1)"
expect "Alembic" "$(python3 -c 'import sys;sys.path.insert(0,"scripts/release");import release as r;print(r.head_of(r.alembic_chain(sys.argv[1])))' "$TARGET")" "$(alembic_now)"
expect "current" "$R/$REL1" "$(readlink "$R/current")"
expect "Nginx web dir" "$R/$REL1/frontend/build/web" "$(nginx_web)"
expect "shared .env mode" 600 "$(stat -c %a "$R/shared/.env")"
expect ".env link" "../shared/.env" "$(readlink "$R/$REL1/.env")"
grep -q '^APP_RELEASE=' "$R/shared/.env" && bad "APP_RELEASE still in shared .env" || ok "APP_RELEASE moved to the overlay"
ls /root/mushukistan-backups/*pre-release-"$T7".dump > /dev/null 2>&1 && ok "pre-release backup exists" || bad "no pre-release backup"
expect "API health after release" 200 "$("$CURL_BIN" -s -o /dev/null -w '%{http_code}' https://api.mushukistan.uz/api/v1/health)"

step "2. the same plan again"
rc=0; run_release "$PLAN1" "$ID1" "$ART_1" || rc=$?
expect "re-run exit code" 0 "$rc"
grep -q '^RESULT: ALREADY RELEASED' "$W/out/$ID1.txt" && ok "ALREADY RELEASED" || bad "re-run did not report ALREADY RELEASED"

step "3. a release whose verification fails -> automatic rollback"
PLAN2="$W/plan2.json"; ID2="$(make_plan "$ART_2" backend,web "$JS_2" "$PLAN2")"
rc=0; export VERIFY_SCRIPT="$W/bin/verify-fail.sh"; run_release "$PLAN2" "$ID2" "$ART_2" || rc=$?
expect "failed release exit code" 1 "$rc"
grep -q '^RESULT: ROLLED BACK' "$W/out/$ID2.txt" && ok "RESULT: ROLLED BACK" || bad "no ROLLED BACK result"
expect "current after rollback" "$R/$REL1" "$(readlink "$R/current")"
expect "Nginx web dir after rollback" "$R/$REL1/frontend/build/web" "$(nginx_web)"
expect "served main.dart.js after rollback" "$JS_1" "$(docker exec mushukistan-nginx sha256sum /usr/share/nginx/html/main.dart.js | cut -d' ' -f1)"
expect "API health after rollback" 200 "$("$CURL_BIN" -s -o /dev/null -w '%{http_code}' https://api.mushukistan.uz/api/v1/health)"
export VERIFY_SCRIPT="$W/bin/verify-ok.sh"

step "4. rollback verb: release 1 -> base (database unchanged)"
HEAD_NOW="$(alembic_now)"; rc=0
bash scripts/release/release.sh rollback --release "$REL1" > "$W/out/rollback.txt" 2>&1 || rc=$?
cat "$W/out/rollback.txt"
expect "rollback exit code" 0 "$rc"
expect "backend image after rollback" "mushukistan-backend:$B7" "$(live_image mushukistan-backend)"
expect "Nginx web dir after rollback" "$BASE_WEB/frontend/build/web" "$(nginx_web)"
expect "Alembic unchanged by rollback" "$HEAD_NOW" "$(alembic_now)"
expect "API health on the base code" 200 "$("$CURL_BIN" -s -o /dev/null -w '%{http_code}' https://api.mushukistan.uz/api/v1/health)"
bash scripts/release/release.sh status || true

echo; echo "rehearsal: $FAILS failure(s)"
if [ "$FAILS" -ne 0 ]; then docker ps -a; docker logs --tail 80 mushukistan-backend || true; fi
[ "$FAILS" -eq 0 ]
