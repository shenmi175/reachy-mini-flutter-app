# Reachy Mini Source Feature Inventory

This document is the parity checklist for the Flutter migration. `docs/migration-roadmap.md`
tracks phases; this file tracks source-app features that must either be migrated or explicitly
deferred.

Read this file before starting any feature phase after Phase 5.

## Rules

- A route is not feature-complete just because it exists in Flutter navigation.
- A route is not feature-complete if it still shows generic placeholder copy as the primary content.
- A migrated route must cover every source tab or section listed here, or the gap must be recorded in the route's deferred list.
- MVP work is allowed for speed, but MVP completion must not be renamed as parity completion.
- When a route moves from `Placeholder` or `MVP` to `Migrated`, add widget coverage proving that the route renders real migrated controls/data and no longer depends on the generic placeholder page.
- Keep Chinese and English visible copy aligned in the same change. Technical endpoint paths and command IDs can remain untranslated.

## Status Legend

| Status | Meaning |
| --- | --- |
| `Migrated` | Main source behavior is available in Flutter, with known gaps documented. |
| `Partial` | Some real source behavior exists, but important source sections are missing. |
| `MVP` | A useful first slice exists, but source tabs/sections are not complete. |
| `Placeholder` | Route exists but does not yet provide meaningful source feature behavior. |
| `Desktop-only` | Windows feature that must stay behind platform/SSH/desktop service boundaries. |
| `Deferred` | Deliberately out of current Windows scope. |

## Current Route Status

| Route | Current Flutter Status | Do Not Mark Migrated Until |
| --- | --- | --- |
| `overview` | `Partial` | 3D pose preview, quick-action rail, status detail drilldowns, important log panel, and source safety actions are accounted for. |
| `trends` | `Partial` | Real-device payload QA, explicit process refresh, and raw process payload detail are accounted for. |
| `diagnostics` | `Partial` | Active Control Agent modules refresh and any missing manual endpoint raw views are accounted for. |
| `motors` | `Partial` | Motor table is stable against real robot payloads and runtime/mode controls match source/Phase 5 expectations. |
| `moves` | `Placeholder` | Move catalog, filtering, 3D preview, playback/stop, and Look controls are migrated. |
| `media` | `Partial` | Daemon mixer audible/latency QA, capture still, media download/export, audio loopback, restore path, and remote-access policy are migrated or explicitly deferred. |
| `files` | `Placeholder` | Read-only remote file browser is migrated through desktop-safe SSH/platform boundary. |
| `apps` | `Placeholder` | App manager and sleep policy editor are migrated. |
| `nas` | `Placeholder` | NAS wizard, probe, SSH setup actions, and mount verification are migrated as desktop-only. |
| `settings` | `Placeholder` | Connection, runtime, audio, style, proxy, and updates tabs are migrated. |

## Route Inventory

### Overview

Source paths:

- `src/features/overview/page.tsx`
- `src/features/overview/components/*`
- `src/app/dashboard/*`

Must migrate:

- Summary/status cards with detail drilldown for Agent, Daemon, Media, Safety, runtime, and degraded states.
- Robot model/pose preview with live/preview/waiting status and pose history.
- Quick action rail: logs, diagnostics, reconnect daemon, raw/system information.
- Safety action grid: daemon reconnect, Control Agent restart, Testbench zero/reset, deep standby, resume, motor enable, gravity compensation, motor disable.
- Important log panel with route jump to diagnostics logs.
- Deep standby banner and unavailable/degraded reason display.

Already present in Flutter:

- Agent/Daemon/Media/Safety status cards.
- Phase 5.5 runtime/pose/latency/degraded detail panel.
- Unified connection summary shared with shell and diagnostics.
- Event log panel.
- Phase 5 safety MVP actions: stop all, daemon reconnect, deep standby, resume, motor enable/gravity/disable.

Known gaps:

- 3D robot model preview and pose history are still pending; Phase 5.5 only added numeric pose summary.
- Quick-action rail and status-detail dialog behavior are not migrated.
- Control Agent restart and Testbench zero/reset are not part of Phase 5 safety MVP.

Suggested phase:

- Finish dashboard parity across Phase 7, with Agent restart/Testbench reset gated by explicit safety rules.

### Trends

Source paths:

- `src/features/monitoring/page.tsx`
- `src/features/monitoring/trendModel.ts`
- `src/features/monitoring/telemetryModel.ts`
- `src/features/processes/components/ProcessExplorer.tsx`

Must migrate:

- `System overview` tab:
  - CPU/RAM/Disk gauges.
  - CPU/memory/disk/WiFi signal chart.
  - Motion latency chart with poll latency, motor mean, head yaw, and head pitch.
  - Per-core CPU load chart.
  - Snapshot timestamp and unavailable/deep-standby messaging.
- `Disk & NAS` tab:
  - Disk IO read/write chart.
  - Disk/NAS table with name, mount, percent used, used/total.
  - Correct handling of unavailable NAS/media mount without blocking live telemetry.
- `Network & WiFi` tab:
  - Network traffic RX/TX/signal chart.
  - Interface table with name, IP, RX, TX, and signal.
  - WiFi SSID/address summary.
- `Processes` tab:
  - Process refresh.
  - KPIs: process count, top CPU process, top memory process, data source.
  - Search, sort, process table, selected process detail, command line, raw payload.
  - Read-only diagnostics stance.

Already present in Flutter:

- Phase 5.5 tab shell for `System overview`, `Disk & NAS`, `Network & WiFi`, and `Processes`.
- CPU/memory/disk/latency cards.
- CPU/memory/disk/WiFi signal chart.
- Motion/latency chart with poll latency, motor mean, head yaw, and head pitch where payloads provide them.
- Per-core CPU load chart.
- Disk IO and network traffic charts.
- Disk and network tables from Agent live/snapshot payloads.
- Read-only process explorer with KPIs, search, sort, process table, and selected-process detail.
- Live/fallback history model.

Known gaps:

- Needs real-device payload QA against the deployed Agent's actual `system`, `processes`, disk, network, and pose shapes.
- Process tab does not yet expose a dedicated manual refresh button or raw process payload detail.
- NAS interpretation remains read-only and must stay tied to Phase 8 desktop NAS work.

Suggested phase:

- Tighten remaining payload QA during Phase 7 or before release hardening.

### Diagnostics

Source paths:

- `src/features/diagnostics/page.tsx`
- `src/features/diagnostics/components/*`
- `src/features/diagnostics/useDiagnosticsController.ts`

Must migrate:

- Tabs: `Status`, `Interfaces`, `Raw data`, `Logs`.
- Health panel and endpoint checklist.
- Agent/Daemon/Testbench interface grouping.
- Control Agent modules inventory and refresh.
- Raw payload selector across endpoint catalog and manual endpoints.
- Media inventory raw cards: daemon media, camera specs, volumes, Bluetooth, audio routes, Testbench lists.
- Event log stats, level filter, search, copy visible logs, export logs, clear logs.

Already present in Flutter:

- Phase 5.5 Status, Interfaces, Raw data, and Logs tabs.
- Unified connection health panel from `ConnectionSummary`.
- Endpoint checklist rows from the endpoint catalog and current snapshot.
- Raw payload selector for known endpoint catalog IDs.
- Media/audio/Bluetooth raw cards for available snapshot results.
- Event log stats, level filter, search, copy visible logs, export visible logs, and clear.
- Event log remains visible on Overview.
- Endpoint catalog and `ApiResult` models exist.

Known gaps:

- Control Agent modules panel currently depends on `agent.modules` being present in snapshot data; active refresh is still pending.
- Manual endpoints outside the current Flutter endpoint catalog are not yet exposed in the raw selector.

Suggested phase:

- Tighten modules refresh/manual raw endpoint parity during Phase 7.

### Motors

Source paths:

- `src/features/monitoring/components/MotorGrid.tsx`
- `src/features/monitoring/robotTypes.ts`
- `src/features/control/*`

Must migrate:

- Motor table with name, present position, goal/target position, temperature, voltage, and compliant/stiff/mode state.
- Empty state that explains live/snapshot source unavailability.
- Runtime mode controls from Phase 5 with correct disabled reasons.
- Real payload normalization from Agent robot and fallback Testbench shapes.

Already present in Flutter:

- Live/fallback motor table with present/target position, temperature, voltage, mode, and compliant/stiff display.
- Motor mode controls.

Known gaps:

- Needs real-device payload QA and source-copy polish.

Suggested phase:

- Tighten during Phase 7 or before release hardening.

### Moves

Source paths:

- `src/features/moves/page.tsx`
- `src/features/moves/components/*`
- `src/features/control/useMotionControlActions.ts`
- `src/features/look/*`

Must migrate:

- Move catalog summary: total moves, emotions, dances, 3D previews, audio.
- Move endpoint unavailable/catalog unavailable warnings.
- Stop move / stop all motion action.
- Look control panel: mode start/stop, neutral, stop, target controls, status/unavailable reason.
- Search and filters: category, classification, resource, tags.
- Move cards with duration, audio availability, preview status, dataset, tags, availability.
- Selected move detail.
- 3D move preview and local preview play signal.
- Play selected move through Control Agent command path with explicit safety gating.

Already present in Flutter:

- Route placeholder only.

Known gaps:

- Entire Moves route is pending.

Suggested phase:

- Phase 7. Rich 3D preview may be staged after basic move list and play/stop.

### Media

Source paths:

- `src/features/media/page.tsx`
- `src/features/media/components/*`
- `src/features/media/useDaemonWebRtcSession.ts`
- `src/features/media/useMediaLibraryController.ts`
- `src/features/media/useBluetoothAudioActions.ts`

Must migrate:

- Tabs: `Camera`, `Media Library`, `Audio`, `Bluetooth`.
- Camera tab:
  - Explicit Start/Stop live video only; no automatic video traffic.
  - Daemon WebRTC `/ws/v2/daemon-webrtc` signalling lifecycle.
  - Video surface, capture-still button, WebRTC status/message/stats.
  - Camera source panel and raw daemon media/camera status.
- Media Library tab:
  - Library list/cards, preview/detail, capture integration, refresh.
  - Download/export only through a desktop-safe path in Phase 8.
- Audio tab:
  - Audio routes, playback/backend/mixer status, output/microphone volume controls where safe.
  - Audio repair/test actions must remain explicit.
- Bluetooth tab:
  - Controller/pairing/devices status, connected devices, Bluetooth audio compatibility, pairing/connect/disconnect where safe.

Already present in Flutter:

- Phase 6 real Media route with Camera, Media Library, Audio, and Bluetooth tabs.
- Camera tab shows daemon media status, camera sources, raw daemon media/camera payloads, and the Control Agent `/ws/v2/daemon-webrtc` signal path.
- Phase 6B adds a native `flutter_webrtc` runtime probe, real daemon WebRTC signalling, `RTCVideoView` rendering surface, and Stop/route-change/dispose cleanup. A Windows native probe has validated real daemon offer parsing and answer creation; SDP fields must preserve terminal CRLF and must not use generic UI string trimming. WebRTC Start/Stop remains explicit and does not auto-open video traffic.
- Media Library tab reads Agent media library status/files on explicit refresh and renders list, empty, degraded, and raw states. Current real device returns `media_root_automount_not_ready` because `/mnt/reachy-media` is an unmounted autofs/NAS placeholder; this is a NAS/media-root configuration gap, not a Flutter blocking call.
- Audio tab shows routes/backend/playback state, output/microphone volume state, slider/number/apply volume controls, default-route action, mixer restart, repair audio service, and raw payloads. All mutations go through Control Agent `/api/v2/commands`.
- Bluetooth tab shows controller, pairing, connected/known devices, compatibility, errors, pairing detail/passkey, pairing start/stop, and device trust/connect/disconnect/forget actions. All mutations go through Control Agent `/api/v2/commands`.
- Agent volume commands wrap official daemon `/api/volume/set` and `/api/volume/microphone/set`; Flutter does not call daemon REST, `bluetoothctl`, PipeWire, BlueALSA, Testbench, or the Python SDK directly.
- `docs/sdk-webrtc-conflicts.md` records the browser WebRTC versus Flutter Windows native WebRTC conflict.
- Phase 6D adds WebRTC voice controls, default PTT with remote audio muted,
  and headset/listen modes. Phase 6E removes the external SDK bridge and moves
  Bluetooth phone music into daemon `GstMediaServer` through a daemon-native
  GStreamer audio mixer. Normal mode keeps daemon media as the only
  camera/mic/speaker owner; direct BlueALSA speaker playback is not the normal
  path while WebRTC media is active.
- Phase 6F makes the media path stable enough for continued migration: Flutter
  gates WebRTC incoming audio with explicit `media.webrtc_ptt.start/stop`
  commands, daemon drops incoming WebRTC audio unless PTT is active, mixer
  branches use short/leaky queues, and Audio/Bluetooth pages can show mixer
  latency, queue level, dropped buffers, active sources, overload, priority, and
  PTT state.
- 2026-06-28 PTT correction: live sessions now prepare a muted local audio
  sender before WebRTC answer creation, including listen-only mode. PTT toggles
  the existing track and daemon gate instead of adding/removing the sender after
  negotiation. If an answer contains audio `recvonly`, treat that session as
  unable to support PTT and restart with the current build.
- Phase 6F deploys daemon and Agent as wheels on the robot. The normal daemon
  runtime path is `/venvs/mini_daemon`, and Agent service uses a wheel
  working-directory drop-in so old source checkouts do not shadow installed
  code.

Known gaps:

- Real video playback code is migrated in Phase 6B, and robot-side signalling plus native Windows offer/answer handling has been smoke-tested through `welcome -> list -> sessionStarted -> peer(sdp offer)`. Manual Flutter first-frame rendering smoke remains pending.
- Capture still depends on validated live video frame capture and remains disabled.
- Media library download/export still requires a desktop-safe file boundary and remains Phase 8.
- Media Library content listing depends on fixing NAS/media root availability or adding a local-media fallback directory.
- Media capture save/archive/delete actions are not migrated.
- Audio loopback test remains deferred because it combines daemon volume changes, Testbench recording/playback, cleanup, and timing-sensitive side effects.
- Restore audio path remains deferred because it combines daemon runtime readiness, media acquire, output/microphone volume restore, and health verification.
- Bluetooth phone music now uses daemon mixer path:
  `bluealsasrc -> audioconvert/audioresample -> audiomixer -> Reachy speaker`.
  2026-06-28 API smoke on `192.168.1.108` confirmed phone connect, BlueALSA A2DP
  PCM detection, daemon mixer `bluetooth.active=true`, `audiblePathReady=true`,
  and daemon-only speaker ownership. Human confirmation of audible speaker
  output, output level, distortion, and latency under simultaneous WebRTC
  video/PTT is still required.
- Flutter WebRTC now defaults to PTT with remote audio muted. Listen-only and
  headset modes explicitly unmute remote audio; PC mic capture is explicit.
- PTT is daemon-gated. API smoke confirms `media.webrtc_ptt.start` ducks
  Bluetooth with `dropReason=ptt` and stop/clear restores Bluetooth. Subjective
  PTT latency, duck/drop sound quality, and Bluetooth recovery still need
  operator listening tests under actual phone music and live video load.
- Real-device diagnostics on 2026-06-28 showed Bluetooth source active with
  mixer `queueLevel=0` and `droppedBuffers=0`; remaining stutter should be
  investigated as daemon media load, live telemetry load, WebRTC session count,
  or user-session audio service contention before adding any alternate audio
  route.
- Real-device smoke for volume, default route, mixer repair, pairing, and device actions must be user-triggered; no automatic state-changing smoke is allowed.

Suggested phase:

- Phase 7/9 follow-up for daemon mixer subjective audible output, latency, and
  ducking quality confirmation after repeated real-use sessions.
- Manual Phase 6B real-device video smoke, then capture-still enablement if the renderer can provide a stable frame capture path.
- Phase 7/8 for media library downloads, audio loopback/restore path, capture still, and remote-access policy.

### Files

Source paths:

- `src/features/files/page.tsx`
- `src/features/files/useFileSystemBrowser.ts`
- `src/features/files/fileSystemModel.ts`

Must migrate:

- Read-only remote file browser.
- Path input, refresh, parent directory, open path.
- Shortcuts from configured allowlist.
- Directory navigation by row click.
- File table: name/path, size, modified.
- Block credentials and SSH keys per source allowlist policy.
- Clear unavailable/error state.

Already present in Flutter:

- Route placeholder only.

Known gaps:

- Requires desktop SSH/platform boundary.

Suggested phase:

- Phase 8, because it is desktop-only by user decision.

### Apps

Source paths:

- `src/features/apps/page.tsx`
- `src/features/apps/components/AppManagerPanel.tsx`
- `src/features/control/useAppManagementActions.ts`

Must migrate:

- Current managed app status.
- Installed app list.
- Start selected app, stop current app, restart current app.
- Sleep policy editor: stop current app, stop Testbench, selected app stop list, process patterns.
- Test sleep policy action.

Already present in Flutter:

- Sleep policy defaults exist in `AppConfig`.
- Route placeholder only.

Known gaps:

- App manager UI/actions and policy editor are pending.

Suggested phase:

- Phase 7.

### NAS

Source paths:

- `src/features/nas/page.tsx`
- `src/features/nas/useNasSetupController.ts`
- `src/features/nas/nasCommandModel.ts`
- `src/features/nas/nasPageModel.ts`

Must migrate:

- NAS setup wizard:
  - Reachy SSH host/user/key step.
  - NAS network/protocol/share configuration.
  - SMB credentials guidance and commands.
  - Mount path and mount command generation.
  - Verification/status step.
- NAS probes and status rows.
- UGREEN/NAS guidance text.
- Last SSH action result/raw output.
- Configured setup summary and re-check/edit setup actions.

Already present in Flutter:

- Route placeholder only.
- Agent resilience avoids NAS/autofs blocking live monitoring.

Known gaps:

- Entire NAS UI/action path is pending.

Suggested phase:

- Phase 8, desktop-only.

### Settings

Source paths:

- `src/features/settings/page.tsx`
- `src/features/settings/SettingsTabsPanel.tsx`
- `src/features/settings/settingsModel.ts`
- `src/features/settings/*Panel.tsx`
- `src/features/updates/useUpdateDeploymentController.ts`

Must migrate:

- Tabs: `Connection`, `Runtime`, `Audio`, `Style`, `Proxy`, `Updates`.
- Connection: Agent/Daemon/Testbench URLs, poll intervals, LAN/VPN guidance, save/reset.
- Runtime: default safety/sleep behavior and runtime-related config.
- Audio: output/microphone volume, loopback/test, restore audio path where safe.
- Style: theme and visual style choices.
- Proxy: Windows proxy discovery/apply/remove helper controls.
- Updates: signed updater status plus Control Agent deployment check/install.

Already present in Flutter:

- Theme and language toggles in app shell.
- Non-sensitive config storage and command defaults.

Known gaps:

- Settings route is still a placeholder.
- Proxy/updater/Agent deployment are desktop-only and need platform boundaries.

Suggested phase:

- Basic connection/runtime/style settings in Phase 7.
- Proxy and updates/Agent deployment in Phase 8/9.

## Cross-Cutting Inventory

### Detail Overlays And Status Details

Source paths:

- `src/app/overlays/DetailOverlays.tsx`
- `src/shared/status/*`

Must migrate:

- Detail dialog for status cards and command results.
- Detail toast with copy/open detail actions.
- Related logs and raw payload copy.

Suggested phase:

- Phase 7, because Overview/Diagnostics rely on it for parity.

### Event Log

Source paths:

- `src/app/useEventLogController.ts`
- `src/app/eventLogModel.ts`
- `src/features/diagnostics/page.tsx`

Must migrate:

- Existing Flutter event log should evolve into source parity: filtering, search, copy, export, clear, stats, and route-level diagnostics view.

Already present in Flutter:

- `EventLogController` is the central event log module under
  `lib/src/core/logging/event_log.dart`.
- Events support structured `details`, tags, level, timestamp, filtering,
  search, text export, compact detail formatting, and clear.
- Diagnostics Logs consumes the central controller for table display,
  filtering, details, copy/export, and clearing. Feature pages should not create
  separate log stores or independent log UIs.

Known gaps:

- Persisted log retention and file rotation are not implemented yet.
- Rich route-to-log deep links and detail overlays remain Phase 7 polish.

Suggested phase:

- Mostly migrated in Phase 5.5/6F; remaining polish belongs to Phase 7.

### Desktop Platform Bridge

Source paths:

- `src-tauri/src/main.rs`
- `src/services/ssh/*`
- `src/services/discovery/*`
- `src/services/proxy/*`
- `src/services/updates/*`

Must migrate behind desktop-only boundaries:

- Local SSH command execution and marker validation.
- Windows host discovery.
- Windows proxy discovery/apply/remove.
- Remote file browser commands.
- NAS SSH setup actions.
- Media downloads to local user directory.
- Control Agent deployment.
- Signed updater or selected Windows release/update path.

Suggested phase:

- Phase 8 for implementation, Phase 9 for release hardening.

## Completion Gates By Route

Before a route is marked `Migrated` in `docs/migration-roadmap.md`:

- Source tabs/sections listed above have corresponding Flutter UI or an explicit deferred note.
- The route consumes feature controllers/services rather than direct HTTP/platform calls from widgets.
- The route has offline/degraded/empty states that explain the missing dependency.
- The route has focused tests for its normalization adapters and at least one widget test proving the main migrated surface renders.
- The route does not show the generic placeholder page as its primary content.
- Any control, SSH, proxy, deployment, WebRTC, or file action is explicit user-triggered and records feedback in the event log.
