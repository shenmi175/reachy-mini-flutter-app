# Repo Wiki Change Log

## 2026-07-04 - Manual wiki bootstrap

- Reason:
  - User requested repo wiki creation based on `repo-wiki` skill and repository scan.
- Scope:
  - Replaced all placeholder docs under:
    - `index.md`
    - `00-overview.md`
    - `01-architecture.md`
    - `02-code-map.md`
    - `03-runtime-and-commands.md`
    - `04-data-and-config.md`
    - `05-api-and-entrypoints.md`
    - `06-business-flows.md`
    - `07-tests-and-quality.md`
    - `08-decisions.md`
    - `09-change-log.md`
  - Added module pages:
    - `modules/app.md`
    - `modules/features.md`
    - `modules/services.md`
    - `modules/agent.md`
    - `modules/commands.md`
    - `modules/routes.md`
  - Added flow/API companion docs:
    - `flows/route-overview-to-safety.md`
    - `api/endpoint-table.md`
- Evidence:
  - `repo-wiki/meta/repo-scan.md`
  - `AGENTIC.md`
  - `lib/src/...` core runtime files
  - `docs/migration-feature-inventory.md`
  - `docs/migration-roadmap.md`

## Pending follow-up

- Align remaining `Placeholder` routes (`moves`, `files`, `apps`, `nas`, `settings`) from `docs/migration-feature-inventory.md`.
- Expand endpoint-table with cross-link to code owner notes after UI/API changes.

