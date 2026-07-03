# Overview Process, Safety Restart, and Logs Live Audit - 2026-06-29

Functional target: Overview process/status/log changes and new Safety panel restart controls.

Acceptance question: after the process-name, data-source, restart-command, and log-split changes, does the real Flutter Windows app show the correct content and do the restart controls execute through the Control Agent with matching machine evidence?

Evidence directory: `audit-evidence/overview-process-safety-logs-20260629-235656`

UI surface: Flutter Windows debug app, window title `Reachy Mini Control`, launched with `flutter run -d windows`. The app was controlled by Windows UI automation against the real app window. REST/SSH were used only for before/after evidence and service logs, not as fallback control paths.

## Scope

Content-area targets:

| Audit id | Area | Target | Expected |
| --- | --- | --- | --- |
| OPL-PROCESS-001 | Trends / Process tab | process display names | `Reachy daemon` and `Control Agent` only when cmdline is identifiable; unknown/kernel rows keep raw names. |
| OPL-PROCESS-002 | Trends / Process tab | data source card | Short text `Agent 进程快照 · 只读`; no bottom overflow; no redundant polling block. |
| OPL-LOGS-001 | Overview event log | app/machine log split | Separate `应用日志` and `机器日志`; machine logs come from `/api/v2/logs/recent`. |
| OPL-AGENT-RESTART-001 | Overview Safety panel | `重启 Agent` | Confirm dialog, `agent.restart`, accepted result, Agent service restarts and health recovers. |
| OPL-DAEMON-RESTART-001 | Overview Safety panel | `重启 daemon` | Confirm dialog, `daemon.restart`, service restarts, daemon status recovers, UI reports completed. |

Shell/setup actions:

| Action | Reason | Verdict use |
| --- | --- | --- |
| Sidebar `趋势` / `总览` navigation | Reach target page sections | Setup only, not counted as functional pass. |
| REST/SSH reads | State and log evidence | Supporting evidence only. |
| Agent wheel deploy / Flutter hot restart | Needed to put fixes under audit on the robot/app | Deployment/supporting evidence only. |

## State Source Matrix

| Source | Evidence | Observed |
| --- | --- | --- |
| Real UI | Computer Use screenshots in transcript | Process tab showed `Reachy daemon`, `Control Agent`, short data-source card, no overflow marker. Overview showed `应用日志` and `机器日志`. |
| Flutter/app log | `flutter-run.log`, visible app event log | Visible event log recorded `Command sent/completed` for fixed restart retests. Terminal log captured app launch/hot restart. |
| Agent HTTP | `*-health.json`, `*-machine-logs.json` | Agent returned health and machine logs; `/api/v2/logs/recent` active after deployment. |
| Daemon HTTP | `*-daemon-status.json`, `*-daemon-motors.json`, `*-daemon-mixer.json` | Final daemon `state=running`, `media_released=false`, motors `disabled`, mixer `activeSources=0`. |
| Robot service logs | `*-service-journal.txt` | systemd and journal showed exact allowlisted restart commands and daemon startup sequence. |
| Physical reaction | Not available | Rows that affect services are marked `machine-evidence-only`, not pass. |

## Click Timeline

| Time (Asia/Shanghai app side) | Control | UI result | Machine result | Verdict |
| --- | --- | --- | --- | --- |
| 2026-06-30 00:01 approx. | `重启 Agent` first click | UI showed `Command failed: agent.restart - agent restart accepted; wait for health recovery` | Journal showed `systemctl --no-block restart reachy-control-agent.service`, service stopped/started successfully | fail, fixed |
| 2026-06-30 00:08 approx. | `重启 Agent` retest | UI showed green `上次命令 · agent restart accepted; wait for health recovery`; app log `Command completed: agent.restart` | Agent service restarted and health returned online | machine-evidence-only |
| 2026-06-30 00:10 approx. | `重启 daemon` first click | UI failed after `request timed out after 15000ms` and showed daemon unreachable | Journal showed `systemctl restart reachy-mini-daemon.service`; daemon actually recovered around 137s later | fail, fixed |
| 2026-06-30 00:17 approx. | `重启 daemon` retest | Button stayed busy during restart, then UI showed green `上次命令 · daemon restarted`; app log `Command completed: daemon.restart` | Machine log entry `Command completed: daemon.restart`, latency `139162ms`; final daemon running | machine-evidence-only |

## Defects

| Defect id | Finding | Evidence | Fix |
| --- | --- | --- | --- |
| OPL-DEF-001 | `agent.restart` used `systemctl --no-block restart` synchronously; the self-restart killed/invalidated the command runner and produced a false failed envelope. | `agent-restart-after-service-journal.txt` showed sudo/systemd restart success and Agent logged `Command failed`. | `restart_agent` now returns accepted immediately and schedules delayed self-restart. Command route propagates backend message. |
| OPL-DEF-002 | `daemon.restart` timed out too early. Flutter command timeout was 15s and Agent restart wait was about 17s, while real daemon startup took about 139s because SDK sync retried PyPI. | `daemon-restart-after-35s-*`, `daemon-restart-after-105s-*`, `daemon-restart-retest-after-*`. | Agent daemon wait window increased to 180s. Flutter uses a 210s timeout for `daemon.restart`. |
| OPL-DEF-003 | During daemon restart, summary cards can show stale daemon/card data while Agent health is temporarily offline. | UI 5s/35s/65s screenshots showed daemon card still `运行中` while runtime pill said `daemon 不可达`. | Not fixed in this pass; record as remaining state-staleness risk for restart windows. |

## Result

Process names, data-source text, removal of the redundant polling block, split logs, `agent.restart`, and `daemon.restart` were exercised through the real Flutter window.

`agent.restart` and `daemon.restart` now work through the intended Control Agent command path after the fixes in this audit. Because no human physical/audio observation was available, restart controls are not marked `pass`; they are `machine-evidence-only`.

Final machine state after retest:

- Agent mode `active`, daemon reachable.
- Daemon `state=running`, `media_released=false`.
- Motor mode `disabled`.
- Mixer `activeSources=0`.
- Testbench remains unavailable and keeps the overall status degraded/partial online.

Final read-only sample after stopping the local Flutter run:

- Agent `/api/v2/health`: `mode=active`, `daemonReachable=true`, `testbenchReachable=false`, only non-critical testbench degradation.
- Agent `/api/v2/snapshot`: process list still identifies `Reachy daemon` and `Control Agent`; unknown/kernel processes keep raw names.
- Daemon/media state: `state=running`, `media.released=false`, motor control `disabled`, `audioMixer.activeSources=0`, `audiblePathReady=false`.
- Machine logs endpoint: `/api/v2/logs/recent` returned `domain=machine` journal entries.

## Verification Commands

| Command | Result |
| --- | --- |
| `flutter analyze` | `No issues found!` |
| `flutter test` | 121 tests passed |
| `python -m unittest discover -s tests` in `agent/reachy-control-agent` | 332 tests passed |

## Fallback Audit

- No REST/SSH command was used as a fallback for either restart action.
- REST/SSH calls were read-only evidence collection except for deployment of the updated Agent wheel.
- No PipeWire, Bluetooth direct playback, SDK bridge, or alternate control path was added.
- Failures surfaced visibly in the first run and were fixed rather than hidden by retries.

## Next Tests

1. Repeat `daemon.restart` after removing or disabling the daemon startup SDK network sync retry, or document the expected 2-3 minute busy state in UI copy.
2. Add a UI state model for long service restart windows so stale summary cards are explicitly marked stale while runtime is unreachable.
3. Repeat with a human observer near the robot to promote service restart rows from `machine-evidence-only` to pass where physical/no-motion behavior is confirmed.
