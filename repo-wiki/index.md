# Repo Wiki Index

- Last updated: 2026-07-04
- Scope: Flutter control client at `E:\develop\reachy_mini_flutter`
- Source inputs used:
  - `repo-wiki/meta/repo-scan.md`
  - `AGENTIC.md`
  - `docs/migration-feature-inventory.md`
  - `docs/migration-roadmap.md`
  - Key runtime files in `lib/`

## Page index

| Category | File | Purpose |
|---|---|---|
| 01. Project Overview | `00-overview.md` | Project purpose, scope, and rollout status |
| 02. Architecture | `01-architecture.md` | Layered architecture and runtime model |
| 03. Code Map | `02-code-map.md` | Core directory and file map |
| 04. Runtime & Commands | `03-runtime-and-commands.md` | Polling loops, controllers, command flow |
| 05. Config & Data | `04-data-and-config.md` | Configuration model and persistence |
| 06. API & Entrypoints | `05-api-and-entrypoints.md` | HTTP/WS API surface and route conventions |
| 07. Business Flows | `06-business-flows.md` | End-to-end operational sequences |
| 08. Tests & Quality | `07-tests-and-quality.md` | Testing surface and quality constraints |
| 09. Decisions | `08-decisions.md` | Architecture/tech decisions and conflict notes |
| 10. Change Log | `09-change-log.md` | Maintenance log |

## Module pages

| Module | File |
|---|---|
| App / shell | `modules/app.md` |
| Feature matrix (routes) | `modules/features.md` |
| Services | `modules/services.md` |
| Agent communication | `modules/agent.md` |
| Commands | `modules/commands.md` |
| Routes | `modules/routes.md` |

## Flow + API lookup

| Type | File |
|---|---|
| Business flows | `flows/route-overview-to-safety.md` |
| API table | `api/endpoint-table.md` |

## Current implementation snapshot (2026-07-04)

- Fully implemented in app shell:
  - `overview`, `trends`, `diagnostics`, `motors`, `media`
- Not yet fully migrated:
  - `moves`, `files`, `apps`, `nas`, `settings` (currently placeholders)
- Key decision boundary in progress:
  - Keep desktop-only operations (SSH/NAS/proxy/deploy/update) explicit and platform-separated.
- Baseline: app currently defaults to Control Agent `http://192.168.1.108:8044` and Daemon `http://192.168.1.108:8000`.

