# Reachy Mini Flutter Migration Roadmap

## Current Baseline

Target repository: `E:\develop\reachy_mini_flutter`

The Flutter project now has a Windows-first Flutter shell, shared UI primitives, the core service
layer, Overview snapshot polling, Phase 4 live monitoring, Phase 4.5 Control Agent resilience fixes,
Phase 5 primary safety commands, Phase 5.5 monitoring/diagnostics calibration, and an embedded Agent maintenance copy under `agent/reachy-control-agent`. The source app is a React + Vite +
Tauri Windows desktop app with these major surfaces:

- Overview dashboard with health cards, 3D robot preview, quick actions, safety controls, and event log.
- Monitoring trends, motor/runtime views, diagnostics, and endpoint checks.
- Control flows for daemon reconnect, sleep/deep standby/resume, stop-all, moves, apps, and manual commands.
- Media flows for daemon WebRTC, camera catalog, media library, audio routes, and Bluetooth.
- Resource flows for remote file browsing, app manager, NAS setup, proxy setup, updates, and settings.
- Tauri bridge for HTTP, WebSocket, SSH, Windows proxy discovery, host discovery, media download, updater, and control-agent deployment.

Route-level parity is tracked in `docs/migration-feature-inventory.md`. The phase list below is
not enough by itself: do not mark a route migrated unless its inventory entry is implemented or the
remaining source behavior is explicitly deferred.

## Phase Summary

| Phase | Goal | Status |
| --- | --- | --- |
| 0 | Migration foundation and docs | Completed |
| 1 | Flutter app shell and design system baseline | Completed |
| 2 | Core services: config, HTTP, endpoints, result models | Completed |
| 3 | Overview + health polling MVP | Completed |
| 4 | Live monitoring via WebSocket + polling fallback | Completed |
| 4.5 | Control Agent resilience + partial snapshot | Completed |
| 5 | Primary control commands and safety actions | Completed |
| 6 | Media MVP: WebRTC entry, camera status, explicit video start | Pending |
| 7 | Cross-platform feature parity: remaining moves, apps, settings, and monitoring polish | Pending |
| 8 | Desktop-only bridges: SSH, NAS, proxy, discovery, downloads | Pending |
| 9 | Windows release hardening and full validation | Pending |
| 10 | Mobile adaptation for Android/iOS | Deferred |

## Confirmed Product Decisions

- Windows is the active target. Android and iOS are deferred until the Windows app is close to complete.
- SSH, NAS, proxy, and Control Agent deployment remain desktop-only by default.
- Current real Reachy Mini integration target is `192.168.1.108`.
- Current Windows integration URLs:
  - Control Agent: `http://192.168.1.108:8044`
  - Daemon REST: `http://192.168.1.108:8000`
  - Testbench: `http://192.168.1.108:8042`
- Dedicated SSH key discovered for Reachy access: `C:\Users\99299\.ssh\reachy_mini_ed25519`.
- Temporary app identity is acceptable until release hardening.
- Historical source-app defaults used `192.168.2.10`; do not use that as the new default unless the user asks.

## Route Parity Gate

Use `docs/migration-feature-inventory.md` as the route checklist before and after every feature phase.

Current route parity status:

| Route | Status | Main Remaining Work |
| --- | --- | --- |
| `overview` | Partial | 3D/pose preview, quick-action rail, status details, full source safety action set. |
| `trends` | Partial | Real-device payload QA, explicit process refresh, and raw process payload detail. |
| `diagnostics` | Partial | Active module refresh and any missing manual raw endpoint views. |
| `motors` | Partial | Real-device payload QA and parity polish for mode/compliant state. |
| `moves` | Placeholder | Catalog, filters, 3D preview, Look controls, play/stop. |
| `media` | Placeholder | Camera/WebRTC, media library, audio, Bluetooth. |
| `files` | Placeholder | Read-only remote file browser behind desktop boundary. |
| `apps` | Placeholder | App manager and sleep policy editor. |
| `nas` | Placeholder | NAS setup wizard and SSH/mount verification. |
| `settings` | Placeholder | Connection/runtime/audio/style/proxy/updates tabs. |

Completion rule:

- Phase completion can be MVP completion, but route parity completion requires the inventory gate.
- A page with only generic placeholder text must stay `Placeholder`.
- A page with one useful slice but missing source tabs/sections must stay `MVP` or `Partial`.
- The final Windows release candidate must have no accidental placeholders; any remaining gaps must be listed as deliberate known limitations.

## Phase 0: Foundation And Documentation

Goal: create migration guardrails before implementation starts.

Deliverables:

- `AGENTIC.md` as the global migration contract.
- This roadmap as the phase tracker.
- README updated to point future work to these docs.

Exit criteria:

- Future agents know the source path, target path, module layout, testing policy, and phase order.

Validation:

- Documentation review only.

## Phase 1: Flutter App Shell And Design System Baseline

Goal: replace the template app with a scalable shell that can host all migrated features.

Deliverables:

- `lib/src/app` bootstrap with routing and navigation model.
- Desktop layout with left navigation and top status actions.
- Future-ready responsive constraints, but Windows desktop layout comes first.
- Dark-first operational theme.
- Shared primitives: status pill, panel, metric card, action button, tab control, empty/error state.
- Language scaffolding for `zh` and `en`.

Do not overbuild:

- Do not migrate every page yet.
- Placeholder pages are acceptable if route names and layout are stable.

Exit criteria:

- The 10 source routes exist in Flutter as navigable pages.
- The app shell can show offline/unknown state without crashing.

Validation:

- `flutter analyze`
- Windows `flutter run` smoke check if practical.

Completion note:

- Implemented the Windows-first Flutter app shell, 10 route placeholders, dark/light theme toggle, language toggle, and shared UI primitives.
- Added `window_manager` as the only Phase 1 runtime dependency.
- No HTTP, WebSocket, SSH, NAS, proxy, Agent deployment, WebRTC, or real Reachy calls were added.
- Validation completed with `flutter pub get`, `flutter analyze`, and `flutter test`.
- After the local Visual Studio toolchain was reconfigured, `flutter run -d windows` completed a Windows smoke check successfully.
- A collapsed-sidebar overflow found during the Windows smoke check was fixed before Phase 2 started.
- Dependency resolution required the Flutter China mirror because Dart pub DNS lookup for `pub.dev` failed in this environment.

## Phase 2: Core Services

Goal: build the data layer needed by all later phases.

Deliverables:

- App config model with default Reachy URLs:
  - Control Agent: `http://192.168.1.108:8044`
  - Daemon REST: `http://192.168.1.108:8000`
  - Testbench: `http://192.168.1.108:8042`
- Endpoint catalog ported from source `src/services/endpoints`.
- HTTP client with timeout, JSON/text parsing, latency, status, and error mapping.
- URL builders for agent, daemon, testbench, WebSocket, and resources.
- Storage service for non-sensitive settings.
- Basic event log model.

Do not overbuild:

- No SSH, WebRTC, or platform channels in this phase unless needed to unblock HTTP.

Exit criteria:

- A feature can request endpoint data through services without knowing platform details.

Validation:

- Focused unit tests for URL builders and response parsing.
- `flutter analyze`.

Completion note:

- Added `http` and `shared_preferences` as the only Phase 2 runtime dependencies.
- Added `AppConfig` defaults for the confirmed `192.168.1.108` Agent, Daemon, and Testbench URLs.
- Ported the Agent, Daemon, and Testbench read endpoint catalog from the source app with stable Dart endpoint types.
- Added `ApiResult<T>`, URL builders, `ReachyHttpClient`, `ConfigRepository`, `SharedPreferencesConfigRepository`, `ReachyProbeService`, and a bounded in-memory event log model.
- Root app initialization now asynchronously loads non-sensitive local config and starts one read-only startup probe for Agent health, Daemon status, and Testbench connection.
- Refresh now triggers a manual read-only probe; no control command, SSH, NAS, proxy, Agent deployment, WebSocket, WebRTC, or polling loop was added.
- UI only consumes root-level probe summaries and event entries; feature widgets do not call HTTP or storage directly.
- Validation completed with `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter run -d windows`.

## Phase 3: Overview + Health Polling MVP

Goal: get the first useful Windows Flutter dashboard online.

Deliverables:

- Overview page with Agent, Daemon, Media, and Safety status cards.
- Snapshot/health polling against Control Agent.
- Offline and timeout states.
- Visible private-network warning.
- Visible Stop placeholder or disabled action until command service exists.
- Basic event log display.

Do not overbuild:

- 3D robot preview can be a static or simplified placeholder.
- Trend charts can wait until Phase 4.

Exit criteria:

- With a reachable Control Agent, the dashboard shows live health/snapshot data.
- Without a reachable agent, the dashboard shows clear offline state.

Validation:

- Manual smoke check with offline state.
- Manual smoke check with real Reachy if available.

Completion note:

- Added `MonitoringSnapshot`, `PollBucket`, `SnapshotCollector`, `AgentSnapshotView`, `OverviewSummaryItem`, `OverviewState`, `OverviewController`, `summarizeOverview`, and `normalizeAgentSnapshot`.
- Added a real Overview page driven by `OverviewController` instead of the Phase 2 probe summary placeholder.
- Startup and Refresh now use read-only Control Agent `/api/v2/snapshot` collection and summary adaptation for Agent, Daemon, Media, and Safety cards.
- Added periodic polling using `config.corePollIntervalMs`, in-flight refresh protection, late-response disposal guards, and event log entries for failures/recovery/manual refresh.
- Kept LAN/VPN warning and disabled Stop action visible; no command service, SSH, NAS, proxy, Agent deployment, WebSocket, WebRTC, or control action was added.
- No new runtime dependency was added in Phase 3.
- Validation completed with `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter run -d windows`.

## Phase 4: Live Monitoring

Goal: add live runtime data without blocking on every diagnostics page.

Deliverables:

- WebSocket service for `/ws/v2/live`.
- Topic subscription model.
- Snapshot polling fallback.
- Trends page with simple CPU/RAM/disk/latency/head pose/motor samples.
- Motor/runtime page with primary live data.

Do not overbuild:

- Keep charts simple.
- Do not port every source visualization detail before live data is stable.

Exit criteria:

- Live connection opens, receives data, recovers to polling on close/error.

Validation:

- Manual live smoke check.
- Focused lifecycle tests for WebSocket state if feasible.

Completion note:

- Added `services/websocket` with an injectable `AppWebSocketTransport` and Windows `dart:io WebSocket` implementation.
- Added `LiveTopic`, `LiveEventEnvelope`, `LiveConnectionStatus`, `LiveConnectionState`, `LiveMonitoringState`, `LiveMonitoringController`, `topicsForRoute`, `parseLiveEventEnvelope`, and `mergeLiveSnapshot`.
- Added tolerant telemetry adapters: `SystemMetrics`, `TrendPoint`, `MotorRow`, `snapshotToTrendPoint`, `normalizeSystemMetrics`, and `normalizeMotorRows`.
- Root app now owns `LiveMonitoringController` beside `OverviewController`; live frames merge into the Overview snapshot state.
- WebSocket live mode switches Overview polling to a 30 second reconcile cadence; close/error restores configured snapshot polling fallback.
- Live status is only shown after a valid telemetry frame is received; a socket open without frames remains in connecting/waiting or polling fallback state to avoid false online flicker.
- Trends and Motors routes now show usable read-only live/fallback telemetry pages. The other routes remain phase placeholders.
- Trends uses a no-dependency `CustomPaint` chart for CPU, memory, and disk samples, plus compact recent sample rows.
- Scope note after source comparison: Flutter Phase 4 intentionally migrated only the Trends MVP. Phase 5.5 later added the four source tabs, charts, disk/network tables, and read-only process explorer. Remaining Trends work is payload QA, explicit process refresh, raw process payload detail, and NAS/media interpretation tied to Phase 8 desktop-only NAS/SSH bridge work.
- Follow-up fix after device testing: top/sidebar status now reports a composite API/live state instead of showing WebSocket live independently from snapshot health, Overview shows separate `Agent API` and `Live stream` pills, and live telemetry is marked stale if no frame arrives for 12 seconds.
- Follow-up fix after real Agent payload inspection: Trends visualization was already migrated, but the telemetry adapter did not parse nested Reachy Agent `system.cpu.percent`, `system.memory.percent`, and `system.disks[].percent` payloads; `normalizeSystemMetrics` now accepts those shapes so live samples can enter chart history.
- Phase 4 adds no runtime dependency; it uses `dart:io WebSocket`.
- Phase 4 does not touch `/ws/v2/daemon-webrtc`, WebRTC media, command services, SSH, NAS, proxy, Agent deployment, or any control action.
- Validation completed with `flutter pub get` using the Flutter China mirror after pub.dev socket failure, `flutter analyze`, `flutter test`, and `flutter run -d windows`.
- Windows smoke check built and launched `build\windows\x64\runner\Debug\reachy_mini_flutter.exe`; the non-TTY debug session was then terminated by PID cleanup after the VM Service became available.

## Phase 4.5: Control Agent Resilience + Partial Snapshot

Goal: fix the device-side monitoring reliability blocker before adding commands.

Deliverables:

- Harden `reachy-control-agent` so optional subsystems cannot make `/api/v2/health`, `/api/v2/snapshot`, or `/ws/v2/live` unusable.
- Keep daemon REST `/api/daemon/status` as the core health source and treat Testbench, NAS/media mount, Bluetooth, audio, camera catalog, moves catalog, apps, volume, process details, and diagnostics as optional/degraded where appropriate.
- Return HTTP 200 from `/api/v2/snapshot` with partial data and per-collector diagnostics when optional collectors fail or time out.
- Keep `/api/v2/health` lightweight; it must not call Bluetooth, audio, NAS, or media library collectors.
- Prevent default live `system` telemetry from triggering `/mnt/reachy-media` autofs by only probing already-mounted disk paths.
- Deploy the fixed Agent to `pollen@192.168.1.108` with `C:\Users\99299\.ssh\reachy_mini_ed25519`.

Completion note:

- Added Agent `CollectorResult` and `safe_collect(...)` with per-collector timeout, latency, optional/critical classification, error capture, and diagnostics.
- Changed snapshot collection from sequential awaits to concurrent isolated collector waits.
- Added `diagnostics.collectors` so optional failures are visible without forcing global Agent offline.
- Changed health probing to run daemon/testbench probes independently and return `degraded/issues[]` instead of route failure.
- Added `SNAPSHOT_COLLECTOR_TIMEOUT_SECONDS` for bounded snapshot collection.
- Hardened system disk metrics so unmounted `/mnt/reachy-media` and configured NAS/media roots are skipped unless already listed by `psutil.disk_partitions()`, avoiding autofs hangs from live `system` topic.
- Deployed a clean temporary package based on Agent HEAD plus Phase 4.5 files, intentionally excluding unrelated dirty command-control worktree changes.
- Copied the same clean Agent baseline plus Phase 4.5 monitoring resilience files into `agent/reachy-control-agent` so future Agent fixes are maintained inside this Flutter workspace instead of the old mixed worktree.
- Deployment restarted `reachy-control-agent.service`; stale `mnt-reachy\x2dmedia.mount` jobs were cancelled/lazy-unmounted as recovery steps. No robot motion or control commands were sent.
- Device smoke checks passed:
  - `curl http://127.0.0.1:8044/api/v2/health`
  - `curl http://127.0.0.1:8044/api/v2/snapshot`
  - Windows curl to `http://192.168.1.108:8044/api/v2/health`
  - Windows curl to `http://192.168.1.108:8044/api/v2/snapshot`
  - WebSocket `ws://192.168.1.108:8044/ws/v2/live?topics=robot,system`
- Post-deploy service state: Agent PID `140175` was `Ssl` in `do_epoll_wait`, no systemd jobs were running, `mnt-reachy\x2dmedia.automount` was waiting, and `mnt-reachy\x2dmedia.mount` remained failed because the media/NAS mount was unavailable.
- Health is currently degraded only because Testbench `:8042` connection attempts fail; daemon core `:8000` is reachable.
- Validation completed with Agent `python -m compileall reachy_control_agent`, targeted Agent unit tests, Agent full unittest discovery from the clean deployment package (`313` tests), Flutter `flutter analyze`, and Flutter `flutter test`.

## Phase 5: Primary Control And Safety

Goal: migrate the core command path.

Deliverables:

- Command service for `/api/v2/commands`.
- Stop-all, daemon reconnect, sleep policy, deep standby, resume.
- Busy/error/success feedback.
- Safety action visibility from dashboard/control surfaces.
- Command payload builders ported from source command model.

Do not overbuild:

- Maintenance-grade motor tests can remain deferred or gated.

Exit criteria:

- Primary commands can be sent through the Control Agent.
- Stop-all is visible and not buried.

Validation:

- Focused tests for command payload builders.
- Manual command smoke check with real Reachy only when safe.

Completion note:

- Added the Flutter command service boundary for Control Agent `POST /api/v2/commands`.
- Added `ReachyCommandId`, `ReachyCommandRequest`, `ReachyCommandResult`, `SleepPolicyParams`, `ReachyCommandClient`, `HttpReachyCommandClient`, `CommandExecutionStatus`, `CommandState`, `CommandController`, `RuntimeMode`, command builders, runtime inference, and command result adaptation.
- Extended non-sensitive `AppConfig` defaults for sleep policy and resume volume: stop current app, stop Testbench, stop `reachy_mini_testbench`, no process patterns, and resume output volume `60`.
- Root app now owns `CommandController`; Overview and Motors consume command state and callback props instead of calling HTTP directly.
- Overview safety controls now expose Stop all, Reconnect daemon, Deep standby, Resume, Enable motors, Gravity compensation, and Disable motors.
- Motors page now has motor mode controls while keeping the live/fallback motor table.
- Deep standby, Resume, Enable motors, and Gravity compensation require an in-app confirmation dialog; Stop all remains direct for safety.
- Runtime inference gates controls so deep standby keeps only Resume, Reconnect daemon, and Stop all available.
- Phase 5 adds no runtime dependency and does not implement move playback, App manager, Agent restart, SSH, NAS, proxy, Agent deployment, WebRTC, daemon WebRTC, or media control.
- Validation completed with `flutter analyze`, `flutter test`, and `flutter run -d windows`.
- Real Reachy command smoke is intentionally not automatic; it still requires explicit just-in-time user confirmation before sending Stop all, Reconnect daemon, Deep standby, Resume, or motor mode commands.
- 2026-06-27 after explicit user authorization, real Reachy smoke was executed through Control Agent `POST /api/v2/commands`: `safety.stop_all`, `daemon.start`, `robot.deep_standby`, `robot.resume`, `motors.disable`, `motors.gravity_compensation`, and `motors.enable`. Agent journal showed HTTP 200 for all seven POSTs.
- Final smoke readback returned health/snapshot HTTP 200 with mode `active`, daemon state `running`, robot state `running`, motor mode `enabled`, and health `degraded` only because Testbench `:8042` remains unreachable.
- Follow-up UI fix: top/sidebar connection state now distinguishes API degraded from API offline, runtime inference treats daemon `state: running` as active even when `running: false`, and Overview/Trends/Motors/Phase 5 command controls have Chinese/English display copy instead of mixed English-only labels.

## Phase 5.5: Phase 1-5 Catch-up + Migration Calibration

Goal: correct MVP/placeholder drift from the first five phases before moving into Media/WebRTC and desktop-only migration.

Completion note:

- Added `ConnectionSummary`, `ConnectionOverallStatus`, `ConnectionSourceSummary`, and `buildConnectionSummary(...)`.
- Top bar, Sidebar, Overview, Diagnostics, and Motors now consume one unified connection summary; Live online, Agent API degraded/offline, fallback polling, runtime state, and command feedback are no longer merged into contradictory labels.
- Extended `AppCopy` with `StatusCopy`, `MonitoringCopy`, `DiagnosticsCopy`, and `ControlCopy`; the touched Overview, Trends, Diagnostics, Motors, and control surfaces now have Chinese/English copy groups instead of scattered labels.
- Expanded telemetry interfaces with `SystemMetricsV2`, `CpuCoreMetric`, `MemoryMetric`, `DiskMetric`, `NetworkMetric`, `ProcessRow`, `PoseSummary`, extended `TrendPoint`, `normalizeSystemMetricsV2`, `normalizeProcessRows`, `normalizeDiskMetrics`, `normalizeNetworkMetrics`, and `extractPose`.
- Replaced the Trends MVP with four tabs: System overview, Disk & NAS, Network & WiFi, and Processes. Charts still use no-dependency `CustomPaint`; process view is read-only and includes KPIs, search, sort, table, and detail.
- Added real Diagnostics tabs: Status, Interfaces, Raw data, and Logs. Logs support stats, level filter, search, copy, export to `%LOCALAPPDATA%\ReachyMiniControl\logs\`, and clear.
- Overview now shows runtime/pose/latency/degraded detail instead of the old Phase 1-3 placeholder panel.
- Motors table now includes present/target, temperature, voltage, mode, and compliant/stiff display while keeping Phase 5 motor mode controls.
- Phase 5.5 adds no runtime dependency and does not implement Media, Moves, Files, Apps, NAS, full Settings, WebRTC, SSH, proxy, or Agent deployment.
- Validation completed with `flutter analyze` and `flutter test` (83 tests). `flutter run -d windows` remains the final smoke check for the phase handoff.

## Phase 6: Media MVP

Goal: migrate the Media route's safe camera/video entry and read-only media status while preserving explicit user control.

Deliverables:

- Media page route must stop being a generic placeholder.
- Media tabs from source: Camera, Media Library, Audio, Bluetooth.
- Camera tab:
  - daemon media status and camera specs;
  - camera source list;
  - explicit Start/Stop live video controls;
  - daemon WebRTC signalling path through Control Agent `/ws/v2/daemon-webrtc`;
  - video lifecycle cleanup on stop, route change, and app close;
  - capture-still entry only when live video is active and media is available.
- Media Library tab:
  - read library/catalog status and render real item/list/detail empty states;
  - capture integration can be present, but local download/export may wait for Phase 8.
- Audio tab:
  - read audio route/backend/playback/mixer status;
  - output/microphone volume display where available;
  - repair/test actions remain explicit and can be deferred if they need desktop command safety.
- Bluetooth tab:
  - read controller, pairing, connected devices, available devices, and Bluetooth/audio compatibility status;
  - pairing/connect/disconnect actions can be staged after read-only status.
- Event log feedback for every media lifecycle action.

Do not overbuild:

- Do not start video traffic automatically.
- Media library downloads can wait for Phase 8 if they need platform file APIs.
- Advanced Bluetooth repair flows can wait.
- Do not implement move playback, file browsing, NAS, proxy, or Agent deployment in this phase.

Exit criteria:

- App does not start video traffic automatically.
- User can manually start and stop video where platform support exists.
- Camera, library, audio, and Bluetooth tabs render real migrated states or explicit deferred notices.
- `docs/migration-feature-inventory.md` is updated with Media route status.

Validation:

- Manual media smoke check.
- Verify video lifecycle cleanup on route change or stop.

## Phase 7: Cross-Platform Feature Parity

Goal: replace remaining placeholder routes that do not require desktop-native bridges, and finish monitoring parity that is independent of SSH/platform APIs.

Deliverables:

- Trends parity follow-up:
  - Phase 5.5 already implemented the four source tabs, charts, disk/network tables, and read-only process explorer;
  - remaining follow-up is real-device payload QA, explicit process refresh, and raw process payload detail if needed.
- Diagnostics route:
  - Phase 5.5 already implemented the four source tabs, endpoint checklist, raw selector, media raw cards, and log tooling;
  - remaining follow-up is active Control Agent modules refresh if `agent.modules` is not present in snapshot data.
- Moves route:
  - move catalog summary, unavailable states, search and filters;
  - move cards/details with duration, preview/audio availability, dataset, tags;
  - Play selected move and Stop move through Control Agent command path with explicit safety gating;
  - Look control panel status and safe Look commands;
  - 3D move preview can be staged, but the selected-move/detail area must not be a generic placeholder.
- Apps route:
  - current app and installed apps;
  - start/stop/restart app actions where Agent supports them;
  - sleep policy editor: stop current app, stop Testbench, selected app list, process patterns;
  - test sleep policy action.
- Settings route basic tabs:
  - Connection, Runtime, Audio, Style;
  - persist non-sensitive settings already supported by `AppConfig`;
  - proxy and updates tabs can show desktop-only handoff if Phase 8 has not implemented them yet.
- Overview parity follow-up:
  - quick-action rail;
  - status detail drilldowns/detail overlay;
  - important log panel route jump;
  - remaining source safety actions either implemented or explicitly deferred.
- Motors parity polish:
  - real-device payload QA;
  - compliant/stiff/mode label parity;
  - clear empty/degraded states.

Do not overbuild:

- Rich 3D move preview can follow after list/play/stop works.
- Keep process and file views read-only.
- Do not implement desktop-only SSH/NAS/proxy/deploy/download bridges in Phase 7 unless needed behind a temporary explicit stub.

Exit criteria:

- No route except desktop-only Files/NAS/Proxy/Updates is still a generic placeholder.
- Trends, Diagnostics, Moves, Apps, and basic Settings have meaningful migrated content.
- Source tabs/sections completed or deferred are recorded in `docs/migration-feature-inventory.md`.

Validation:

- Manual route smoke check.
- Focused tests for adapters that normalize source payloads.

## Phase 8: Desktop-Only Bridges

Goal: recover Windows desktop feature parity for local-native capabilities.

Deliverables:

- Platform boundary under `services/platform`.
- Windows host discovery.
- Windows proxy discovery.
- Reachy SSH action service and marker validation.
- Files route:
  - read-only remote browser with allowlisted paths;
  - path input, shortcuts, parent/open/refresh, directory row navigation;
  - block credential and SSH key paths.
- NAS route:
  - setup wizard for Reachy SSH, NAS config, credentials, mount, verification;
  - NAS probes/status rows;
  - generated commands and last SSH action raw output;
  - configured setup summary and re-check/edit flow.
- Proxy route/settings:
  - Windows proxy discovery;
  - proxy helper install/apply/remove actions;
  - clear desktop-only unavailable states when not supported.
- Updates/settings:
  - Control Agent deployment check/install;
  - signed updater or selected Windows release/update path;
  - deployment logs and safety prompts.
- Media library download to local user directory.
- Windows update/release path decision.

Implementation options:

- Dart native process wrappers for simple local commands.
- Windows platform channel for registry/proxy/file APIs.
- Reuse Rust as a sidecar only if it clearly reduces risk.

Exit criteria:

- Desktop-only features are implemented for Windows and documented as desktop-only.
- Windows parity gaps are documented.

Validation:

- Manual Windows smoke checks for each bridge.
- Safety review for shell command inputs and path allowlists.

## Phase 9: Windows Release Hardening

Goal: make the migrated Windows app shippable.

Deliverables:

- Full test pass.
- Windows build and installer/release decision.
- Temporary or final app name, icon, and Windows package identity.
- Release notes and known limitations.
- Manual QA checklist.
- Documented desktop-only capability list.

Exit criteria:

- Windows app can be built and manually smoke-tested against offline and real-Reachy states.

Validation:

- `flutter analyze`
- `flutter test`
- `flutter build windows`
- Manual smoke checks across offline, reachable-agent, and command-safe states

## Phase 10: Mobile Adaptation

Status: deferred until Windows is stable and the user reopens mobile scope.

Goal: make the same Flutter app usable on Android and iOS after the Windows app is close to complete.

Deliverables:

- Android package identity and signing path.
- iOS bundle identity and signing path.
- Mobile navigation and responsive layout polish.
- Android/iOS network permissions and local network guidance.
- Mobile-safe storage, downloads, and WebRTC lifecycle.
- Mobile capability matrix for desktop-only features.
- Platform-specific disabled states and help text.

Do not overbuild:

- Do not force Windows SSH/proxy/NAS workflows onto mobile.
- Do not start this phase until the Windows app is usable and stable.

Exit criteria:

- Android and iOS can run the app, connect to a private Reachy endpoint, monitor status, and run safe core commands.

Validation:

- `flutter build apk` or selected Android artifact
- iOS build check on macOS if iOS release is in scope
- Android device/emulator smoke check
- iOS simulator/device smoke check if available

## Capability Matrix

| Capability | Windows | Android | iOS | Notes |
| --- | --- | --- | --- | --- |
| Agent HTTP monitoring | Target | Deferred | Deferred | Windows first; service design should not block future mobile. |
| Agent WebSocket live topics | Target | Deferred | Deferred | Needs lifecycle cleanup. |
| Stop-all / core commands | Target | Deferred | Deferred | Keep visible and explicit. |
| Daemon WebRTC video | Target | Deferred | Deferred | Explicit start only. |
| Local SSH process | Target | Not planned | Not planned | Desktop-only by decision. |
| Windows proxy discovery | Target | Not applicable | Not applicable | Windows platform boundary. |
| NAS setup over Reachy SSH | Target | Not planned | Not planned | Desktop-only by decision. |
| Agent deployment | Target | Not planned | Not planned | Desktop-only by decision. |
| App updater | Target | Deferred | Deferred | Store/update strategy differs by platform. |
| 3D URDF preview | Simplified first | Deferred | Deferred | Full parity deferred. |

## Current Decisions

- Windows migration comes first.
- Windows feature set should be made stable before Android/iOS work starts.
- Fast migration is preferred over per-step full testing.
- Full testing is reserved for phase ends and release hardening, with focused tests for safety-critical code.
- Desktop-only capabilities must not leak into cross-platform feature UI.
- SSH, NAS, proxy, and Control Agent deployment are desktop-only.
- Real integration target is `192.168.1.108`.

## Remaining Questions

- What final app name, icon, bundle identifiers, signing, and Windows distribution channel should be used?
- Which mobile platform should be prioritized first, after Windows is stable?

## Current Device Diagnostics

Observed and updated against `192.168.1.108` on June 26, 2026:

- Before Phase 4.5, port `8044` was reachable from Windows, but `/api/v2/health` and `/api/v2/snapshot` timed out from both Windows and local curl on Reachy.
- SSH works as `pollen@192.168.1.108` using `C:\Users\99299\.ssh\reachy_mini_ed25519`.
- Before Phase 4.5, `reachy-control-agent.service` was active but the Python process entered `D` state with wait channel `autofs_wait`.
- Root causes observed:
  - Snapshot could block or fail on optional Bluetooth/audio/media/testbench collectors.
  - Live/system telemetry could trigger `/mnt/reachy-media` automount through disk metrics.
  - `/mnt/reachy-media` is managed by `mnt-reachy\x2dmedia.automount`; `mnt-reachy\x2dmedia.mount` can fail when the NAS/media target is unavailable.
- After Phase 4.5 deployment, Agent health/snapshot return HTTP 200 and WebSocket `robot/system` live frames arrive.
- Current residual device issue: Testbench `:8042` is unreachable, so health reports `degraded: true`; NAS/media mount remains failed but no longer blocks monitoring.
- Daemon service is active; earlier logs reported `left_antenna` overload errors plus intermittent motor communication warnings. Treat motor/daemon health as operationally degraded until command-phase safety checks are performed.
