# Windows Edge UI Recovery Audit

- Audit state: `machine-evidence-only`, awaiting user acceptance.
- Trigger: stop `ReachyMiniEdge`, then recover it from the real Flutter UI.
- Offline UI: displayed `Edge 服务未运行`, disabled dependent controls, and exposed `启动 Edge 服务` without a terminal.
- Recovery action: clicked the real Flutter recovery button.
- Windows result: service returned to `Running`; no UAC prompt appeared.
- Runtime identity: WinSW service PID owns the Edge child process tree; port `8050` and `.reachy-edge/edge-runtime.json` identify the same Edge child PID.
- Health contract: `/api/v1/health` returned `ok=true` and `service=windows-edge-backend`.
- Recovered UI: displayed `连接状态 · 在线` and system state `就绪` with Agent and daemon online.

Physical robot behavior was not required for this Windows service lifecycle control. User acceptance is still required before the broader task is complete.
