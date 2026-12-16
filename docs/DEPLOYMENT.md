# Production releases

One command per release and one approval per release. The command checks production, backs
up the database, stages a new release directory, migrates, switches, verifies, and rolls the
code back automatically if a check fails. The older gate-by-gate procedures are kept as the
fallback in `docs/DEPLOYMENT_MANUAL.md`.

## Agent runbook: read this first

### Ground rules

1. **Deploy only when the user asks in this conversation.** Nothing in this file authorizes a
   release by itself, and a release is never a side effect of another task.
2. **One approval per release.** The agent makes a plan, shows it to the owner and stops. The
   owner approves that exact plan with `approve release <plan id>`, and one approval covers the
   whole plan: the backup, the migrations listed in it, the switch and the automatic code
   rollback. A new plan id (any change to the commit, the artifacts, the migrations, the
   production state or the `.env` names) needs a new approval. Anything outside the plan
   (a manual container change, a restore, a `.env` edit, a second attempt after a failure)
   still needs its own explicit approval.
3. **How the approved plan runs** (owner decision 2026-12-11):
   - **Option C (now):** the owner runs `.\scripts\release.ps1 run <plan id> --via root`
     in their own PowerShell, because root SSH needs their key passphrase.
   - **Option A (after the broker update is installed):** the owner signs the approval with
     `.\scripts\release.ps1 approve <plan id>`; the agent then runs
     `.\scripts\release.ps1 run <plan id> --via deploy` through the restricted deploy account.
     The agent never reads or uses the approval key.
4. **Release only a pushed, CI-green `main` commit** (owner decision). `plan` refuses any other
   commit. Never activate an old staged release directory.
5. **Never print or commit secrets** (`.env` values, keystores, `key.properties`, Firebase or
   OAuth files). The scripts compare `.env` *names* only.
6. **Never** `alembic downgrade`, `docker compose down -v`, `docker volume rm`, or
   `docker compose up --build` on the server, and never build images on it (small host).
   `release.sh` does none of these.
7. **Never guess hosts or paths.** The SSH target is in the gitignored
   `scripts/deploy/local.env` (`bash scripts/deploy/ssh-target.sh`). The repository is public:
   host addresses, backup inventories, row counts and hardening notes live only in the
   gitignored `docs/private/PRODUCTION_STATE.md`.
8. After a release, report each flow as **VERIFIED**, **FAILED** or **NOT VERIFIED**, and
   update the facts below that changed.

### The release, step by step

From the repository root, in PowerShell (the wrapper calls `scripts/release/release.py`):

```powershell
# 1. Plan (agent). Builds locally, one heavy step at a time, then a read-only dry run on production.
.\scripts\release.ps1 plan --sha <main sha> --backend --web --label <name> --client-id-from-live
#    -> prints the plan id and a summary; files in release/plans/ (gitignored)

# 2. Show the summary to the owner and stop. The owner replies:  approve release <plan id>
#    Option A only: the owner also signs it:  .\scripts\release.ps1 approve <plan id>

# 3. Run.
.\scripts\release.ps1 run <plan id> --via root      # option C: the owner runs this
.\scripts\release.ps1 run <plan id> --via deploy    # option A: the agent runs this

# 4. Record (written by run; re-create with):
.\scripts\release.ps1 record <plan id>
```

`--backend`, `--web` or both. A backend-only release keeps serving the live web files; a
web-only release never touches the backend or the database.

**The plan** (canonical JSON; its SHA-256 is the plan id, the first 12 characters are shown) names
the commit, the release name, the SHA-256 of the source/web artifact, of the backend image and
of `main.dart.js`, the Alembic revision before and after, every pending migration, whether
they are non-additive, the required `.env` names, and the production state it was made
against (live directories, image, served bundle). If production changes after planning, the
run refuses before touching anything: re-plan, and approve the new id.

**Preflight (plan and run)**: the commit is on `origin/main` and every CI check passed;
the containers are running and healthy; the live state equals the plan's base; the live
private overlay equals the tracked template; every required `.env` name is present (missing
names are listed and the release stops; values are never read); disk and memory are
sufficient; the pending migrations are listed and their offline SQL is scanned.

**Non-additive migrations** (`DROP TABLE/COLUMN/TYPE`, `RENAME`, `ALTER COLUMN ... TYPE`,
`SET NOT NULL`, `TRUNCATE`, `DELETE FROM`) make a code rollback unsafe. `plan` refuses them
unless `--allow-non-additive` is given; the flag is part of the plan id and is shown in the
approval, so the owner approves it explicitly. Data updates (`UPDATE`, `INSERT`) are shown as a
count.

**What `run` does on the server** (`scripts/release/release.sh`, as root; detached, so a dropped
SSH connection does not stop it; one release at a time):

| Step | What happens | If it fails |
| --- | --- | --- |
| 1 Preflight | every check above, the uploaded artifact and image match the plan | `FAILED BEFORE SWITCH`, nothing changed |
| 2 Backup | `pg_dump -Fc` to `/root/mushukistan-backups/<ts>-pre-release-<sha7>.dump`, verified with `pg_restore --list`, `.sha256` beside it; copied to the operator PC by `run --via root` | `FAILED BEFORE SWITCH` |
| 3 Stage | new `/opt/mushukistan-releases/<release>`: source, web files (or links to the live ones), `.env` -> `../shared/.env`, overlay rendered from the template with the new image tag, `docker load`, `compose config`, `nginx -t` in a throwaway container | `FAILED BEFORE SWITCH`; the directory stays for inspection |
| 4 Migrate | `prod_preflight.py`, SQL scan, `alembic upgrade head` (all pending revisions in one transaction) | `FAILED BEFORE SWITCH`; a failed migration rolls back its own transaction |
| 5 Switch | worker stopped (waits for in-flight pushes), backend recreated and healthy, worker recreated; Nginx recreated for web; `current`/`previous` links moved atomically | automatic rollback |
| 6 Verify | backend/worker image, `APP_RELEASE`, Alembic, log errors, API endpoints, served `main.dart.js`, Nginx mounts, site pages, `verify-public.sh`, database container not recreated, TLS renewal (warning) | automatic rollback |
| 7 Record | `RELEASE_RECORD.json`, `shared/releases.log`, Telegram summary to the ops chat | - |

Results: `RELEASED <release>` (exit 0), `ALREADY RELEASED` (the same plan again; exit 0),
`FAILED BEFORE SWITCH` (exit 1, production unchanged apart from a staged directory and maybe a
backup or migrated schema), `ROLLED BACK` (exit 1, code back on the previous release),
`ROLLBACK FAILED` (exit 3, **stop and tell the owner**; the log and `ROLLBACK.md` in the release
directory have the manual commands).

### Rollback

- **Code** goes back automatically when a check after the switch fails. By hand, while the release
  is current: `.\scripts\release.ps1 rollback <release> --via root` (option A:
  `approve-rollback <release>` by the owner, then `rollback <release> --via deploy`). It
  recreates backend, worker and Nginx from the directories recorded in that release's
  `PREVIOUS_STATE.json`. Web releases also get the legacy `PREVIOUS_STATE.txt` that
  `release-web rollback` reads, but that path is not tested against releases made by this
  command: prefer the command above.
- **The database is never downgraded automatically.** Migrations are required to be additive
  (or explicitly approved as non-additive), so the previous code runs on the new schema. If data
  is damaged, the pre-release dump is the way back: restore it into a scratch database first,
  compare, and restore production only with the owner's explicit approval
  (`docs/DEPLOYMENT_MANUAL.md`, Rollback).

### Dry run

`.\scripts\release.ps1 dry-run <plan id>` repeats the read-only checks for a plan;
`.\scripts\release.ps1 inspect --sha <sha> --backend --web` does it without building (placeholder
hashes; never approvable). Both print exactly what a run would do and change nothing: no file,
link, container or image on the server. The agent may run them over root SSH only with the
owner's permission for read-only inspection, or through the deploy account (option A).

### Shared `.env`

`/opt/mushukistan-releases/shared/.env` (root, mode 0600) is the one production environment
file; every release links `.env -> ../shared/.env`. `APP_RELEASE` is not in it: the overlay
sets it per release. The first release under this process creates it from the live backend
directory's `.env` (shown as `bootstrap: yes` in the plan). Each release snapshots it into
`shared/env-history/` before changing anything. To change a value, the owner edits
`shared/.env` on the server; the next release picks it up (a running backend keeps its old
environment until it is recreated). Optional names that production may leave unset are listed in
`scripts/release/env-optional.txt`.

### Layout on the server

```
/opt/mushukistan-releases/
  shared/.env, shared/env-history/, shared/releases.log
  current  -> <release>          previous -> <release before it>
  <YYYYMMDD>-<sha7>-<label>/     RELEASE_PLAN.json, PREVIOUS_STATE.json, RELEASE_RECORD.json, ROLLBACK.md
  incoming/<release>/            uploads for option C
/root/mushukistan-backups/       pre-release dumps (+ .sha256)
/root/mushukistan-release-logs/  one log per run
```

### Fact status

Live facts change with every release: `.\scripts\release.ps1 status` prints them (read-only).
Private details (host, sizing, backups, container IDs) are in `docs/private/PRODUCTION_STATE.md`.

- Release branch: `main`. Compose project `mushukistan`: `mushukistan-db`, `mushukistan-backend`,
  `mushukistan-notification-worker-1` (profile `notifications`), `mushukistan-nginx`; files
  `docker-compose.yml`, `docker-compose.prod.yml`, `docker-compose.notifications.yml` and the
  per-release overlay `docker-compose.notification-release.yml` (rendered from
  `infrastructure/docker-compose.notification-release.example.yml`; no auto-migration on start).
- As of 2026-12-16: backend and web `20261216-0e3c545-warmth` (image `0e3c545`), Alembic
  `20261211_0041`, released with `release.ps1` (option C, run by the owner). `shared/.env`,
  `current` and `previous` exist (bootstrapped on 2026-12-16). Rollback target: backend
  `20261206-9923542-batch1-az01-backend`, web `20261208-9923542-batch1-az01-web` (code only; the
  database stays at 0041). The staged `20261216-659f600-warmth` (rolled back) is never reused.
- Hosting provider: unverified until the owner confirms it.

### Before the first release under this process (one time)

1. The owner runs the read-only check in their own PowerShell (it asks for the key passphrase):
   `python scripts\release\release.py inspect --sha origin/main --backend --web --via root`.
   It must report `overlay template` PASS and list any missing `.env` names; names production
   deliberately leaves unset go into `scripts/release/env-optional.txt`.
2. Trigger the manual GitHub workflow **Release rehearsal** once on the branch and check that it is green.
3. For option A later: the owner re-runs `install-server.sh` as root from a `main` checkout
   that contains this process (`docs/DEPLOYMENT_AUTOMATION.md`, section 14).

`release-web` stays the fallback for web releases until two releases have gone through this
process (owner decision, 2026-12-11).

### Troubleshooting

| Symptom | Meaning / action |
| --- | --- |
| `base differs from the plan` / `alembic_from differs` | production changed after planning: re-plan, new approval |
| `overlay template` FAIL | the live overlay has something the template lacks: compare by hand (no secrets in either), update the template in a reviewed commit |
| missing `.env` names | add them to `shared/.env` (owner), or to `env-optional.txt` if production may leave them unset |
| `another release is running` | the lock `/opt/mushukistan-releases/.release.lock` is held; check `status` and the latest log |
| connection dropped during `run` | the release continues on the server; `.\scripts\release.ps1 status`, then `record <plan id>` |
| `ROLLBACK FAILED` | stop; the release log and `ROLLBACK.md` have the commands; tell the owner |
| a word arrives cut or changed on the server (e.g. `no such service: notification-worke`, 2026-12-16) | something went over ssh unquoted: ssh joins arguments and the server's shell parses them again. `release.py` quotes every remote argument (`root_ssh`); keep it that way. The rehearsal does not cover that step |
| anything else | `docs/DEPLOYMENT_MANUAL.md`, Troubleshooting |

### Android

Not part of this command: `docs/DEPLOYMENT_MANUAL.md`, "Canonical production AAB build", and
the upload is done by the owner in Play Console. Automating the upload is a proposal only:
`docs/ANDROID_PLAY_UPLOAD.md`.

### Tests

- Offline (CI job "Release scripts"): `bash scripts/release/tests/test_release_sh.sh`,
  `python -m unittest discover -s scripts/deploy/automation/tests`,
  `python -m unittest discover -s scripts/release/tests -p "test_release_cli.py"`,
  `bash scripts/deploy/test_deploy_scripts.sh`.
- Real Docker (manual GitHub workflow "Release rehearsal", never on the operator PC or the
  server): `scripts/release/tests/rehearsal.sh` releases a target commit onto a copy of the
  production layout, re-runs it, forces a failed release (automatic rollback) and runs the
  rollback command.
