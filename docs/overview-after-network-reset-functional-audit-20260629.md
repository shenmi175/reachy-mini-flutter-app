# Overview functional audit after network reset

Date: 2026-06-29  
Target: Flutter Windows app, Overview page, robot `192.168.1.108`  
Skill: `reachy-functional-audit`  
Run type: live app audit with one real low-risk motor command from the Overview Safety panel

## Scope

Functional question: after the user reset the network, does the Overview page truthfully reflect robot state, and do its visible controls dispatch to the robot with observable app, backend, daemon, and robot-side evidence?

This run stayed on the Overview page. I did not treat sidebar navigation as functional proof. I clicked only:

- `刷新`
- `禁用电机` from the Overview Safety panel

I did not click `停止全部`, `深度待机`, `启用电机`, or `重力补偿` because they can stop services, change standby state, or energize motors. They are inventoried below as visible controls, but are not marked passed.

## Evidence index

| Evidence | Path / source | Notes |
| --- | --- | --- |
| Pre-click robot/backend baseline | `audit-evidence/overview-after-network-reset-before-20260629-204930.json` | Agent/daemon reachable, testbench failed, motors disabled. |
| Post-click robot/backend evidence | `audit-evidence/overview-after-network-reset-after-motors-disable-20260629-205358.json` | Contains Agent command journal, daemon status, motors status, process load. Nested `agent.snapshot` body is truncated by the collection script, so it is not fully re-parseable. |
| Supplemental current state | `audit-evidence/overview-after-network-reset-current-state-20260629-205927.json` | Re-parsed live state: daemon running, motors disabled, testbench unavailable, yaw/pitch values present. |
| Flutter UI screenshot | `audit-evidence/overview-after-network-reset-ui-20260629-205817.png` | Captured Flutter `Reachy Mini Control` window. Right side is partially off-screen, but the target Overview page is visible. |
| Flutter terminal log file | `audit-flutter-overview-reset-20260629-205006.log` | File exists but is 0 bytes. This is an app-run instrumentation gap. |
| Robot command log | Post-click evidence, `agent_journal_after` | `POST /api/v2/commands HTTP/1.1` returned `200 OK` at robot local time 13:53:10. |
| Robot daemon log | Post-click evidence, `daemon_journal_after` | Daemon continued serving status/motor/media endpoints after the click. |

## UI surface evidence

Opened app surface:

- Process: `build/windows/x64/runner/Debug/reachy_mini_flutter.exe`
- Window title: `Reachy Mini Control`
- Page: `总览`
- Screenshot: `audit-evidence/overview-after-network-reset-ui-20260629-205817.png`

Important environment observation:

- There were two running `reachy_mini_flutter` processes with title `Reachy Mini Control`.
- There was also an older `D:\reachy-mini-control.exe` process with title `Reachy Mini`.
- This multi-instance state is a real audit risk because visible state and logs can be confused across app instances.

## Robot/backend baseline

Before clicking:

- Agent health: HTTP 200, `ok=true`, `degraded=true`.
- Agent issue: `testbench: All connection attempts failed`.
- `daemonReachable=true`, `testbenchReachable=false`.
- Agent snapshot: robot `state=running`, `ready=false`, `motor_control_mode=disabled`.
- Daemon status: `state=running`, backend `ready=false`, `motor_control_mode=disabled`, `error=null`.
- Daemon motors: `{"mode":"disabled"}`.
- Audio mixer: `running=false`, no sources, `activeSources=0`, no last error.
- SSH: `pollen@192.168.1.108` worked with `C:\Users\99299\.ssh\reachy_mini_ed25519`.
- Robot process load after click: daemon about 39.8% CPU, Agent about 25.9% CPU in the sampled `ps` output; transient `bluetoothctl` and `ps` rows showed 100% because they were the measurement commands.

Supplemental current state after the audit:

- Agent still `degraded=true` only because testbench is unreachable.
- Snapshot still reports robot `running`, `ready=false`, `motorControlMode=disabled`.
- Snapshot reports pose values: `yaw=0.015312181122364335`, `pitch=0.48110429036974844`.
- Daemon still `running`, motors still `disabled`.

## Main-content inventory

| Audit id | Page item | Visible claim | Source checked | Result |
| --- | --- | --- | --- | --- |
| OVR-CARD-AGENT | Top Agent card | `在线`, `3 个字段` | Agent health/snapshot HTTP 200 | Mostly correct, but global page still reports polling fallback because another source fails. |
| OVR-CARD-DAEMON | Top Daemon card | `运行中`, `状态: running, 运行: true` | Daemon status HTTP 200 | Correct. |
| OVR-CARD-MEDIA | Top Media card | `已上报`, `3 个字段` | Daemon media/audio mixer | Too vague. Mixer has no active source and no audible path; the card does not tell the user media is not actually playing. |
| OVR-CARD-SAFETY | Top Safety card | `无活动动作` | Daemon running moves / testbench continuous move | Partially correct for daemon move count. It does not surface that `gpio-shutdown-daemon.service` was failed in baseline service inspection. |
| OVR-DETAIL-COPY | Overview detail text | `只读健康轮询，不发送控制命令` | UI contains Safety command buttons and executed `motors.disable` | Contradiction. The page does send control commands from the same screen. |
| OVR-STATUS-CONNECTION | Detail status pill | `连接状态 · 轮询备用` | Agent/daemon OK, testbench failed, live WS fallback 404 | Misleading. It mixes optional failed sources with robot availability. |
| OVR-STATUS-RUNTIME | Detail status pill | `运行态 · 运行中` | Daemon status | Correct. |
| OVR-METRIC-YAW | Yaw metric | `-` | Agent snapshot pose yaw is present | Fail: UI is not reading/mapping available pose value. |
| OVR-METRIC-PITCH | Pitch metric | `-` | Agent snapshot pose pitch is present | Fail: UI is not reading/mapping available pose value. |
| OVR-METRIC-LATENCY | Latency metric | sometimes `0ms testbench.connection` | testbench unreachable; Agent/daemon reachable | Misleading. A failed optional endpoint should not become a green-looking 0ms metric. |
| OVR-CONNECTION-PANEL | Connection panel | `Agent 接口 · 部分在线`, `实时流 · 轮询备用`, `运行态 · 在线` | Health, WebSocket event log, daemon status | The pieces are individually explainable, but the combined user meaning is unclear. It looks like the robot is both partially online and online. |
| OVR-EVENT-LOG | Event log | Repeated live WebSocket fallback 404; snapshot polling failed `testbench.connection` | Visible app event log | Useful, but it is not promoted into the top cards in a way that tells the user what can still be controlled safely. |

## Button inventory

| Audit id | Button | State observed | Handler/command | Real UI click | Verdict |
| --- | --- | --- | --- | --- | --- |
| OVR-REFRESH | `刷新` | Visible in top bar | Manual Overview refresh / Agent snapshot poll | Clicked | Dispatch works. Event log reported one failed endpoint: `testbench.connection`. Page remains degraded. |
| OVR-STOP-ALL | `停止全部` | Visible in Safety panel | `ReachyCommandId.stopAll` | Not clicked | Unsafe/destructive in a page audit. Needs a dedicated stop-all audit window. Not passed. |
| OVR-START-DAEMON | `启动 daemon` | Hidden while daemon is running | `ReachyCommandId.daemonStart` | Not applicable | Correctly hidden for active daemon. Needs separate offline-daemon audit. |
| OVR-DEEP-STANDBY | `深度待机` | Visible | `ReachyCommandId.deepStandby` | Not clicked | Unsafe/destructive without a dedicated standby/recovery audit. Not passed. |
| OVR-RESUME | `唤醒机器人` / resume | Hidden because runtime is not deep standby | `ReachyCommandId.resume` | Not applicable | Visibility is plausible, but the page no longer makes its relationship to daemon startup obvious. Needs state-machine review. |
| OVR-ENABLE-MOTORS | `启用电机` | Visible | `ReachyCommandId.motorsEnable` | Not clicked | Could energize motors. Needs explicit physical safety observation. Not passed. |
| OVR-GRAVITY | `重力补偿` | Visible | `ReachyCommandId.motorsGravityCompensation` | Not clicked | Could energize/alter motor behavior. Needs explicit physical safety observation. Not passed. |
| OVR-DISABLE-MOTORS | `禁用电机` | Visible | `ReachyCommandId.motorsDisable` / motor mode `disabled` | Clicked through real Flutter UI | Pass for command chain. Agent logged command POST 200 and daemon motors remained `disabled`, matching the expected no-motion effect. Physical human observation was not available, so record no additional pass claim beyond machine evidence. |

## Real control timeline

| Time | Action | App evidence | Robot/backend evidence | Result |
| --- | --- | --- | --- | --- |
| 20:49:34 local | Baseline | Overview page open, showing degraded/polling fallback state | Agent/daemon reachable, motors disabled, testbench failed | Baseline captured. |
| ~20:51 local | Click `刷新` | Event log: `Agent snapshot 轮询完成，1 个接口失败：testbench.connection` | Agent/daemon still reachable | Refresh works, but page remains degraded. |
| ~20:53 local / 13:53:10 robot | Click `禁用电机` | Event log: `Command sent: motors.disable`, then `Command completed: motors.disable` | Agent journal: `POST /api/v2/commands HTTP/1.1` 200 OK. Daemon motors after click: `{"mode":"disabled"}` | Control chain worked for this low-risk command. Expected robot effect is no movement because motors were already disabled. |
| 20:59:30 local | Supplemental state read | Not a UI click | Current state still motor `disabled`, daemon running, testbench failed | Confirms no unexpected motor state change. |

## State-source matrix

| State question | UI claim | Agent/daemon evidence | Verdict |
| --- | --- | --- | --- |
| Is the robot reachable? | Mixed: `在线`, `轮询备用`, `部分在线` | Agent and daemon HTTP 200; testbench failed | UI over-collapses optional failures into global uncertainty. |
| Is daemon running? | `DAEMON 运行中` | Daemon status `state=running` | Correct. |
| Are motors enabled? | Safety panel allows motor controls; runtime says running | Daemon motors `disabled`; snapshot `motor_control_mode=disabled` | Correctly disabled before/after `禁用电机`, but Overview does not present motor mode prominently. |
| Is pose available? | Yaw/Pitch show `-` | Snapshot pose contains yaw/pitch values | Incorrect mapping or extraction. |
| Is media actually active/audible? | Media card says `已上报` | Mixer stopped, no sources, activeSources 0 | UI claim is too weak for debugging media. |
| Is live stream healthy? | `轮询备用`; event log says WebSocket fallback 404 | Agent/daemon HTTP OK, live WS `/ws/v2/live` returns 404 | Live stream route/status remains broken or misconfigured. |

## Defects

| Defect id | Severity | Finding | Evidence | Recommendation |
| --- | --- | --- | --- | --- |
| OVR-AUDIT-001 | High | Overview page says it is read-only, but the same page contains and dispatches robot control commands. | `禁用电机` was clicked and Agent logged `POST /api/v2/commands` 200. | Replace copy with explicit split: status polling is read-only, Safety panel sends commands. |
| OVR-AUDIT-002 | High | Pose metrics are broken: UI shows `Yaw -` and `Pitch -` while Agent snapshot contains pose values. | Supplemental state file shows yaw/pitch numeric values. Screenshot shows Yaw as `-`. | Fix Overview pose extraction from Agent snapshot view and add a test with the current snapshot shape. |
| OVR-AUDIT-003 | High | Global connection state is confusing after network reset. The robot is controllable, but UI still presents `轮询备用`/`部分在线` because testbench/live stream fail. | Health: daemon reachable true, testbench reachable false; real motor command succeeded. | Separate robot-control availability from optional testbench/live-stream availability. |
| OVR-AUDIT-004 | Medium | Live WebSocket fallback repeatedly reports HTTP 404, but Overview does not identify the broken route/action clearly. | Visible event log: `Live WebSocket fallback ... HTTP status code: 404`. | Surface the exact live endpoint and expected fallback behavior in diagnostics, not just event log. |
| OVR-AUDIT-005 | Medium | Media card says only `已上报 3 个字段`, which does not help with the current Bluetooth/audio failure. | Mixer has no sources and no audible path; audio diagnostics earlier reported no active Bluetooth stream. | Show media route health: mixer running, source count, active source, audible path, last error. |
| OVR-AUDIT-006 | Medium | Multiple app instances were running during audit, including two Flutter windows and an older control executable. | `Get-Process` showed two `reachy_mini_flutter` and one `reachy-mini-control.exe`. | Add single-instance guard or visible instance/session id; otherwise users and audits can inspect the wrong window. |
| OVR-AUDIT-007 | Medium | Flutter terminal log captured for this audit is empty. | `audit-flutter-overview-reset-20260629-205006.log` length is 0. | Add durable app-side audit logging for commands and polling failures. |
| OVR-AUDIT-008 | Low | Post-click evidence collector truncated nested response bodies, making `agent.snapshot` not fully re-parseable. | PowerShell `ConvertFrom-Json` failed on nested snapshot body at 6000/7000 chars. | Store parsed summaries plus raw full response separately; do not truncate command evidence needed for later validation. |
| OVR-AUDIT-009 | Low | Safety card does not surface non-command service issues such as failed `gpio-shutdown-daemon.service`. | Baseline service inspection reported that service failed; Overview safety card says no active actions. | Decide whether this service belongs in Overview safety health; if yes, include it explicitly. |

## Fallback audit

- Intended path used: real Flutter Windows UI -> Overview Safety panel -> Agent `/api/v2/commands` -> daemon motor state.
- Fallback paths not used: no direct daemon command replacement, no SDK bridge, no SSH motor command, no alternate app, no service restart, no media/audio fallback.
- Direct HTTP/SSH reads were evidence probes only. They did not replace the UI click.
- Failure surface observed: testbench/live failures appear in the event log and degraded status, but the top-level state model is not clear enough.
- Missing evidence: no human physical observation of the robot during the `禁用电机` click. Because the robot was already in disabled mode, expected physical reaction was no movement; machine state matched that expectation.

## Next tests

1. Close duplicate app instances and re-run a single-window Overview audit.
2. Add an app-side command audit log that records command id, payload, response, and visible button source.
3. Fix pose extraction, then rerun Overview with the same Agent snapshot shape and verify Yaw/Pitch show numeric values.
4. Split global status into `Robot control`, `Testbench`, `Live stream`, and `Media mixer` instead of one mixed partial-online state.
5. Run dedicated control audits for `停止全部`, `深度待机`, `启用电机`, and `重力补偿` only with physical safety observation and before/after robot reaction recording.
