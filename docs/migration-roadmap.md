# Reachy Mini Flutter Migration Roadmap

## Current Baseline

Target repository: `E:\develop\reachy_mini_flutter`

The Flutter project now has a Windows-first Flutter shell, shared UI primitives, the core service
layer, Overview snapshot polling, Phase 4 live monitoring, Phase 4.5 Control Agent resilience fixes,
Phase 5 primary safety commands, Phase 5.5 monitoring/diagnostics calibration, Phase 6/6B media WebRTC migration, Phase 6C audio/Bluetooth control migration, Phase 6D WebRTC voice, Phase 6E/6F media architecture cleanup, and an embedded Agent maintenance copy under `agent/reachy-control-agent`. The source app is a React + Vite +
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
| 6 | Media MVP: SDK-aligned media tabs and explicit WebRTC entry | Completed |
| 6B | WebRTC runtime validation and Windows video session | Completed |
| 6C | SDK-aligned Audio/Bluetooth controls through Control Agent | Completed |
| 6D | WebRTC two-way voice controls | Partial |
| 6E | Media architecture cleanup: official daemon boundary | In progress |
| 6F | Media stability without custom daemon wheel | In progress |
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
| `media` | Partial | Official-daemon gaps for Bluetooth speaker routing, server-side PTT gate/ducking, capture still, recording, stream-quality control, media download/export, audio loopback, restore path, and remote-access policy. |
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
- Overview safety controls now expose Stop all, Reconnect daemon, Deep standby, Resume, Enable motors, and Disable motors.
- Motors page now has motor mode controls while keeping the live/fallback motor table.
- Deep standby, Resume, and Enable motors require an in-app confirmation dialog; Stop all and Disable motors remain direct for safety.
- Runtime inference gates controls so deep standby keeps only Resume, Reconnect daemon, and Stop all available.
- Phase 5 adds no runtime dependency and does not implement move playback, App manager, Agent restart, SSH, NAS, proxy, Agent deployment, WebRTC, daemon WebRTC, or media control.
- Validation completed with `flutter analyze`, `flutter test`, and `flutter run -d windows`.
- Real Reachy command smoke is intentionally not automatic; it still requires explicit just-in-time user confirmation before sending Stop all, Reconnect daemon, Deep standby, Resume, or motor mode commands.
- 2026-06-27 after explicit user authorization, real Reachy smoke was executed through Control Agent `POST /api/v2/commands`: `safety.stop_all`, `daemon.start`, `robot.deep_standby`, `robot.resume`, `motors.disable`, `motors.gravity_compensation`, and `motors.enable`. Agent journal showed HTTP 200 for all seven POSTs.
- `motors.gravity_compensation` is now retired from the Flutter UI and Agent command dispatcher because no official implementation exists behind that placeholder.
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

Completion note:

- Initialized this Flutter workspace as a Git repository, committed the Phase 5.5 baseline, and created annotated tag `migration-phase-5.5-baseline-20260627`.
- Cloned the official `pollen-robotics/reachy_mini` SDK repository to `external/reachy_mini` using local proxy `127.0.0.1:10808`; the clone remains an independent Git repository and is ignored by the Flutter repo.
- Updated `AGENTIC.md` with the official SDK/daemon reading order and daemon/SDK/Control Agent/Flutter responsibility boundary.
- Added `docs/sdk-webrtc-conflicts.md` to track source browser WebRTC versus Flutter Windows native WebRTC conflicts.
- Replaced the Media placeholder with four real tabs: Camera, Media Library, Audio, and Bluetooth.
- Camera tab now shows daemon media status, camera sources, raw media/camera payloads, and an explicit `/ws/v2/daemon-webrtc` entry. Start currently records a deferred runtime state instead of opening a fake WebRTC session because Flutter Windows has no validated native WebRTC renderer yet.
- Media Library tab can read Agent media library status/files on explicit refresh and renders list/empty/raw states. Download/export remains Phase 8.
- Audio and Bluetooth tabs render read-only route/backend/device/controller status from snapshot/live payloads. Repair, pair/connect/disconnect, and audio tests remain deferred.
- No new runtime dependency was added in Phase 6.
- Validation completed with `flutter pub get` using the Flutter China mirror after pub.dev timed out, `flutter analyze`, `flutter test` (88 tests), and `flutter run -d windows`.
- Real-device read-only media smoke was attempted on 2026-06-27. `192.168.1.108:8044` accepted TCP connections but `/api/v2/health`, `/api/v2/snapshot`, `/api/v2/media/library/status`, `/api/v2/audio/routes`, and `/api/v2/bluetooth/status` timed out with no response. Daemon `http://192.168.1.108:8000/api/daemon/status` returned HTTP 200 and `state: running`, so the blocker is current Control Agent responsiveness, not daemon reachability or Flutter build validity.

## Phase 6B: WebRTC Runtime Validation + Windows Video Session

Goal: validate a native Flutter WebRTC runtime on Windows before opening real
daemon video traffic, then port the source daemon signalling state machine.

Deliverables:

- Add `flutter_webrtc` behind a `services/webrtc` abstraction.
- Add `FlutterWebRtcRuntime` for production and `FakeWebRtcRuntime` for tests.
- Add a no-Reachy runtime probe for `RTCVideoRenderer`,
  `RTCPeerConnection`, and recv-only video transceiver creation/disposal.
- Replace the deferred Camera WebRTC entry with a real
  `DaemonWebRtcSessionController`.
- Port Control Agent `/ws/v2/daemon-webrtc` signalling:
  `welcome`, `list`, `sessionStarted`, `startSession`, `peer`, answer SDP,
  ICE forwarding, video track attach, and `endSession`.
- Guarantee cleanup on Stop, route change, and app/controller dispose before
  real video traffic is enabled.

Completion note:

- Added runtime dependency `flutter_webrtc: ^1.5.2`.
- Direct `pub.dev` remains unreachable from this environment, so Flutter
  commands were run with `PUB_HOSTED_URL=https://pub.flutter-io.cn` and
  `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`.
- Local proxy port is `127.0.0.1:10808`. For future Flutter dependency/build
  commands, prefer setting `HTTP_PROXY=http://127.0.0.1:10808` and
  `HTTPS_PROXY=http://127.0.0.1:10808` when the proxy is in HTTP mode; use
  `ALL_PROXY=socks5://127.0.0.1:10808` only if the local proxy is SOCKS-only.
- Initial Windows build failed because `flutter_webrtc` UTF-8 C++ sources
  triggered MSVC C4819 under code page 936 and `/WX`. `windows/CMakeLists.txt`
  now adds `/utf-8` for MSVC before plugin targets are generated.
- Validation completed with `flutter analyze`, `flutter test` (93 tests),
  `flutter build windows`, and `flutter run -d windows`.
- Manual real-device video smoke remains pending: open Media > Camera, wait for
  WebRTC runtime ready, click Start, confirm first frame or clear error, then
  Stop. The app still never starts camera/WebRTC traffic automatically.
- 2026-06-27 follow-up validation after media status fixes: `flutter analyze`,
  `flutter test` (94 tests), and `flutter build windows` passed with Flutter
  China mirror. Agent targeted tests for media/audio/Bluetooth route resilience
  passed.
- Real device smoke now confirms Control Agent health, camera catalog,
  audio routes, Bluetooth status, snapshot, live `robot/system/media`, and
  daemon WebRTC signalling. Media Library returns fast degraded status
  `media_root_automount_not_ready` because `/mnt/reachy-media` is an unmounted
  autofs/NAS placeholder.
- 2026-06-27 Flutter Windows SDP probe reproduced the app's
  `Invalid type or sdp` error when the daemon offer was passed through generic
  `trim()`. Real root cause: SDP terminal CRLF was removed. Flutter now
  preserves raw SDP fields and restores terminal CRLF before calling
  `flutter_webrtc`; the same real daemon offer successfully reached
  remote-description and answer creation in a native Windows probe.
- Post-fix validation passed `flutter analyze`, `flutter test` (98 tests),
  and `flutter build windows`.

## Phase 6C: SDK-Aligned Audio/Bluetooth Controls

Goal: finish the safe Audio and Bluetooth management slice without creating a
parallel media/audio transport or duplicating system service logic in Flutter.

Deliverables:

- Keep the existing `reachy-control-agent` as the desktop-safe command boundary.
- Reuse Agent commands for Bluetooth pairing, device trust/connect/disconnect/forget,
  audio default route, mixer restart, user audio repair, and output-volume read.
- Add Agent commands `audio.set_output_volume` and
  `audio.set_microphone_volume`, wrapping official daemon REST volume endpoints.
- Extend Flutter command models/builders for Audio and Bluetooth commands.
- Upgrade Media Audio tab from read-only status to route, volume, mixer, and
  repair controls.
- Upgrade Media Bluetooth tab from read-only status to pairing and device
  action controls.
- Keep all actions explicit user-triggered; no automatic command execution.
- Keep camera/audio stream transport on daemon WebRTC only; Audio/Bluetooth
  management does not add a second media data path.

Completion note:

- Added Agent daemon helper `set_microphone_volume(...)` and command handlers
  for `audio.set_output_volume` and `audio.set_microphone_volume`.
- Agent volume commands clamp `volume` to `0..100`, treat daemon payload
  `ok: false` as command failure, and are blocked in deep standby.
- Flutter `ReachyCommandId` now includes audio volume, route, repair, pairing,
  and Bluetooth device commands, with stable builders:
  `buildAudioVolumeCommand(...)`, `buildAudioRouteCommand(...)`,
  `buildAudioRepairCommand(...)`, `buildBluetoothPairingCommand(...)`, and
  `buildBluetoothDeviceCommand(...)`.
- Media Audio tab now shows route count, backend/playback summary, output and
  microphone volumes, slider/number/apply controls, route default action,
  mixer restart, repair audio, raw route payload, and raw volume payloads.
- Media Bluetooth tab now shows controller, pairing, connected devices,
  pairing detail/passkey, errors, pairing start/stop, and device trust/connect/
  disconnect/forget actions.
- Media route subscribes to lightweight `media`, `audio`, and `bluetooth` live
  topics for status updates only; it still never carries camera/audio samples
  over `/ws/v2/live`.
- `agentSnapshotToMonitoringSnapshot(...)` now promotes daemon output and
  microphone volume diagnostics to stable `daemon.output_volume` and
  `daemon.microphone_volume` results for Flutter UI consumption.
- Audio loopback and restore audio path remain deferred because they are
  multi-step daemon/testbench side-effect flows and need a separate safety pass.
- No new Flutter runtime dependency was added.

Validation:

- Agent validation: `python -m compileall reachy_control_agent` and targeted
  `python -m unittest tests.test_daemon_client tests.test_commands_service
  tests.test_app_bluetooth_endpoints`.
- Flutter validation: `flutter analyze`, `flutter test`.
- `flutter run -d windows` and real-device Audio/Bluetooth smoke remain manual
  checks because all state-changing machine actions must be explicitly invoked
  by the user.

## Phase 6D/6E/6F: WebRTC Voice + Official Daemon Boundary Cleanup

Goal: resolve media ownership and local echo before adding more audio-producing
features. The daemon remains the normal owner of Reachy camera, microphone, and
speaker hardware while media/WebRTC is active. Phase 6E/6F cleanup removes the
invalid assumption that this Flutter workspace can change the official daemon.
Custom desktop orchestration belongs in the Control Agent, and official daemon
capability gaps must be surfaced as unsupported/deferred.

Problem statement:

- Official SDK/media architecture says daemon `GstMediaServer` owns camera and
  audio hardware and remote clients consume H264/Opus through WebRTC.
- Real-device diagnosis on `192.168.1.108` showed BlueALSA receives the phone
  A2DP stream, but direct `bluealsa-aplay -> plughw:CARD=Audio,DEV=0` cannot
  open the speaker while daemon media holds `/dev/snd/pcmC0D0p`.
- Releasing daemon media would make direct BlueALSA playback possible, but it
  would stop daemon-owned camera/audio WebRTC and conflicts with persistent
  video.
- Opening video can also expose robot microphone audio on the PC. Robot-side
  AEC protects the robot microphone path; it does not automatically cancel the
  user's PC speaker to PC microphone acoustic loop.

Implemented:

- Flutter WebRTC now exposes `listenOnly`, `pushToTalk`, and
  `headsetConversation` modes. PTT is the default; local PC mic starts muted,
  remote audio starts muted, and PC mic capture uses `flutter_webrtc`
  echo-cancellation, noise-suppression, and auto-gain constraints.
- WebRTC video persists across Media tab changes and route changes. It stops
  only on explicit Stop or controller/app dispose.
- Media Camera UI includes voice controls, PTT press/hold behavior, remote
  audio mute/unmute, and AEC/NS/AGC status.
- Phase 6E/6F cleanup supersedes both the external SDK bridge and the custom
  daemon mixer/wheel experiment. The deleted/inactive paths are
  `bluetooth_audio_bridge_worker`, Agent `BluetoothAudioBridgeService`,
  `bluetooth.audio_bridge_*` commands, Flutter bridge UI/copy, and custom
  daemon `/api/media/audio-mixer/*` assumptions.
- `external/reachy_mini` is an independent upstream repository. This workspace
  may call official daemon REST/WebRTC/SDK contracts, but must not add daemon
  mixer, Bluetooth A2DP speaker-routing, recording, capture, or stream-quality
  endpoints there.
- Control Agent owns desktop media orchestration. It may call official daemon
  capabilities such as `/api/media/status`, `/api/media/acquire`,
  `/api/media/clear_incoming_audio`, `/api/volume/*`, and the upstream WebRTC
  signalling/sound APIs. Unsupported behavior returns a structured
  `unsupported_official_daemon_capability` result instead of probing custom
  daemon routes.
- Flutter command ids such as `media.bluetooth_audio.start`,
  `media.bluetooth_audio.stop`, `media.bluetooth_audio.status`,
  `media.audio_mixer.clear`, and `media.webrtc_ptt.*` remain stable UI/Agent
  contracts. Their implementation must either use official daemon capability,
  Agent-owned behavior, or return an explicit unsupported/deferred response.
- WebRTC PTT is implemented by toggling the Flutter local audio track after the
  session has negotiated an audio sender. The official daemon currently has no
  custom PTT mixer gate in this workspace; server-side gate/ducking remains a
  documented capability gap unless added upstream.
- Flutter must negotiate the upstream audio m-line before answering the daemon
  WebRTC offer. Even listen-only mode keeps a disabled local audio sender during
  an active session; switching modes only toggles track enablement, remote mute,
  and the daemon PTT gate. If daemon logs show an answer with `a=recvonly` for
  audio, PTT cannot work without restarting/re-negotiating the session.
- Daemon mixer branches now use short/leaky realtime queues and fixed raw audio
  caps. Mixer status exposes `latencyMs`, `queueLevel`, `droppedBuffers`,
  `activeSources`, `overloaded`, `sourcePriority`, and `ptt` for Flutter
  diagnostics.
- Event logging is centralized in `lib/src/core/logging/event_log.dart`.
  Feature controllers record structured details there; Diagnostics is the
  single UI for filtering, search, copy/export, clear, and detail inspection.
- Bluetooth phone music to Reachy speaker is not provided by the official
  daemon through the prior custom mixer endpoints. BlueALSA/PCM state is
  diagnostics only until an Agent-owned or upstream-supported speaker route is
  implemented.
- Control Agent deployment may be wheel-based. Do not build, install, or
  restart a custom official daemon wheel from `external/reachy_mini` as part of
  Flutter/Agent migration work.

Boundaries:

- Do not auto-call `/api/media/release`.
- Do not add a second long-lived hardware owner for the Reachy speaker.
- Do not reintroduce the SDK bridge or direct BlueALSA speaker fallback.
- Do not route raw audio samples through `/ws/v2/live`; it remains telemetry
  only.
- Do not treat direct BlueALSA playback as compatible with persistent daemon
  WebRTC unless daemon media is explicitly released.
- Server-side PTT ducking is not available unless official daemon exposes it.
  Flutter may control its local WebRTC track; missing daemon gate behavior must
  remain unsupported/deferred.
- Do not process WebRTC incoming audio through custom daemon mixer code.
- Do not run daemon from a live overlay or deploy a custom daemon wheel from
  this workspace for normal testing.
- Do not rely on source-copy Agent deployment when the robot service is running
  from the venv wheel. Build/install the Agent wheel into
  `/opt/reachy-control-agent/.venv` or the service can keep stale
  `site-packages` code/config.
- Subjective audible output must still be confirmed by a human at the robot;
  automated smoke can only verify process, route, and stream state.

Validation:

- Current cleanup validation must prove that no runnable Flutter/Agent path
  depends on custom daemon `/api/media/audio-mixer/*`, `/api/media/runtime`,
  `/api/media/recordings/*`, `/api/media/camera/capture`, or
  `/api/media/stream-quality` endpoints, and that `external/reachy_mini` has no
  migration edits.
- 2026-07-05 cleanup branch validation: Agent `compileall` passed, Agent
  unittest discovery passed (`371` tests), `flutter analyze` passed, and
  `flutter test test/features/media test/services/webrtc` passed. Key route
  scans show no runnable Flutter/Agent caller for the custom daemon media
  endpoints; remaining matches are Agent v2 UI route names or explicit
  unsupported-capability diagnostics. `git diff -- external/reachy_mini` is
  empty. Full `flutter test` still has unrelated Overview polling/widget
  assertion failures and must not be used as media cleanup acceptance until
  those are fixed separately.
- Pre-cleanup daemon wheel and daemon mixer smoke results are historical
  experiment evidence only. They are not proof that an unmodified official
  daemon supports mixer, PTT gate, Bluetooth speaker-routing, recording,
  capture, or stream-quality control.
- 2026-06-28 strict cleanup validation: runnable media fallback paths were
  removed. Local `GStreamerAudio` now fails explicitly, Agent no longer exposes
  PipeWire routes or `wpctl`/`pw-cli` command allowlists, and BlueALSA PCM
  presence no longer marks a Bluetooth device connected. Full Agent unittest
  discovery passed (`321` tests), Flutter `analyze` passed, Flutter tests
  passed (`103` tests), and `flutter build windows` produced
  `build\windows\x64\runner\Release\reachy_mini_flutter.exe`.
- 2026-06-28 PTT/stutter follow-up validation: real daemon logs showed the old
  Windows app answered daemon WebRTC with audio `recvonly`, explaining why
  switching to PTT after a live session did not send mic audio. Flutter tests now
  cover the listen-only -> PTT path and verify a muted local audio sender is
  present before signalling. Agent live defaults were lowered (`robot/look=1s`,
  `system=2s`, `idle=0.2s`) and installed through the Agent wheel; daemon logs no
  longer show the target-pose `state/full` 500 loop. A 5 second CPU sample during
  live video plus Bluetooth music showed daemon around 57% one core, Agent around
  13%, BlueALSA around 1-2%, and mixer `queueLevel=0/droppedBuffers=0`.
- 2026-06-28 real-device media smoke that referenced daemon mixer fields was
  collected against the pre-cleanup custom daemon experiment. Keep it as
  debugging history only; re-run media smoke through Control Agent against an
  official daemon before marking any audio path migrated.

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
