# After-fix live audit: Overview daemon restart recovery UI

Date: 2026-06-30
Target app: build/windows/x64/runner/Debug/reachy_mini_flutter.exe
Skill workflow: reachy-functional-audit + computer-use
Control path: real Windows app click in Overview content area; REST/SSH used only for read evidence.

## Click path
- Selected Reachy Mini Control window with Computer Use.
- Scrolled Overview Safety panel into view.
- Clicked `重启 daemon` in the real app content area.
- Confirmation dialog appeared and was captured in `afterfix-confirm-daemon-restart.png`.
- The dialog confirm button was not exposed in accessibility text; coordinate click initially missed, then a real Computer Use double click on the visible `发送` button triggered the command.
- UI snack bar displayed `重启 daemon 已发送`.

## UI result
- `afterfix-postsend-t00.png`, `t02`, `t05`, `t10`, and `t20` show a stable recovery layout.
- No global `旧数据` banner/card/row appeared or disappeared during the recovery window.
- Top connection pill, sidebar, Safety panel, Agent interface row, and runtime row use fixed inline recovering indicators.
- Safety controls are disabled with `服务恢复中，控制暂不可用` during recovery.
- Computer Use accessibility text stayed stale during Flutter repaint and still reported older `部分在线/运行中` text; screenshots and Flutter/app logs are the reliable UI evidence for this run. Flutter emitted repeated `accessibility_bridge.cc Failed to update ui::AXTree` messages in `flutter-run.log`.

## Machine evidence
- SSH read evidence in `afterfix-post-ssh-state.txt` shows:
  - `reachy-control-agent.service`: active, PID 973.
  - `reachy-mini-daemon.service`: active, ExecMainPID 31852.
  - daemon process command: `python -u -m reachy_mini.daemon.app.main --wireless-version --no-wake-up-on-start`.
  - daemon status: `state=running`, `media_released=false`, `motor_control_mode=disabled`.
- Agent v2 read evidence via `http://192.168.1.108:8044`:
  - `afterfix-post-agent8044-snapshot.json`: ok=true, robot state running, motor_control_mode disabled, media available true, media released false, running moves 0.
  - `afterfix-post-agent8044-machine-logs.json`: v2 logs and snapshot polling returned 200 OK during recovery.
- Direct daemon API evidence via `http://192.168.1.108:8000`:
  - `afterfix-post-robot-daemon-status.json`: daemon status running and media_released=false.

## Verdict
- UI flicker issue: fixed for the tested daemon restart path. The page no longer inserts/removes the global stale-data banner, and recovery is represented by fixed inline indicators.
- Command path: real UI click triggered daemon restart; daemon PID changed from earlier baseline PID 20488 to 31852.
- Physical observation: not available in this run, so this remains `machine-evidence-only` rather than a full physical pass.
