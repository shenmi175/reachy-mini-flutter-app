# Overview Safety Live Audit - 2026-06-29

Evidence directory: `audit-evidence/live-overview-safety-audit-20260629-224953`

## Scope

Target: Overview page content area, Safety panel controls.

Acceptance question: after the deep-standby/runtime-state fixes, do the real Overview Safety controls execute through the Flutter UI and produce matching Agent/daemon/robot state?

Rules applied:

- Real Flutter Windows app opened: `Reachy Mini Control`.
- Each target control was clicked in the Overview content area.
- REST/SSH were used only for read-only evidence collection, not fallback control.
- No human physical/audio observer was available, so no control row is marked `pass`; matching machine evidence is recorded as `machine-evidence-only`.
- `motors.gravity_compensation` is retired and expected to be absent.

## UI Surface

Opened via `flutter run -d windows`.

Evidence:

- `flutter-run.log`
- `ui-00-initial.json`
- `ui-01-resume-dialog.json`
- `ui-02-after-resume.json`
- `ui-03-after-stop-all.json`
- `ui-04-enable-dialog.json`
- `ui-04-after-enable.json`
- `ui-05-after-disable.json`
- `ui-06-deep-standby-dialog.json`
- `ui-06-after-deep-standby.json`
- `ui-07-resume-dialog.json`
- `ui-07-after-resume.json`
- `ui-08-after-final-disable.json`

## Button Inventory

| Audit id | Label | Content target | Visibility/state observed | Command id | Result |
| --- | --- | --- | --- | --- | --- |
| OVR-RESUME-1 | `唤醒机器人` | yes | Visible in initial deep standby | `robot.resume` | clicked and confirmed |
| OVR-STOP-ALL | `停止全部` | yes | Visible in active and deep standby | `safety.stop_all` | clicked |
| OVR-ENABLE | `启用电机` | yes | Visible after resume, hidden during deep standby | `motors.enable` | clicked and confirmed |
| OVR-DISABLE | `禁用电机` | yes | Visible after resume, hidden during deep standby | `motors.disable` | clicked, no confirmation |
| OVR-DEEP-STANDBY | `深度待机` | yes | Visible while active, hidden during deep standby | `robot.deep_standby` | clicked and confirmed |
| OVR-RESUME-2 | `唤醒机器人` | yes | Visible after deep standby | `robot.resume` | clicked and confirmed |
| OVR-FINAL-DISABLE | `禁用电机` | cleanup target | Visible after final resume | `motors.disable` | clicked |
| OVR-GRAVITY | `重力补偿` | retired | Not visible | removed | expected absence |

## State Source Matrix

| Source | Deep standby evidence | Active/resumed evidence | Notes |
| --- | --- | --- | --- |
| UI runtime pill | `运行态 · 深度待机` | `运行态 · 运行中` | Correct after fix. |
| UI Safety panel | only `停止全部` + `唤醒机器人` | `停止全部`, `深度待机`, `启用电机`, `禁用电机` | Correct visibility gating. |
| Agent snapshot | `media.released=true`, motor `disabled` | `media.released=false`, motor `enabled` after resume | Resume intentionally enables motors. |
| Daemon status | `state=running`, `media_released=true` | `media_released=false` | `running` must not override released media. |
| Daemon media | `released=true`, `available=false` | `released=false`, `available=true` | Matches UI runtime mode. |
| Daemon mixer | `activeSources=0` after deep standby | `activeSources=0` after resume | UI had one stale display during transition; fixed below. |
| Volume | `0` after deep standby | `60` after resume | Matches destructive side effect and recovery. |
| Motors | `disabled` after disable/deep standby/final cleanup | `enabled` after resume/enable | Final state restored to disabled. |
| Running moves | empty throughout | empty throughout | `safety.stop_all` verified no running daemon moves. |

## Click And Effect Audit

| Audit id | UI execution | Expected robot effect | Actual machine evidence | Physical observer | Verdict |
| --- | --- | --- | --- | --- | --- |
| OVR-RESUME-1 | clicked `唤醒机器人`, confirmed `发送` | media acquired, volume restored, wake path active | `mediaReleased=false`, `mediaAvailable=true`, `outputVolume=60`, motors `enabled` | not available | machine-evidence-only |
| OVR-STOP-ALL | clicked `停止全部` | running moves stop | running moves empty; motors remained `enabled` | not available | machine-evidence-only |
| OVR-ENABLE | clicked `启用电机`, confirmed `发送` | motor mode `enabled` | Agent snapshot and daemon motors both `enabled` | not available | machine-evidence-only |
| OVR-DISABLE | clicked `禁用电机` | motor mode `disabled` | Agent snapshot and daemon motors both `disabled` | not available | machine-evidence-only |
| OVR-DEEP-STANDBY | clicked `深度待机`, confirmed `发送` | media released, mixer clear, volume 0, motors disabled, wake entry visible | UI showed deep standby + wake; daemon `media_released=true`, media unavailable, mixer `activeSources=0`, volume `0`, motors `disabled` | not available | machine-evidence-only |
| OVR-RESUME-2 | clicked `唤醒机器人`, confirmed `发送` | media acquired, volume restored, active controls visible | UI returned to active controls; media available, volume `60`, motors `enabled` | not available | machine-evidence-only |
| OVR-FINAL-DISABLE | clicked `禁用电机` | final safe motor state | motors `disabled`, running moves empty | not available | machine-evidence-only |

## Findings And Fixes

| Defect id | Finding | Evidence | Fix |
| --- | --- | --- | --- |
| OVR-SAFETY-001 | Agent `/api/v2/health` reported `mode=active` while daemon status had `media_released=true`. | `00-before-resume.json`, `06-after-deep-standby.json` | `health.py` now treats `state=standby/deep_standby/stopped`, `media_released=true`, or nested `media.released=true` as `deep_standby`; added health service test. |
| OVR-SAFETY-002 | UI media card briefly showed `活动音源: 1` after deep standby even though daemon mixer read-only evidence showed `activeSources=0`. | `ui-06-after-deep-standby.json`, `06-after-deep-standby.json` | Overview summary now marks older mixer source counts as `activeSources: stale` when newer media state is released, while preserving fresh non-zero counts so real mixer-clear failures remain visible; added Flutter tests. |

## Fallback Audit

- No `robot.resume`, motor, media, Bluetooth, mixer, or volume REST/SSH fallback control was used.
- REST endpoints were read-only evidence probes only.
- SSH was used for read-only process, Bluetooth, and journal evidence only.
- No `bluealsa-aplay`, PipeWire, direct Bluetooth playback, or alternate robot-control path was introduced.

## Verification

- `flutter analyze`: passed, `No issues found`.
- `flutter test test/services/monitoring/runtime_mode_test.dart test/features/overview/overview_summary_test.dart test/services/commands/reachy_command_models_test.dart test/widget_test.dart`: 37 tests passed.
- `python -m unittest agent/reachy-control-agent/tests/test_health_service.py agent/reachy-control-agent/tests/test_command_route_service.py agent/reachy-control-agent/tests/test_command_owner_services.py`: 13 tests passed.

## Residual Risk

Because no human observer confirmed sound, motor holding, or visible robot reaction, this audit cannot mark the live controls `pass`. The current evidence supports `machine-evidence-only` for the command/UI/daemon state chain and confirms the final machine state was restored to motors `disabled`.
