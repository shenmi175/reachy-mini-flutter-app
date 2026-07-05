# Architecture

## High-level architecture

This app uses a service-driven Flutter architecture:

- **UI shell** (`lib/src/app/`) hosts route state and dispatches user intent.
- **Feature controllers** (`lib/src/features/`) adapt service results into page state.
- **Core services** (`lib/src/services/`) provide HTTP, websocket, commands, monitoring, storage, and media/session handling.
- **Domain models and utilities** (`lib/src/core/`, `lib/src/shared/`) provide normalization, logging, theme, and common result/error handling.

```mermaid
flowchart TD
    User[User UI Interaction] --> AppShell[AppShell / Shell Widgets]
    AppShell --> Controllers[Feature Controllers]
    Controllers --> Services[HTTP/WS/Command/Storage Services]
    Services --> Endpoints[Control Agent + Daemon + Testbench]
    Services --> Logs[(EventLogController)]
    Logs --> AppShell
```

## startup flow

1. `main.dart` initializes Flutter binding and Windows window manager.
2. `ReachyMiniApp` builds Material app and creates:
   - `ConfigRepository`
   - `ReachyHttpClient` instances (scoped by domain)
   - `ReachyCommandClient`
   - controllers and websocket transport.
3. On init:
   - config is loaded from storage (fallback to defaults).
   - overview live/initial polling starts.
   - websocket monitor starts.
   - machine log polling starts.
4. Route changes trigger focused controller activity (for example: trends/trend polling).

## Core architectural components

- **`app_shell.dart`**: layout + command dispatch + route host.
- **`route_registry.dart`**: route definitions grouped by `monitor/control/resources/system`.
- **`OverviewController`**: snapshot orchestration and safety recovery state.
- **`LiveMonitoringController`**: websocket-driven updates with fallback logic.
- **`SnapshotCollector`**: control-agent polling and normalization boundary.
- **`ReachyCommandClient`**: uniform command envelope to `/api/v2/commands`.
- **`ReachyHttpClient`**: timeout, parsing, request metadata, and transport error handling.

## Architecture constraints

- Keep widget layer request-light; all side effects should remain in services/controllers.
- WebRTC media path is isolated from monitoring payload polling.
- Mutating actions are explicit user actions; no auto-fire commands.
- Config is user- and persisted-value-based; network defaults can be changed only through config UI/path.

