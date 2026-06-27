# Reachy Mini Flutter Migration Guide

## Purpose

This file is the global source of truth for migrating the old desktop control app to Flutter.
Read this file before every migration task, then read `docs/migration-roadmap.md` and
`docs/migration-feature-inventory.md`.

Source app:

- `F:\project\reachu-mini-app\desktop-control`
- React + Vite + Tauri Windows desktop control app.

Target app:

- `E:\develop\reachy_mini_flutter`
- Flutter app targeting Windows first. Android and iOS are deferred until the Windows app is stable.

Embedded Control Agent:

- `E:\develop\reachy_mini_flutter\agent\reachy-control-agent`
- This is the current maintenance copy for Agent fixes used by the Flutter migration.
- `F:\project\reachu-mini-app\reachy-control-agent` is historical/upstream reference unless a task explicitly asks to compare against it.

## Product Goal

Build one maintainable Flutter control surface for Reachy Mini on Windows first. Keep the codebase
structured so Android and iOS can be considered later, but do not optimize current phases around
mobile delivery.

The first useful milestone is not feature parity. The first milestone is a Windows Flutter MVP that
can connect to the Reachy Control Agent, show live health/monitoring data, expose visible safety
controls, and run the primary command path. After that MVP, every route must move through the
feature inventory before it can be called migrated; avoid ending with navigable placeholders or
MVP-only pages.

## Confirmed Scope

- Windows is the only active target for now.
- Android and iOS must not drive implementation decisions until the Windows app is close to complete.
- SSH, NAS, proxy, and Control Agent deployment are desktop-only by default.
- Current real Reachy Mini integration target: `192.168.1.108`.
- Reachy service URLs for current integration:
  - Control Agent: `http://192.168.1.108:8044`
  - Daemon REST: `http://192.168.1.108:8000`
  - Testbench: `http://192.168.1.108:8042`
- Dedicated SSH key discovered for Reachy access: `C:\Users\99299\.ssh\reachy_mini_ed25519`.
- App name, icon, bundle identifiers, and signing can use temporary values until release hardening.

## Current Implementation State

- Phase 1, Phase 2, Phase 3, Phase 4, Phase 4.5, Phase 5, and Phase 5.5 are complete for the current Windows scope.
- The Control Agent source is now embedded under `agent/reachy-control-agent` for independent maintenance with the Flutter workspace.
- Runtime dependencies currently added by migration work: `window_manager`, `http`, and `shared_preferences`.
- The app shell owns root state for active route, sidebar, theme, language, config loading, overview controller, live monitoring controller, command controller, and event log.
- `core/*` owns config, result, and event log types; `services/*` owns endpoint metadata, URL building, HTTP, command client models, WebSocket transport, storage, the retained read-only probe service, snapshot collection, live event parsing, runtime-mode inference, and telemetry normalization.
- Phase 4 monitoring source of truth is split by responsibility:
  - `LiveMonitoringController` auto-connects to Control Agent `/ws/v2/live`, selects read-only topics by route, reconnects on close/error, and exposes trend/motor telemetry.
  - `OverviewController` remains the dashboard state owner; live snapshots are merged into it, and snapshot polling switches to 30 second reconcile mode while WebSocket is live.
  - If WebSocket is unavailable, the app remains usable and falls back to normal `/api/v2/snapshot` polling.
- Phase 5.5 unified connection status through `ConnectionSummary`; Top bar, Sidebar, Overview, Diagnostics, and Motors must consume the same summary instead of composing separate "Live/API/offline" labels.
- Phase 5.5 expanded `AppCopy` into feature copy groups: `StatusCopy`, `MonitoringCopy`, `DiagnosticsCopy`, and `ControlCopy`. New visible UI copy must be added there for both Chinese and English.
- Trends is no longer a single MVP panel: it has System overview, Disk & NAS, Network & WiFi, and Processes tabs, backed by extended telemetry normalization and no-dependency `CustomPaint` charts. If charts show no data, first check whether `normalizeSystemMetricsV2` recognizes the real Agent `system` payload shape and whether `LiveMonitoringController` is appending trend history.
- Diagnostics is no longer a placeholder: it has Status, Interfaces, Raw data, and Logs tabs with endpoint checklist rows, raw payload inspection, event stats, level filter, search, copy, export, and clear.
- Motors has source-parity telemetry fields for present/target position, temperature, voltage, mode, compliant/stiff display, plus Phase 5 motor mode controls.
- Phase 5 command source of truth is `CommandController` plus `HttpReachyCommandClient`, which posts only to Control Agent `/api/v2/commands`.
- Phase 5 implemented the safety MVP only: Stop all, daemon reconnect, deep standby, resume, and motor mode commands. Move playback, App manager, SSH, NAS, proxy, Agent deployment UI, WebRTC, daemon WebRTC socket, and video stream remain unimplemented in Flutter.
- Commands that can change robot state require explicit user action in the UI; real-device command smoke checks must still get just-in-time user confirmation before execution.
- 2026-06-27 real-device command smoke was explicitly authorized and completed through Control Agent `/api/v2/commands`: Stop all, Reconnect daemon, Deep standby, Resume, motors.disable, motors.gravity_compensation, and motors.enable all returned HTTP 200 in the Agent journal. Final readback: mode `active`, daemon `running`, motor mode `enabled`, health degraded only because Testbench `:8042` is unreachable.
- Flutter connection summaries must treat `OverviewPollingStatus.error` as degraded/partial API, not offline. Only `OverviewPollingStatus.offline` should produce `API offline`. Optional Testbench failure must not override daemon-active runtime state.
- Runtime inference must treat daemon `state: running` as active even when a nested `running: false` flag is present, because the flag can mean no active app/move or backend-ready false, not deep standby.
- New visible UI copy must be localized for both Chinese and English in the same change; technical command IDs and endpoint paths can remain untranslated.
- `docs/migration-feature-inventory.md` is the route-level parity checklist. A route that only has a placeholder, generic empty panel, or MVP slice must stay marked `Placeholder`, `MVP`, or `Partial`; do not mark it `Migrated`.
- Phase 4.5 added and deployed `reachy-control-agent` resilience fixes before command migration:
  - Deployment target was `pollen@192.168.1.108` using `C:\Users\99299\.ssh\reachy_mini_ed25519`.
  - Agent `/api/v2/health` stays lightweight and reports `ok: true` with `degraded/issues` instead of failing the route when optional or testbench systems are unavailable.
  - Agent `/api/v2/snapshot` uses per-collector isolation with timeout, error capture, latency, and optional/critical diagnostics; optional collector failures no longer force global offline.
  - Agent live `/ws/v2/live` keeps topic-level error handling; `robot` and `system` live frames were smoke-tested after deployment.
  - System disk metrics no longer actively probe unmounted `/mnt/reachy-media` or configured NAS paths, avoiding autofs hangs from the default `system` live topic.
  - Device smoke after deployment returned HTTP 200 for health/snapshot and live frames for `robot` and `system`.
  - Residual device state: `mnt-reachy\x2dmedia.mount` remains failed because the NAS/media mount is unavailable, but `mnt-reachy\x2dmedia.automount` is waiting and no mount job is running; Agent PID is in normal `Ssl/do_epoll_wait` state.
  - Health is currently degraded because Testbench `:8042` connection attempts fail; daemon core on `:8000` is reachable.
- Feature UI should consume root summaries or feature controllers; it must not instantiate HTTP, timers, or storage clients directly.

## Migration Principles

- Prefer fast, broad migration over perfect parity during early phases.
- Do not spend a phase refining one screen indefinitely. Hit the phase exit criteria and move on.
- Keep Stop / safety controls visible whenever control actions exist.
- Default to read-only monitoring until a user explicitly triggers control or maintenance actions.
- Camera and WebRTC traffic must be explicit user actions, not automatic background traffic.
- Keep LAN/VPN safety assumptions intact. Do not expose `8000`, `8042`, `8044`, or `8443` publicly.
- Do not store secrets, daemon credentials, cloud tokens, SSH private key contents, or proxy credentials in code.
- Preserve the original app's Chinese/English product copy where practical.
- Update docs in the same change when migration scope, module boundaries, or phase status changes.

## Testing Policy During Migration

The project is optimizing for migration speed.

- Do not run full tests after every small change.
- For normal implementation steps, prefer compile-level checks only when they are cheap.
- At the end of each phase, run the phase validation listed in `docs/migration-roadmap.md`.
- Before a release candidate, run full Flutter analysis, unit/widget tests, Windows build, and manual smoke checks.
- If a change touches safety actions, command payloads, URL building, WebSocket lifecycle, or platform bridges, add focused tests in that phase instead of waiting until the end.

## Target Module Layout

Use this structure as the default migration target:

```text
lib/
  main.dart
  src/
    app/              # app bootstrap, routing, app shell, top-level providers
    core/             # constants, config, result types, logging, errors
    services/         # external effects and platform integration
      http/
      websocket/
      webrtc/
      storage/
      discovery/
      platform/
      ssh/
      updates/
    features/         # feature-owned state, models, and UI
      overview/
      monitoring/
      control/
      moves/
      media/
      files/
      apps/
      nas/
      settings/
      diagnostics/
    shared/           # reusable widgets, formatting, i18n, status primitives
```

Rules:

- `main.dart` stays thin.
- Feature UI must not call platform APIs directly.
- Feature controllers call `services/*`.
- `services/*` owns HTTP, WebSocket, WebRTC, local platform bridges, SSH, updater, and storage.
- Command-capable UI must route through feature controllers such as `CommandController`; it must not instantiate HTTP clients or post command payloads directly.
- Shared widgets must be domain-neutral.
- Do not recreate the old React component tree one-to-one when Flutter layout needs a clearer Windows-native shape.

## Platform Boundary

Classify every migrated capability:

- `windows_core`: required for the current Windows migration.
- `desktop_only`: Windows features such as local SSH process execution, NAS setup over SSH, Windows proxy discovery, updater artifacts, local downloads, and bundled agent deployment.
- `future_mobile`: potentially useful later on Android/iOS, but not part of current implementation.
- `deferred`: not part of the current phase.

Desktop-only code must live behind `services/platform` or a feature-specific service wrapper. Do not leak Windows assumptions into feature widgets.

## Migration Reading Order

For each new migration task:

1. Read `AGENTIC.md`.
2. Read `docs/migration-roadmap.md`.
3. Read `docs/migration-feature-inventory.md`.
4. Read the matching source feature under `F:\project\reachu-mini-app\desktop-control\src`.
5. Read the matching source service boundary under `src/services`.
6. For Agent-side work, read `agent/reachy-control-agent` as the active source and use the old Agent path only as reference.
7. Implement the smallest phase-aligned Flutter or Agent slice.
8. Update `docs/migration-roadmap.md` and `docs/migration-feature-inventory.md` status notes if scope or decisions changed.

## Source Feature Map

Route-level migration details are tracked in `docs/migration-feature-inventory.md`; use that file
as the checklist for source tabs, panels, controls, and deferred gaps.

Current source routes:

- Monitor: `overview`, `trends`, `diagnostics`
- Control: `motors`, `moves`, `media`
- Resources: `files`, `apps`, `nas`
- System: `settings`

Important source service boundaries:

- `src/services/http` for endpoint URLs, request wrappers, and response parsing.
- `src/services/websocket` for live topic socket lifecycle.
- `src/services/daemon-webrtc` and `src/services/webrtc` for product video.
- `src/services/ssh` for Reachy SSH actions and marker validation.
- `src/services/discovery` for host and Windows proxy discovery.
- `src-tauri/src/main.rs` for Windows-native bridge behavior.

Embedded Agent boundary:

- `agent/reachy-control-agent/reachy_control_agent` owns device-side Agent routes, snapshot composition, health checks, live topics, and deployment-side Python services.
- Keep Agent fixes independently testable with `python -m compileall reachy_control_agent` and `python -m unittest discover -s tests -p "test*.py"` from `agent/reachy-control-agent`.

## Definition Of Done

A migration phase is done when:

- The phase target surfaces are usable in Flutter.
- Every route touched by the phase has been checked against `docs/migration-feature-inventory.md`.
- Routes still showing generic placeholders remain documented as `Placeholder`, `MVP`, or `Partial`; they are not called migrated.
- Desktop-only gaps are documented instead of hidden.
- The app still keeps safety controls and private-network warnings visible where relevant.
- `docs/migration-roadmap.md` reflects the current phase status.
- `docs/migration-feature-inventory.md` reflects route-level parity status and deferred gaps.
- The phase validation has run, or the reason it was skipped is recorded in the final handoff.

## Information Needed From The User Later

Ask for user input only when it affects architecture or shipping scope:

- Confirmation before running any command that changes the real Reachy Mini state.
- Branding assets, app icon, release identity, signing certificates, and installer requirements before release hardening.
- Android/iOS priority only after the Windows app is stable.
