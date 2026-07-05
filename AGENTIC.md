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

Official SDK reference:

- `E:\develop\reachy_mini_flutter\external\reachy_mini`
- Independent clone of `pollen-robotics/reachy_mini`; keep it as a separate Git repository and do not vendor it into the Flutter app.
- Read its `AGENTS.md`, REST API docs, SDK core concepts, media architecture, and JavaScript SDK reference before changing daemon-aligned behavior.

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

- Phase 1, Phase 2, Phase 3, Phase 4, Phase 4.5, Phase 5, Phase 5.5, Phase 6, Phase 6B, Phase 6C, Phase 6D, Phase 6E, and Phase 6F are implemented for the current Windows scope. Phase 6E removes the external SDK Bluetooth bridge path and makes daemon `GstMediaServer` the single owner of speaker mixing. Phase 6F tightens that route for stability: WebRTC mic audio is daemon-gated by explicit PTT start/stop, realtime mixer branches use short/leaky queues, and daemon/Agent deployment now uses wheel installs instead of live overlay/source imports.
- The Control Agent source is now embedded under `agent/reachy-control-agent` for independent maintenance with the Flutter workspace.
- Runtime dependencies currently added by migration work: `window_manager`,
  `http`, `shared_preferences`, and `flutter_webrtc`.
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
- Phase 5 implemented the safety MVP only: Stop all, daemon reconnect, deep standby, resume, and motor mode commands. Move playback, App manager, SSH, NAS, proxy, and Agent deployment UI remain unimplemented in Flutter.
- Phase 6 replaced the Media placeholder with Camera, Media Library, Audio, and Bluetooth tabs. Phase 6B added `flutter_webrtc` behind `services/webrtc`, native Windows runtime probing, real `/ws/v2/daemon-webrtc` signalling, and Stop/route-change/dispose cleanup tests. A 2026-06-27 Windows native probe confirmed real daemon offer -> remote description -> answer works; the earlier `Invalid type or sdp` error was caused by trimming the SDP terminal CRLF.
- Phase 6C aligned Audio/Bluetooth with the official daemon/SDK boundary. Flutter now sends audio volume, route, repair, pairing, and Bluetooth device actions only through `CommandController` -> Control Agent `/api/v2/commands`; it does not call `bluetoothctl`, PipeWire, BlueALSA, Testbench, Python SDK, or daemon REST directly from widgets. Agent volume commands wrap official daemon `/api/volume/*` REST endpoints.
- 2026-06-28 Phase 6D media boundary update: normal mode keeps daemon `GstMediaServer` as the camera/mic/speaker owner. Flutter WebRTC now supports explicit audio modes (`listenOnly`, `pushToTalk`, `headsetConversation`), local mic capture with echo cancellation/noise suppression/auto gain constraints, default PTT with remote audio muted, remote mute control, and persistent video across route/tab changes until explicit Stop or app dispose.
- 2026-06-28 Phase 6E media mixer update: Bluetooth phone music, WebRTC incoming voice, and daemon sound playback now converge in daemon `GstMediaServer` through a daemon-native GStreamer `audiomixer` and one Reachy speaker sink. The deleted path is `bluetooth_audio_bridge_worker`, Agent `BluetoothAudioBridgeService`, `bluetooth.audio_bridge_*` commands, and Flutter bridge UI/copy. The retained commands are `media.bluetooth_audio.start`, `media.bluetooth_audio.stop`, `media.bluetooth_audio.status`, and `media.audio_mixer.clear`; Agent only proxies daemon REST.
- 2026-06-28 Phase 6F stability update: Flutter no longer lets daemon process local PC mic audio for the whole WebRTC session. PTT active sends `media.webrtc_ptt.start` through Agent to daemon `POST /api/media/audio-mixer/webrtc/ptt/start`; PTT release and Stop send `media.webrtc_ptt.stop`, flush incoming audio, and return mixer state to idle. Headset continuous mode remains available but is a high-load explicit mode.
- 2026-06-28 PTT negotiation correction: the Flutter WebRTC peer must prepare a disabled local audio track before answering the daemon offer, even when the visible mode is listen-only. The answer must not be `a=recvonly` for audio if later PTT is expected to work; PTT should only toggle the already-negotiated local track plus daemon gate. Do not release the local audio sender when switching to listen-only during an active session; release only on Stop/dispose.
- Phase 6F daemon mixer diagnostics include `latencyMs`, `queueLevel`, `droppedBuffers`, `activeSources`, `overloaded`, `sourcePriority`, and `ptt`. Flutter Media Audio/Bluetooth surfaces should display these as operational health; high queue/latency means drop/duck policy needs tuning, not a second media path.
- Phase 6F deployment source of truth: daemon overlay source stays in `external/reachy_mini`, but the robot runs a wheel installed into `/venvs/mini_daemon`; `/etc/systemd/system/reachy-mini-daemon.service.d/overlay.conf` must stay disabled. Control Agent runs from its venv wheel, with a systemd drop-in setting `WorkingDirectory=/opt/reachy-control-agent/deploy` so old `/opt/reachy-control-agent/reachy_control_agent` source cannot shadow the installed wheel.
- Agent source-copy deploy scripts do not update the wheel-mode service path. When changing Agent runtime code or config, build/install the Agent wheel into `/opt/reachy-control-agent/.venv`; otherwise the robot may keep running stale `site-packages` code even if `/opt/reachy-control-agent` source files changed.
- Use `tools/deploy_daemon_wheel.ps1` for daemon/Agent deployment. The script builds wheels, uploads them to `pollen@192.168.1.108`, installs with `--no-deps`, disables `bluealsa-aplay.service`, disables daemon overlay drop-ins, applies the Agent wheel working-directory drop-in, restarts services, and checks daemon/Agent/mixer health. Daemon startup can take about 2-3 minutes because it may refresh `/venvs/apps_venv`; do not treat that as failure until the deploy health wait expires.
- For Flutter/Control Agent-only fixes, do not deploy or modify the official daemon wheel and do not write under `/venvs/mini_daemon`. If official daemon behavior is only used as a reference or comparison point, keep the fix confined to Flutter and `agent/reachy-control-agent`.
- 2026-06-28 strict media cleanup: do not keep media fallback paths in runnable code. Local `GStreamerAudio` is retired as an explicit error shell; Agent does not expose PipeWire routes or `wpctl`/`pw-cli` command allowlists; BlueALSA PCM presence is diagnostics only and must not be used to mark a Bluetooth device connected. If daemon mixer, BlueALSA, Reachy ALSA sink, or WebRTC mic capture fails, surface the error directly instead of routing through an alternate speaker/mic path.
- Logging policy: feature code must write structured events through `EventLogController` in `lib/src/core/logging/event_log.dart`. Diagnostics is the centralized UI for filtering, search, copy/export, and details; do not build separate feature-specific log stores or log panels unless they consume the same controller.
- 2026-06-28 media load calibration: real-device sampling during live video plus Bluetooth music showed daemon media around 57-60% of one core, Agent reduced from about 24% to about 13% after lowering live topic frequency, BlueALSA around 1-2%, and no mixer queue/drop accumulation. If Bluetooth stutter remains, inspect daemon media load, WebRTC session count, and user-session PipeWire/WirePlumber activity before adding any new audio path.
- 2026-06-28 real-device media API smoke after strict cleanup: deployed daemon and Agent wheels to `192.168.1.108`; services active; no `bluealsa-aplay`, bridge worker, or mixer worker process running; phone `C8:68:DE:49:E8:08` connected through Agent; `media.bluetooth_audio.start` made daemon mixer `running=true`, `bluetooth.active=true`, `audiblePathReady=true`; `media.webrtc_ptt.start` set Bluetooth `ducked=true/dropReason=ptt`, and `media.webrtc_ptt.stop` plus `media.audio_mixer.clear` restored `ducked=false`. Human audible quality still requires local listening confirmation.
- 2026-07-05 Bluetooth no-sound regression guardrail: an experimental daemon mixer change that moved `GstMediaServer.MIXER_SAMPLE_RATE` from `16_000` to `48_000` and stopped forcing the Bluetooth `alsasrc` timestamp/clock settings made machine counters look healthy while the robot speaker was silent. The rollback that restored audible output set `MIXER_SAMPLE_RATE = 16_000`, restored `alsasrc.do-timestamp = True` and `alsasrc.provide-clock = False`, kept `BACKGROUND_QUEUE_MIN_THRESHOLD_TIME_NS = 0`, rebuilt/deployed the daemon wheel, then restarted the Bluetooth source through the supported daemon route `POST /api/media/audio-mixer/bluetooth/start` for phone `C8:68:DE:49:E8:08`. Do not reintroduce the `48_000` mixer-rate/default-clock experiment without a real A/B audible test on the robot.
- Bluetooth audio evidence rule: `audiblePathReady=true`, increasing `bufferCount`, BlueALSA A2DP PCM presence, and `/proc/asound/card0/pcm0p/sub0/status` showing `RUNNING` are supporting machine evidence only. They are not proof that the robot speaker is audible. If the user reports no sound, treat that as authoritative, capture a same-window daemon mixer status, `bluealsa-cli list-pcms`, `bluetoothctl info <phone>`, ALSA PCM status/fuser, and volume state, then fix the supported daemon mixer path instead of adding `bluealsa-aplay`, PipeWire, Flutter local playback, or other bypasses.
- Daemon wheel deploys restart media runtime and can leave Bluetooth mixer runtime at `default_off`. After any daemon deploy during a Bluetooth audio test, explicitly restart Bluetooth audio via Agent `media.bluetooth_audio.start` or daemon `POST /api/media/audio-mixer/bluetooth/start`; otherwise a connected phone can keep playing while the daemon has no Bluetooth source attached.
- Media remains `Partial`: manual user confirmation of audible daemon mixer Bluetooth output, PTT ducking quality, capture still, media download/export, audio loopback, restore audio path, and remote-access policy remain deferred.
- 2026-06-27 Phase 6/6B media smoke after Agent route hardening:
  `192.168.1.108:8044` returns quickly for health, camera catalog, audio
  routes, Bluetooth status, snapshot, live `robot/system/media`, and daemon
  WebRTC signalling. Media Library is still degraded because
  `/mnt/reachy-media` is only a systemd autofs placeholder for
  `192.168.2.2:/volume3/reachy-media`; status/files now return a structured
  `media_root_automount_not_ready` payload in about 0.15s instead of
  triggering a blocking NFS mount.
- Commands that can change robot state require explicit user action in the UI; real-device command smoke checks must still get just-in-time user confirmation before execution.
- 2026-06-27 real-device command smoke was explicitly authorized and completed through Control Agent `/api/v2/commands`: Stop all, Reconnect daemon, Deep standby, Resume, motors.disable, motors.gravity_compensation, and motors.enable all returned HTTP 200 in the Agent journal. Final readback: mode `active`, daemon `running`, motor mode `enabled`, health degraded only because Testbench `:8042` is unreachable.
- Flutter connection summaries must treat `OverviewPollingStatus.error` as degraded/partial API, not offline. Only `OverviewPollingStatus.offline` should produce `API offline`. Optional Testbench failure must not override daemon-active runtime state.
- Runtime inference must treat daemon `state: running` as active even when a nested `running: false` flag is present, because the flag can mean no active app/move or backend-ready false, not deep standby.
- New visible UI copy must be localized for both Chinese and English in the same change; technical command IDs and endpoint paths can remain untranslated.
- `docs/migration-feature-inventory.md` is the route-level parity checklist. A route that only has a placeholder, generic empty panel, or MVP slice must stay marked `Placeholder`, `MVP`, or `Partial`; do not mark it `Migrated`.
- Phase 6 uses the official SDK repository as the daemon/media contract reference:
  - The daemon owns camera and audio hardware through its media server.
  - REST and the JavaScript SDK WebRTC data channel are sibling transports into the same daemon command backend.
  - Audio/Bluetooth device management is a Control Agent desktop boundary. Use daemon REST where the daemon already owns behavior, such as volume, but do not duplicate system service orchestration in Flutter.
  - Browser WebRTC code from the source app cannot be ported 1:1 to Flutter Windows; conflicts must be recorded in `docs/sdk-webrtc-conflicts.md`.
  - Flutter Media currently exposes read-only Camera, Media Library, Audio, and Bluetooth tabs plus an explicit WebRTC entry. Phase 6B validates `flutter_webrtc` at build/startup level, preserves SDP payloads without generic trimming, and gates real video signalling behind a runtime probe; manual first-frame smoke on the real Reachy is still required before capture or richer media controls.
- Phase 6D local echo rule: default camera/video start is PTT mode with PC microphone disabled and remote audio muted. Robot microphone monitoring is explicit via listen-only/headset modes or remote unmute. PC microphone capture is explicit through PTT or headset mode and uses `flutter_webrtc` echo cancellation/noise suppression/auto gain constraints where available.
- Phase 6B Windows build note: `flutter_webrtc` C++ sources require MSVC `/utf-8` in this CP936 environment because generated plugin targets use `/WX`; keep the project-level `windows/CMakeLists.txt` UTF-8 option unless the plugin fixes this upstream.
- Windows Flutter build/test network note: if direct pub.dev DNS fails, use `HTTP_PROXY=http://127.0.0.1:10808`, `HTTPS_PROXY=http://127.0.0.1:10808`, `PUB_HOSTED_URL=https://pub.flutter-io.cn`, and `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`. For `flutter test`, also set `NO_PROXY=localhost,127.0.0.1,::1` and `no_proxy=localhost,127.0.0.1,::1`; otherwise the local flutter_tester VM Service WebSocket can be sent through the proxy and fail with `Invalid WebSocket upgrade request`.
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
- Daemon and official SDK semantics are the source of truth for robot/media behavior. Control Agent may aggregate, isolate failures, and provide desktop-only boundaries, but Flutter must not invent a parallel hardware or command model.
- Keep LAN/VPN safety assumptions intact. Do not expose `8000`, `8042`, `8044`, or `8443` publicly.
- Do not store secrets, daemon credentials, cloud tokens, SSH private key contents, or proxy credentials in code.
- Preserve the original app's Chinese/English product copy where practical.
- Update docs in the same change when migration scope, module boundaries, or phase status changes.

## Global UI Stability and Audit Rules

- Any page, function, status surface, card, list item, or visible copy must not repeatedly appear and disappear during polling, refresh, daemon restart, Agent restart, transient network failure, or recovery windows. Keep layout slots stable and change inline state, icons, tone, or copy instead.
- Refresh must not cause page jitter. Do not insert or remove global banners, cards, or rows for transient probe states; use stable per-surface indicators and keep the last stable display data until failure is confirmed.
- Any functional audit must load and follow the `reachy-functional-audit` skill and must use the `computer-use` skill to control the real Windows app window. The audited content-area control must be clicked in the app; REST, SSH, logs, source reading, or tests may only supplement evidence and must not replace the UI click.
- When a real-device UI click fails or produces an unexpected state, stop guessing before the next code change: collect the Flutter/app event log, Control Agent response/logs, daemon/service journal, daemon REST/WebRTC state, and robot state for the same timestamp window. Do not continue with screenshot-only or local-code-only patches after a failed live test.
- Any new or modified feature must first check for existing reusable controllers, services, widgets, models, endpoint catalogs, command clients, and logging interfaces. Prefer extension or reuse over building a parallel path from scratch.
- Any added or changed feature interface must be documented in `docs/interface-contracts.md` in the same change, including command ids, endpoint paths, state contracts, display semantics, and logging contracts where relevant.
- Every modification or new feature must run focused tests plus a global connectivity check for affected routes and shared state surfaces. Safety, control, media, WebRTC, command, logging, connection-summary, or recovery changes require real-device review with UI, Flutter/app log, Agent/daemon log, robot state, and physical-observation status recorded.

## Testing Policy During Migration

The project is optimizing for migration speed.

- Build network defaults on this Windows machine:
  - Direct `pub.dev` lookup can fail. For Flutter commands, set:
    - `PUB_HOSTED_URL=https://pub.flutter-io.cn`
    - `FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn`
  - Local proxy port is `127.0.0.1:10808`. If the proxy exposes HTTP/HTTPS
    proxy mode, set `HTTP_PROXY=http://127.0.0.1:10808` and
    `HTTPS_PROXY=http://127.0.0.1:10808` before `flutter pub get`,
    `flutter build windows`, or `flutter run -d windows`.
  - If that local proxy is SOCKS-only, use
    `ALL_PROXY=socks5://127.0.0.1:10808` instead of `HTTP_PROXY` /
    `HTTPS_PROXY`.
  - For `flutter test`, do not let the local proxy intercept flutter_tester's
    local WebSocket. Either omit `HTTP_PROXY` / `HTTPS_PROXY`, or set
    `NO_PROXY=localhost,127.0.0.1,::1`.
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
4. For daemon/SDK/media/control behavior, read `external/reachy_mini/AGENTS.md` and the matching official docs under `external/reachy_mini/docs/source`.
5. Read the matching source feature under `F:\project\reachu-mini-app\desktop-control\src`.
6. Read the matching source service boundary under `src/services`.
7. For Agent-side work, read `agent/reachy-control-agent` as the active source and use the old Agent path only as reference.
8. Implement the smallest phase-aligned Flutter or Agent slice.
9. Update `docs/migration-roadmap.md`, `docs/migration-feature-inventory.md`, and conflict docs if scope or decisions changed.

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
