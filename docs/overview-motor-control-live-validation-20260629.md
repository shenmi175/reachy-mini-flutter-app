# Overview Motor Control Live Validation

Date: 2026-06-29 20:27-20:33 Asia/Shanghai

Skill used: `reachy-functional-audit` after updating it to require real UI control execution for control audits.

Target: Overview page -> Safety panel -> motor control command `禁用电机` (`motors.disable`).

Acceptance question: Can the Overview page execute a real motor control command through the app UI, and do frontend logs, Agent/backend state, robot logs/state, and machine reaction agree?

Verdict: fail/unavailable. The app was opened and the target control area was clicked, but the UI was in `命令 · API 离线` state and the motor buttons were disabled. No real `motors.disable` command was dispatched. Agent HTTP, daemon HTTP, and SSH command/log collection timed out before and after the click. TCP ports were open, so the problem is not simple network absence; services are accepting connections but not responding.

## Skill Changes Validated

The local `reachy-functional-audit` skill was updated before this run:

- control audits require a real app/browser control action, not just code or REST probes
- motor-control audits require at least one real UI motor command attempt plus before/after app, backend, robot, and reaction evidence
- direct API/SSH commands are evidence probes only, not fallback control paths
- if backend/daemon/API is offline and the target UI control is disabled, the verdict is `fail/unavailable`, not `pass`
- `blocked` is reserved for physical safety or evidence-access conditions, not ordinary app/backend failure

Validation:

- `quick_validate.py C:\Users\99299\.codex\skills\reachy-functional-audit` returned `Skill is valid!`

## Evidence Files

- Flutter log: `E:\develop\reachy_mini_flutter\audit-flutter-motor-20260629-202748.log`
- Before evidence: `E:\develop\reachy_mini_flutter\audit-evidence\motor-before-20260629-202855.json`
- After evidence: `E:\develop\reachy_mini_flutter\audit-evidence\motor-after-disabled-click-20260629-203125.json`

## UI Evidence

Real Windows app:

- Window title: `Reachy Mini Control`
- Process: `E:\develop\reachy_mini_flutter\build\windows\x64\runner\Debug\reachy_mini_flutter.exe`

Before click, visible Overview state:

- `智能体 离线 request timed out after 5000ms`
- `DAEMON 离线 未请求`
- `媒体 未知 未请求`
- `安全 无活动动作 未请求`
- Safety panel:
  - `运行态 · daemon 不可达`
  - buttons visible: `停止全部`, `启动 daemon`, `深度待机`, `启用电机`, `重力补偿`, `禁用电机`
  - command status: `命令 · API 离线`
  - buttons were greyed/disabled in the screenshot
- Connection panel:
  - `Agent 接口 · 离线`
  - `实时流 · 轮询备用`
  - `运行态 · 离线`
- Event log:
  - `Agent snapshot 轮询完成，2 个接口失败：agent.health, agent.snapshot`

Control attempt:

- UI target clicked: `禁用电机` button area in Overview Safety panel
- Expected if usable: app dispatches `motors.disable` to `POST /api/v2/commands`, shows command running/completed/failed, Agent logs command route, robot motor mode changes or rejects with a structured error
- Actual: no command dispatch was visible; no snackbar or command log appeared; UI remained `命令 · API 离线`

## Frontend Log Evidence

Flutter terminal:

- App built and launched.
- VM Service failed with HTTP 503:
  - `WebSocketException: Connection to 'http://127.0.0.1:50387/Rc79BW8eh94=/ws#' was not upgraded to websocket, HTTP status code: 503`
- No structured app command log was emitted to terminal.

Frontend instrumentation defect:

- The actual command-dispatch decision is only visible through UI state/event log; there is no durable app-side log showing "button disabled, command not dispatched".

## Backend And Robot Evidence

Before click:

- `GET /api/v2/health` timed out after about 6s
- `GET /api/v2/snapshot` timed out after about 6s
- `GET /api/v2/commands` timed out after about 6s
- `GET /api/daemon/status` timed out after about 6s
- `GET /api/motors/status` timed out after about 6s
- `GET /api/media/audio-mixer/status` timed out after about 6s
- SSH to `pollen@192.168.1.108` timed out during banner exchange

After click:

- `GET /api/v2/health` timed out after about 5s
- `GET /api/v2/snapshot` timed out after about 5s
- `GET /api/motors/status` timed out after about 5s
- SSH still timed out during banner exchange
- Agent and daemon journal windows could not be collected because SSH could not complete banner exchange

Additional network probe after the failure:

- ICMP ping succeeded to `192.168.1.108`
- TCP port checks succeeded for `22`, `8000`, `8044`, and `8443`

Interpretation:

- The robot is reachable at the network layer.
- Key TCP services are accepting connections.
- SSH/HTTP services do not complete protocol responses.
- This points to service hang, overload, or event-loop starvation rather than simple disconnected network.

## Audit Row

| Audit id | Control | Command | UI state | Control execution | Backend result | Robot result | Verdict |
| --- | --- | --- | --- | --- | --- | --- | --- |
| OVERVIEW-MOTOR-DISABLE-LIVE-20260629 | `禁用电机` | `motors.disable` via `POST /api/v2/commands` | Visible but disabled; `命令 · API 离线` | Real app click on disabled button area at about 20:31; no dispatch observed | Agent health/snapshot timed out before and after; no command response | SSH and daemon/motor endpoints timed out; no motor mode read possible | fail/unavailable |

## Defects Found

### MOTOR-AUDIT-DEF-001: Control chain unavailable while TCP ports are open

The robot responds to ping and TCP connect on `22`, `8000`, `8044`, and `8443`, but SSH banner and HTTP requests time out. This is a service responsiveness failure, not a simple IP reachability failure.

### MOTOR-AUDIT-DEF-002: UI cannot execute motor control and lacks a durable app log for the rejected click

The UI correctly shows `命令 · API 离线` and disables motor buttons, but the app does not persist a clear log line such as `motors.disable not dispatched: Agent API offline`.

### MOTOR-AUDIT-DEF-003: Motor mode cannot be observed when daemon is hung

`/api/motors/status` timed out and SSH could not collect robot logs. The audit cannot verify motor state or physical reaction. This is a machine observability failure.

### MOTOR-AUDIT-DEF-004: Overview still mixes control UI with read-only wording

The page still says it performs read-only snapshot polling while showing real control buttons. This remains misleading.

## Fallback Audit

No fallback control path was used.

- Did not call `POST /api/v2/commands` directly as a substitute for the disabled UI button.
- Did not use SSH to change motor state.
- Did not use SDK bridge or any alternate robot-control path.
- Did not restart daemon, Agent, or services.
- Did not click `启动 daemon`, `启用电机`, `重力补偿`, `深度待机`, or `停止全部`.

Failure was surfaced as `fail/unavailable`: the requested motor control cannot currently be executed from the app UI.

## Required Next Step

Before any meaningful motor-control success test, restore service responsiveness:

1. Collect local robot load and service logs through a working shell session, or physically/externally restart only the hung service if approved.
2. Verify `GET http://192.168.1.108:8044/api/v2/health` returns quickly.
3. Verify `GET http://192.168.1.108:8000/api/motors/status` returns quickly or fails with a structured error.
4. Reopen the app, confirm motor buttons are enabled, then click `禁用电机` and capture before/after UI, backend, robot logs, and motor mode.

