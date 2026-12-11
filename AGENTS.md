# Mushukistan Development Rules

- Documentation is the single source of truth.
- Always read /docs before making changes.
- Never redesign the architecture without approval.
- Follow MVP-first development.
- Do not implement roadmap features early.
- Keep commits small and focused.
- Explain architectural decisions before major changes

## Deployment

- Read `docs/DEPLOYMENT.md` ("Agent runbook: read this first") before any release or production command.
- Deploy only when the owner asks. Production changes run only through `scripts/release.ps1 run <plan id>`
  after the owner approves that exact plan id (`approve release <plan id>`); a new plan id needs a new
  approval, and anything outside the plan needs its own approval.
