# Daemon Restart Flicker Audit - 2026-06-30

## Scope

- Skill path used: `reachy-functional-audit`.
- Windows UI automation used: Computer Use, targeting `reachy_mini_flutter.exe` window `Reachy Mini Control`.
- Control path: real Overview safety panel `重启 daemon` button and confirmation dialog only.
- REST/SSH were used only as read evidence probes. No REST/SSH fallback control was used.

## Baseline

- Before click, Agent health and snapshot were reachable through `http://127.0.0.1:8042`.
- UI showed `连接状态 · 部分在线`, `运行态 · 运行中`; only `testbench.connection` was confirmed failed.
- Evidence: `before-agent-health.json`, `before-agent-snapshot.json`, `computeruse-before-daemon-restart.png`.

## Reproduction Before Fix

- Clicked `重启 daemon`, then clicked `发送`.
- Evidence: `computeruse-daemon-restart-confirm-dialog-2.png`, `computeruse-after-daemon-restart-t00.png` ... `computeruse-after-daemon-restart-t60.png`.
- Observed issue:
  - Global top bar and sidebar stayed mostly `恢复中`.
  - Overview runtime and Safety runtime rows still switched between `运行中` and `daemon 不可达`.
  - Safety buttons changed enabled/disabled visual groups during the recovery window.
- Read probes at 22:43 all failed to connect to local Agent port 8042.
- Read-only SSH evidence was not available: host key verification failed first, then temporary known_hosts read attempt failed with `Permission denied (publickey,password)`.

## Fix Applied

- `OverviewController` now suppresses confirmation of recovery-target endpoint failures while a service recovery window is active.
- Daemon restart recovery targets now include `agent.health`, `agent.snapshot`, and daemon-related endpoints.
- Recovery-window critical failures no longer clear the recovery window early.
- Overview and Safety runtime pills render `恢复中` while the shared runtime source is recovering or controls are locked.

## Verification After Fix

- Hot reloaded the running Flutter app.
- Confirmed Agent/UI had recovered before the second click: `computeruse-after-fix-current-ui.png`, `computeruse-after-fix-safety-visible.png`.
- Clicked `重启 daemon` and `发送` again.
- Evidence: `computeruse-after-fix-confirm-dialog.png`, `computeruse-after-fix-daemon-restart-t00.png` ... `computeruse-after-fix-daemon-restart-t60.png`.
- Observed result:
  - Top bar, sidebar, Overview runtime pill, and Safety runtime row consistently displayed `恢复中`.
  - No red `daemon 不可达` state appeared during the 60-second recovery sample.
  - Safety controls stayed disabled with the recovery lock message.
- Agent port 8042 was still unreachable at 22:54 and 22:55 read probes, so backend recovery duration/log visibility remains a separate investigation item.

## Test Commands

- `flutter test test/features/overview/overview_controller_test.dart test/app/connection_summary_test.dart test/widget_test.dart`
- `flutter test`
- `flutter analyze`

## Result

- UI flicker between offline/online or `daemon 不可达`/`运行中` during daemon restart recovery is fixed in the tested Overview surface.
- Because no human physical robot observation was available and machine SSH logs were inaccessible, this audit result is `machine-evidence-only` for UI and Agent-port behavior, not a full robot pass.
