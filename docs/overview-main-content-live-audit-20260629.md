# Reachy Mini Flutter Overview Main Content Live Audit

Date: 2026-06-29 01:23-01:31 Asia/Shanghai

Skill used: `reachy-functional-audit`

Target scope: Overview page main content only. This audit covers the top summary cards, overview detail panel, yaw/pitch/latency cards, safety command panel, connection status panel, event log panel, and the read-only refresh action. Sidebar navigation, language toggle, and theme toggle were not audited as functional robot features.

Acceptance question: Does the Overview page accurately present robot/Agent/daemon state, and are the visible Overview actions usable or correctly blocked with clear reasons?

Verdict: not passed. The real app was opened and inspected, one safe read-only button was clicked, and robot-side evidence was collected. The page currently exposes contradictory state, unsafe/ambiguous command availability, and weak logs. Dangerous command buttons were not clicked because they can stop services or change motor state.

## UI Surface Evidence

Opened app:

- Window title: `Reachy Mini Control`
- Process: `E:\develop\reachy_mini_flutter\build\windows\x64\runner\Debug\reachy_mini_flutter.exe`
- Flutter launch log: `E:\develop\reachy_mini_flutter\audit-flutter-20260629-012336.log`
- Window screenshots captured through Computer Use:
  - 01:24 initial Overview view, screenshot id `screenshot-0`, 1428x939
  - 01:26 after clicking `刷新`, screenshot id `screenshot-0`, 1428x939
  - 01:27 event log scrolled into view, screenshot id `screenshot-0`, 1428x939

Flutter terminal log evidence:

- App built and launched successfully.
- Flutter VM service did not connect:
  - `WebSocketException: Connection to 'http://127.0.0.1:62636/_bs3lop8hl8=/ws#' was not upgraded to websocket, HTTP status code: 503`
- The terminal log does not contain app-level button results. App-level audit evidence came from the visible event log panel.

## Robot Evidence

SSH identity:

- Correct SSH identity is `pollen@192.168.1.108` with `C:\Users\99299\.ssh\reachy_mini_ed25519`.
- The previous `reachy@192.168.1.108` attempt failed with `Permission denied (publickey,password)`.
- The skill reference was corrected to use `pollen`.

Agent and daemon HTTP from Windows:

- `GET http://192.168.1.108:8044/api/v2/health`
  - HTTP 200
  - `mode=daemon_unreachable`
  - `degraded=true`
  - `daemonReachable=false`
  - `testbenchReachable=false`
- `GET http://192.168.1.108:8044/api/v2/audio/routes`
  - HTTP 200
  - `mixer.available=false`
  - `mixer.running=false`
  - `audiblePathReady=false`
  - output user is daemon process `python -u -m reachy_mini.daemon.app.main ...`
- `GET http://192.168.1.108:8000/api/media/audio-mixer/status`
  - timed out after 6s
- `GET http://192.168.1.108:8000/health`
  - timed out after 6s

Robot-side SSH evidence:

- `whoami`: `pollen`
- `hostname`: `reachy-mini`
- Robot time: `2026-06-28T18:30:08+01:00`
- System load: `load average: 1.37, 1.03, 1.20`
- Process evidence:
  - daemon: pid `1404781`, `python -u -m reachy_mini.daemon.app.main --wireless-version --no-wake-up-on-start`, about `73%` CPU at sample time
  - control agent: pid `1405258`, `/opt/reachy-control-agent/.venv/bin/python -m reachy_control_agent.app`, about `7%` CPU
- Listening ports:
  - daemon process listens on `0.0.0.0:8000` and `0.0.0.0:8443`
  - control agent listens on `0.0.0.0:8044`
- System services:
  - `reachy-mini-daemon.service` loaded active running as a system service
  - `reachy-control-agent.service` loaded active running
  - no matching user services under `systemctl --user`
- Robot local HTTP:
  - `curl http://127.0.0.1:8000/api/media/audio-mixer/status` timed out after 4s
  - `curl http://127.0.0.1:8044/api/v2/health` returned HTTP 200 with `mode=daemon_unreachable`
- Robot daemon journal:
  - recent lines are mostly central relay / WebRTC signaling pongs and `setPeerStatus`
  - no useful line explains why local daemon API `:8000` times out

Interpretation: the daemon process and port exist, but daemon API requests are not completing. This is not just a PC network/firewall symptom because robot-local `127.0.0.1:8000` also times out.

## Main Content Inventory

| Audit id | UI item | Visible claim/state | Source | Finding |
| --- | --- | --- | --- | --- |
| OVERVIEW-SUMMARY-AGENT | Top summary card | `智能体 在线`, `3 个字段` | Agent snapshot/health | Partially correct: Agent health returns HTTP 200. But health is degraded, so `在线` alone hides the critical daemon failure. |
| OVERVIEW-SUMMARY-DAEMON | Top summary card | `DAEMON 已上报`, `运行: false` | Agent snapshot normalized daemon field | Misleading: daemon process and port exist, but daemon API times out locally and Agent says `daemonReachable=false`. `已上报` reads healthier than the evidence supports. |
| OVERVIEW-SUMMARY-MEDIA | Top summary card | `媒体 已上报`, `6 个字段` | Agent snapshot media/audio fields | Misleading: audio routes show `mixer.available=false`, `audiblePathReady=false`, and daemon mixer unavailable. |
| OVERVIEW-SUMMARY-SAFETY | Top summary card | `安全 无活动动作`, `0 个 daemon 动作` | `daemon.running_moves` via Agent snapshot | Not sufficient as safety assurance while daemon API is timing out. Needs source-specific degraded state. |
| OVERVIEW-DETAIL-TITLE | Detail panel title | `总览轮询已接入` | Overview controller state | Overstates readiness. The page is connected to Agent snapshot, but live stream is fallback and daemon is unreachable. |
| OVERVIEW-DETAIL-COPY | Detail panel text | `只读健康轮询，不发送控制命令` | Static copy | Contradiction: the same page displays real command buttons that POST to `/api/v2/commands`. |
| OVERVIEW-CONNECTION-PILL | Detail connection pill | `连接状态 · 轮询备用` | `ConnectionSummary.overall` | Needs stronger wording. Event log shows WebSocket 404, not a benign fallback. |
| OVERVIEW-RUNTIME-PILL | Detail/runtime pill | `运行态 · daemon 不可达` | `inferRuntimeMode(snapshot)` | Supported by Agent health and robot-local curl timeout. |
| OVERVIEW-YAW | Yaw card | `-` | pose extraction from snapshot | Correctly blank, but no reason is shown. |
| OVERVIEW-PITCH | Pitch card | `-` | pose extraction from snapshot | Correctly blank, but no reason is shown. |
| OVERVIEW-LATENCY | Latency card | `0ms`, source alternates `testbench.connection` or WebSocket exception | `snapshotToTrendPoint`/connection detail | Misleading: latency is shown as healthy-looking `0ms` while testbench and live WebSocket are failing. |
| OVERVIEW-SAFETY-PATH | Safety panel text | `Control Agent /api/v2/commands` | Static copy | Correct command path. |
| OVERVIEW-SAFETY-RUNTIME | Safety status pill | `运行态 · daemon 不可达` | `runtimeMode` | Correct and supported by robot evidence. |
| OVERVIEW-SAFETY-LAN | Safety warning pill | LAN/VPN port warning | Static copy | Correct warning; not a functional control. |
| OVERVIEW-COMMAND-STATUS | Command status pill | `命令 · 就绪` | `CommandState` + `agentOnline` | Wrong or incomplete. Agent is reachable but degraded, daemon is unavailable, and buttons can still send robot-affecting commands. |
| OVERVIEW-CONN-AGENT | Connection panel | `Agent 接口 · 部分在线` | `ConnectionSummary` | Correct enough; matches degraded Agent health. |
| OVERVIEW-CONN-LIVE | Connection panel | `实时流 · 轮询备用` | Live monitoring state | Too soft. Event log shows `/ws/v2/live` returns HTTP 404. |
| OVERVIEW-CONN-RUNTIME | Connection panel | `运行态 · 离线` | Runtime source mapped from daemonUnreachable | Conflicts with safety pill wording `daemon 不可达`; both are derived from the same condition but displayed as different states. |
| OVERVIEW-EVENT-LOG | Event log | repeated `Live WebSocket fallback ... HTTP status code: 404` | App event log | Useful evidence, but it is buried below the fold and repeats without a hard diagnostic summary. |

## Button / Control Audit

| Audit id | Label | Functional relevance | Handler / command | Current state | Click method | Actual result | Verdict |
| --- | --- | --- | --- | --- | --- | --- | --- |
| OVERVIEW-REFRESH | `刷新` | Target read-only Overview refresh | `_handleRefresh` -> `_overviewController.refresh(manual: true)`; media refresh only on Media page | Visible and enabled | Real app click via Computer Use at 01:26 | Top status changed to `连接状态 · 探测中`; timestamps updated; event log continued showing `Live WebSocket fallback ... HTTP 404`. After 8s top still showed `探测中` while content had updated. | Fail/inconclusive: click is wired, but completion state and error presentation are not reliable enough. |
| OVERVIEW-STOP-ALL | `停止全部` | Dangerous safety command | `buildStopAllCommand()` -> `safety.stop_all` POST `/api/v2/commands` | Visible; code enables when `agentOnline=true` even if daemon unreachable | Blocked unsafe | Not clicked. Could stop robot activity/services. Requires explicit live safety approval. | Blocked unsafe; UI lacks per-button reason in daemon-unreachable state. |
| OVERVIEW-DAEMON-START | `启动 daemon` | Service-changing command | `buildDaemonStartCommand()` -> `daemon.start` POST `/api/v2/commands` | Visible because `runtimeMode == daemonUnreachable`; code enables if Agent is online | Blocked unsafe | Not clicked. Robot evidence already says system `reachy-mini-daemon.service` is active and daemon process listens on port 8000, but daemon API times out. | Blocked/fail design: label suggests service is stopped, but evidence says process/service is running and unhealthy. |
| OVERVIEW-DEEP-STANDBY | `深度待机` | Dangerous robot/service state command | `buildDeepStandbyCommand(...)` -> `robot.deep_standby` POST `/api/v2/commands` | Visible; code enables unless runtime is deep standby and Agent is online | Blocked unsafe | Not clicked. Could stop app/testbench/processes depending sleep policy. | Blocked unsafe; enabled despite daemon-unreachable context. |
| OVERVIEW-MOTORS-ENABLE | `启用电机` | Dangerous motor command | `buildMotorModeCommand(enabled)` -> `motors.enable` POST `/api/v2/commands` | Visible; code enables when Agent online and not busy | Blocked unsafe | Not clicked. Could energize motors. | Blocked unsafe; enabled while runtime says daemon unreachable. |
| OVERVIEW-MOTORS-GRAVITY | `重力补偿` | Dangerous motor command | `buildMotorModeCommand(gravityCompensation)` -> `motors.gravity_compensation` POST `/api/v2/commands` | Visible; code enables when Agent online and not busy | Blocked unsafe | Not clicked. Could change motor behavior. | Blocked unsafe; enabled while runtime says daemon unreachable. |
| OVERVIEW-MOTORS-DISABLE | `禁用电机` | Dangerous motor command | `buildMotorModeCommand(disabled)` -> `motors.disable` POST `/api/v2/commands` | Visible; code enables when Agent online and not busy | Blocked unsafe | Not clicked. Could disable motors. | Blocked unsafe; no confirmation required in code. |
| OVERVIEW-RESUME | `唤醒机器人` | Expected only in deep standby | `buildResumeCommand(...)` -> `robot.resume` | Hidden because runtime is daemon unreachable, not deep standby | Not applicable | Hidden as designed for current state. | Not applicable. |

## State Source Matrix

| State | UI claim | App source | Robot source | Audit result |
| --- | --- | --- | --- | --- |
| Agent | `在线` / `部分在线` | `agent.health.ok`, `OverviewState.status` | Agent HTTP 200, `degraded=true` | Needs degraded-first display. |
| Daemon | `已上报`, `运行: false`, `daemon 不可达` | Agent snapshot and runtime inference | daemon process pid `1404781`, ports `8000/8443` listening, local API timeout | Contradictory: process exists but API unavailable. UI must say unhealthy/hung, not just start daemon. |
| Live stream | `轮询备用` | live monitor state | App event log `/ws/v2/live` HTTP 404 | Fallback due hard endpoint failure; should surface as error. |
| Runtime | `daemon 不可达` and `离线` | `RuntimeMode.daemonUnreachable` mapped differently in two panels | Agent health and local curl support daemon unreachable | Same condition has inconsistent labels. |
| Commands | `命令 · 就绪` | `agentOnline=true`, no busy/error | Agent degraded, daemon unavailable | Misleading. Command readiness must include daemon/target capability, or show per-command state. |
| Motors/safety | visible command buttons | `SafetyControlsPanel._canExecute` | No live command clicked; daemon API unhealthy | Cannot pass; unsafe to click without explicit approval. |

## Defects

### OVERVIEW-DEF-001: Overview says read-only but displays real control commands

Evidence:

- Visible text: `当前页面通过 Control Agent snapshot 做只读健康轮询，不发送控制命令。`
- Same page displays `停止全部`, `启动 daemon`, `深度待机`, `启用电机`, `重力补偿`, `禁用电机`.
- Code: `OverviewPage` embeds `SafetyControlsPanel` in the Overview main content.

Required fix:

- Either change the copy to say the page has a read-only status area plus a command panel, or move command controls out of the read-only Overview section.

### OVERVIEW-DEF-002: `命令 · 就绪` ignores daemon-unreachable and degraded Agent state

Evidence:

- UI shows `运行态 · daemon 不可达`.
- UI also shows `命令 · 就绪`.
- Agent health returns `degraded=true`, `daemonReachable=false`.
- Code: `_CommandStatus` only checks `agentOnline`, busy, last error, and last success.

Required fix:

- Command status must reflect degraded dependencies and target capability.
- In this state it should not say ready. It should say a hard state such as `命令受限 · daemon 不可达` and each enabled command needs a reason.

### OVERVIEW-DEF-003: Dangerous controls are enabled by Agent reachability, not by command-specific readiness

Evidence:

- `_canExecute` returns true for most commands when `agentOnline=true`, not busy, and not deep standby.
- `agentOnline` is true when `agent.health.ok` is true even if `degraded=true`.
- Current robot evidence says daemon API times out locally.

Required fix:

- Build a command capability model from Agent command metadata/runtime state.
- Disable or explicitly gate motor/service commands when daemon is unhealthy unless the command is specifically designed for daemon recovery.
- Disabled buttons must display concrete reasons.

### OVERVIEW-DEF-004: `启动 daemon` label is misleading when daemon service/process is already active

Evidence:

- UI shows `启动 daemon`.
- Robot evidence:
  - system `reachy-mini-daemon.service` is active running
  - daemon process pid `1404781` is running
  - ports `8000` and `8443` are listening
  - local daemon API `:8000` times out

Required fix:

- Distinguish `daemon stopped`, `daemon process running but API hung`, and `daemon API unhealthy`.
- Do not present a generic `启动 daemon` action when the actual state is hung/unresponsive.

### OVERVIEW-DEF-005: Connection state labels are inconsistent across the same page

Evidence:

- Top bar: `连接状态 · 探测中`
- Detail panel: `连接状态 · 轮询备用`
- Safety panel: `运行态 · daemon 不可达`
- Connection panel: `Agent 接口 · 部分在线`, `实时流 · 轮询备用`, `运行态 · 离线`

Required fix:

- Use one state-source model and render the same condition consistently.
- Show composite summary plus source-specific diagnostics, not conflicting labels.

### OVERVIEW-DEF-006: Live WebSocket failure is downplayed as fallback

Evidence:

- Event log repeats: `/ws/v2/live?...` was not upgraded to websocket, HTTP status code `404`.
- UI labels it as `轮询备用`.

Required fix:

- Treat 404 as a hard route/contract error, not normal fallback.
- Show endpoint, status code, and affected features near the status pill.

### OVERVIEW-DEF-007: Latency card shows `0ms` while its source is failed/degraded

Evidence:

- UI shows latency `0ms`.
- Nearby status shows `部分在线 · testbench.connection`.
- Event log shows live WebSocket 404.

Required fix:

- Do not render `0ms` as healthy when the source is failed or fallback.
- Render unavailable/error with source-specific reason.

### OVERVIEW-DEF-008: Audit instrumentation is weak

Evidence:

- Flutter terminal log only shows VM Service 503 retries.
- Useful app events are only visible inside the UI and only the latest rows are shown.
- Robot daemon journal does not expose why `127.0.0.1:8000` times out.

Required fix:

- Persist structured app event logs to a file during debug/audit runs.
- Add daemon health timeout logging around the Agent's daemon probes.
- Add a visible correlation id for command clicks and probe windows.

## Fallback Audit

No runtime fallback path was introduced or used.

- No `bluealsa-aplay` bypass.
- No PipeWire bypass.
- No Flutter direct Bluetooth playback path.
- No SDK bridge or alternate robot-control path.
- No service restart or `daemon.start` was clicked.
- No destructive `media.audio_mixer.clear` or recovery command was invoked.

The only real app action was `刷新`, which is intended as a read-only Agent snapshot poll.

## Next Tests

1. Add/fix UI state model before more live command clicking:
   - command readiness must include Agent degraded state, daemon API health, command-specific capability, and disabled reason.
2. Add a daemon-hung state:
   - process active + port listening + HTTP timeout must not be shown as simply `启动 daemon`.
3. Add a safe command dry-run/capability endpoint in Agent:
   - audit can verify command availability without moving motors or stopping services.
4. After fixes, rerun this same Overview audit:
   - open real app
   - capture app event log
   - capture Agent/daemon/robot logs
   - click `刷新`
   - only click dangerous controls after explicit physical safety approval.

