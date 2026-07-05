# Module: Features

## Responsibility

- Group user capabilities by feature route and route completion status.

## Route status (2026-07-04)

| Route | Domain | Status | Notes |
|---|---|---|---|
| `overview` | monitor | Partial | Core summary/status present; some advanced detail actions still pending |
| `trends` | monitor | Partial | Metrics/trend/process shells exist with remaining payload QA |
| `diagnostics` | monitor | Partial | Core tabs present; modules refresh/manual raw endpoint depth remains partially pending |
| `motors` | control | Partial | Motor table and mode controls present |
| `moves` | control | Placeholder | Route not yet migrated |
| `media` | control | Partial | Camera/WebRTC/audio/bluetooth implemented with explicit start/stop |
| `files` | resources | Placeholder | Desktop-only remote file browser deferred |
| `apps` | resources | Placeholder | App manager + sleep policy editor pending |
| `nas` | resources | Placeholder | Desktop-only NAS setup path pending |
| `settings` | system | Placeholder | Partial theming/runtime currently in shell context only |

## Feature design guidance

- Feature pages should rely on shared controllers and never directly own low-level HTTP calls.
- Placeholder pages should be explicitly marked as non-migrated until UI and backend behavior are complete.
- Offline/degraded payloads should show actionable messages rather than silently hiding sections.

