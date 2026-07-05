# Module: App

## Responsibility

- Own app lifecycle, global state ownership, controller initialization, and shell wiring.

## Key files

- `lib/src/app/reachy_mini_app.dart`
- `lib/src/app/app_shell.dart`
- `lib/src/app/route_registry.dart`

## Responsibilities

- Start and dispose controllers/services with ownership of HTTP clients and sockets.
- Load configuration and trigger startup background loops.
- Expose centralized app state (theme/language/route/config/logs).
- Route selection and route-specific controller activation (`trends` + `nas` refresh).
- Dispatch command requests to command controller and show status feedback.

## Important collaborators

- `OverviewController`, `LiveMonitoringController`, `MachineLogController`, `CommandController`.
- `MediaController`, `NasController`, `TrendsController`.
- `ConfigRepository`, `ReachyHttpClient`, `ReachyCommandClient`.

## Notes

- App currently uses shared event log (`EventLogController`) to avoid per-widget duplicate log stores.
- Health/recovery state is surfaced in shell-level components.

