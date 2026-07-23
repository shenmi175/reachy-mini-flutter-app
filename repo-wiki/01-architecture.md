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
    Controllers --> Services[Edge API + LiveKit client]
    Services --> Edge[Windows Edge Gateway]
    Edge --> Agent[Control Agent]
    Edge --> Daemon[Official daemon]
    Edge --> LiveKit[LiveKit SFU]
    Services --> Logs[(EventLogController)]
    Logs --> AppShell
```

## startup flow

1. `main.dart` initializes Flutter binding and Windows window manager.
2. `ReachyMiniApp` builds Material app and creates:
   - `ConfigRepository`
   - `ReachyHttpClient` instances scoped to the Edge API
   - `ReachyCommandClient`
   - controllers and websocket transport.
3. On init:
   - config is loaded from storage (fallback to defaults).
   - overview polling reads the Edge unified snapshot.
   - machine log polling starts.
4. Route changes trigger focused controller activity (for example: trends/trend polling).

## Core architectural components

- **`app_shell.dart`**: layout + command dispatch + route host.
- **`route_registry.dart`**: route definitions grouped by `monitor/control/resources/system`.
- **`OverviewController`**: snapshot orchestration and safety recovery state.
- **`LiveMonitoringController`**: websocket-driven updates with fallback logic.
- **`SnapshotCollector`**: Edge snapshot normalization boundary.
- **`ReachyCommandClient`**: command envelope through the Edge robot proxy.
- **`ReachyHttpClient`**: timeout, parsing, request metadata, and transport error handling.

## Architecture constraints

- Keep widget layer request-light; all side effects should remain in services/controllers.
- WebRTC media path is isolated from monitoring payload polling.
- Mutating actions are explicit user actions; no auto-fire commands.
- Config is user- and persisted-value-based; network defaults can be changed only through config UI/path.
