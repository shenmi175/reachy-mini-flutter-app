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
| `media` | `Placeholder` | Camera, library, audio, and Bluetooth tabs are migrated with explicit camera traffic controls. |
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

- Route placeholder only.

Known gaps:

- Entire Media route is pending.

Suggested phase:

- Phase 6 for Camera/WebRTC and read-only audio/Bluetooth status.
- Phase 7/8 for media library downloads and advanced repair actions.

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

Suggested phase:

- Phase 7.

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
