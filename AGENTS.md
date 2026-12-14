# Mushukistan Development Rules

- Documentation is the single source of truth.
- Read the relevant files in `/docs` before making changes.
- Never redesign the architecture without approval.
- Follow MVP-first development.
- Do not implement roadmap features early.
- Keep commits small and focused.
- Explain architectural decisions before major changes.

## Where to look in `docs/`

- Product and scope: `PROJECT_BIBLE.md`, `PRD.md`.
- Architecture and decisions: `ARCHITECTURE.md`, `ADRS.md` (record new decisions there).
- Contracts: `API.md`, `DATABASE.md`, `AUTH.md`, `SECURITY.md`.
- UI and Russian copy: `UI_UX.md`, `RU_STYLE_GUIDE.md`.
- Releases: `DEPLOYMENT.md` (fallback: `DEPLOYMENT_MANUAL.md`).

## Checking a change (as in `.github/workflows/ci.yml`)

- Backend (`backend/`): `ruff check app tests scripts`, `black --check app tests scripts`, `pytest`.
  Database tests need a disposable PostGIS database whose name contains `test`
  (`RUN_DB_INTEGRATION_TESTS=1`, `TEST_DATABASE_URL`); CI fails on any skipped test.
  New migrations must apply, downgrade to base and re-apply, and should stay additive.
- Frontend (`frontend/`): `flutter analyze`, `flutter test`. Do not run `dart format` on whole
  files: CI does not check formatting, so reformatting only adds unrelated diff.
- Release tooling: `bash scripts/deploy/test_deploy_scripts.sh` and the tests in
  `scripts/release/tests/`.

## Repository conventions

- The repository is public: never commit secrets, host addresses, backup inventories, row counts
  or hardening notes. Private production facts live in the gitignored `docs/private/`.
- Code goes through a branch and a pull request into `main`; docs-only notes (release records)
  may go straight to `main`.

## Deployment

- Read `docs/DEPLOYMENT.md` ("Agent runbook: read this first") before any release or production command.
- Deploy only when the owner asks. Production changes run only through `scripts/release.ps1 run <plan id>`
  after the owner approves that exact plan id (`approve release <plan id>`); a new plan id needs a new
  approval, and anything outside the plan needs its own approval.
