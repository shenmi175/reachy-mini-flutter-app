# Reachy Mini Interface Contracts

This document is the lookup point for app-facing feature interfaces. Any new or changed feature interface must update this file in the same change.

## Connection and Recovery Display

- `ConnectionSummary` is the shared connection contract for the top bar, Diagnostics, Motors, Media, and Trends surfaces. The top bar is the only global connection status entry in normal navigation.
- `ConnectionDisplayState` is the single UI-facing display state derived from `ConnectionSummary`. Main surfaces must consume its `phase`, `tone`, `controlsLocked`, `commandReady`, `sourceRows`, and `diagnosticText` instead of deriving connection state independently from raw snapshots.
- `ConnectionDisplayPhase` uses `online`, `reconnecting`, `serviceRecovery`, `degraded`, and `disconnected`. During `reconnecting` or `serviceRecovery`, top bar, summary cards, safety controls, media, motors, trends, and diagnostics must render stable recovering/connecting state and must not show main `offline` or `partial online` text.
- `OverviewState.snapshot` is the stable display snapshot. `OverviewState.latestProbeSnapshot` is the latest raw probe result and may show transient failures before the display state changes.
- `OverviewState.staleEndpointIds` marks values that come from the last stable display snapshot. Stale status is internal display metadata and must not create a global banner, card, row, or layout slot.
- `OverviewState.recoveringEndpointIds` and `OverviewRecoveryMode` mark recovery windows. Recovery takes precedence over stale/offline rendering: show a fixed-size connecting/recovering indicator and keep the layout stable.
- Recovering/probing indicators must update in place. Do not use global banners, inserted cards, or previous-child overlay animations for status changes.
- Agent/daemon readiness is advanced only by the HTTP snapshot/health probe path. Live WebSocket snapshots may update telemetry/last-good display values, but must not clear recovery windows, success thresholds, failure counts, or command readiness.
- Failure details such as `confirmed failure: ...` are diagnostics/log content. They must not be inserted into or removed from Overview as dynamic rows, banners, cards, or layout slots.
- Overview must not render connection-source rows such as Agent API, live stream, runtime, snapshot age, or confirmed failure details. Those belong to Diagnostics. Overview shows one hero system-status card, media and safety business cards, quick safety controls, and split app/machine logs.
- Overview navigation links are shell routes only: `View details` opens Diagnostics, `Open media` opens Media, and log `View more` selects `DiagnosticsTab.logs` before opening Diagnostics. The safety business card is status-only; the quick safety controls remain on Overview and no separate Safety page is exposed.
- The sidebar is navigation-only. It must not render a duplicate live/realtime/connection status pill.
- During daemon or Agent recovery, daemon-derived values from the stable snapshot must be labelled as last confirmed data, for example `last stable: running`, not as a fresh `Running` state.
- Confirmed offline requires the controller's failure threshold. Transient probe failures must render as probing/recovering until that threshold is reached.
- The former Overview polling/detail card is removed. Do not add a dedicated backend endpoint for it; `/api/v2/snapshot` pose and latency fields remain shared monitoring data for Trends, Diagnostics, and live telemetry.

## Command Interface

- Flutter sends robot, service, media, audio, Bluetooth, and motor mutations only through `CommandController` and `ReachyCommandClient`.
- The Control Agent command endpoint is `POST /api/v2/commands`.
- Command ids are defined by `ReachyCommandId` and must stay in sync with the Agent command dispatcher allowlist.
- REST, SSH, daemon REST, Testbench, and Python SDK calls are evidence probes only during audits. They must not become fallback control paths for failed UI commands.
- Recovery commands currently use `daemon.restart` and `agent.restart`. Their UI must require confirmation and lock unsafe controls while recovery is active.
- No standalone Safety route is exposed. Safety controls are centralized in the Overview quick-control panel and continue to use the existing Control Agent command path.

## Resource Metrics and Trends

- Netdata Agent is the only resource monitoring backend for Trends. Control Agent may proxy and normalize Netdata data, but it must not reimplement CPU, memory, disk, network, or process sampling with `psutil`, `top`, SSH, REST fallback, or live snapshot collectors.
- Control Agent resource endpoints are:
  - `GET /api/v2/metrics/catalog`
  - `GET /api/v2/metrics/summary`
  - `GET /api/v2/metrics/recent?view=overview|disk|network|processes&range=live|5m|30m|1h|6h|24h&step=auto`
- Metrics responses use a common payload shape: `source`, `cards`, `series`, `tables`, `events`, and `missingCharts`. `source.kind` must be `netdata`; `source.reachable=false` is a degraded read-only state, not an instruction to synthesize fallback values.
- `/api/v2/snapshot` and `/ws/v2/live` must not expose Control Agent-owned resource snapshots such as `system`, `processes`, `agent.system`, or `agent.processes` as the Trends data source. Live topics remain for robot/media/motor/app telemetry only.
- Native Netdata chart mappings currently used by the app are `system.cpu`, `system.ram`, `system.io`, `net.wlan0` or the active `net.*` interface, `disk_space.*`, `disk_await.*`, `app.*_cpu_utilization`, `app.*_mem_usage`, and `system.uptime`.
- `tables.diskMounts` may include `name`, `mount`, `percent`, `usedGb`, `availableGb`, `totalGb`, `filesystem`, `kind`, `device`, `status`, `isNas`, and `sourceChart`. Capacity and IO trends come from Netdata; mount type/NAS metadata may be enriched from read-only host metadata such as `findmnt`.
- `tables.networkInterfaces` may include `name`, `rxKbps`, `txKbps`, `ip`, `status`, `signalPercent`, `signalDbm`, `ssid`, `band`, `channel`, `gateway`, `dns`, `linkSpeedMbps`, `latencyMs`, `packetLossPercent`, and `sourceChart`. Throughput trends come from Netdata; WiFi/IP/DNS/gateway metadata may be enriched from read-only host metadata such as `ip`, `iw`, `resolvectl`, and gateway ping.
- Trends process view is based on Netdata `apps.plugin` process groups. It must show group-level CPU/memory trend, top groups, and group tables; it must not use the old per-PID process snapshot as the primary view.
- Screenshot-style fields that are not present in native Netdata charts, such as WiFi SSID/channel/gateway/DNS and NAS metadata, require either the read-only metadata enrichment above or a documented Netdata collector/plugin chart before they can appear in Flutter. Missing fields must hide the relevant module or show `not reported` in a stable table cell; placeholders and fabricated values are forbidden.
- Future resource features must first check whether an existing Netdata chart or collector can be reused. If a new collector or chart is added, document the chart id, dimensions, units, and frontend mapping here in the same change.

## Machine and App Logs

- App logs use `EventLogController` and `EventLogEntry` with `domain=app`.
- Machine logs are read through the Agent endpoint `GET /api/v2/logs/recent?limit=&since_id=` and enter the same event model with `domain=machine`.
- Command events must include `requestId`, `commandId`, state/result, latency, and sanitized parameters when available.
- Raw probe failures, daemon journal summaries, media/mixer state changes, motor mode changes, volume changes, Bluetooth connection changes, and recovery-window transitions must be logged, even when the UI renders them as stable recovering state.

## Audit Interface

- Functional audits must use the `reachy-functional-audit` skill and the `computer-use` skill.
- A control feature is not audited until the real app content-area control is clicked and before/after evidence is captured from UI, Flutter/app logs, Agent/daemon logs, robot state, machine logs, and physical or machine-observation status.
- Missing human physical observation must be labelled `machine-evidence-only` or `blocked-observation`; it must not be marked as pass.
