# Reachy Mini Flutter 总览页按钮审查

审查技能：`$reachy-functional-audit`

技能位置：`C:\Users\99299\.codex\skills\reachy-functional-audit`

审查时间：2026-06-29

审查等级：`static pre-audit only`

结论状态：这份文档不能作为总览页功能验收结果。它没有实际点击应用按钮，没有同步采集应用层日志、机器端日志和机器端反应，因此只能作为后续 live audit 的按钮清单和问题线索。

最新 live 审查记录见：`docs/overview-live-audit-20260629.md`。

审查范围：当前桌面版总览画面，包括左侧侧栏、顶部操作区、总览内容区、安全控制面板。状态卡、状态 pill、事件日志文本不是按钮，不计入按钮点击审查。

本轮性质：代码级审查 + 截图状态对照。没有对真实机器人执行危险点击，也没有采集应用层日志和机器端日志，因此任何按钮都不能判定为功能通过。后续必须按 `$reachy-functional-audit` 的 live evidence 流程重新审查。

## 技能执行规则

本轮按旧版 `reachy-functional-audit` 的静态预检规则整理。新版技能要求五类证据：

1. UI control：按钮是否可见、是否可点、禁用原因是否明确。
2. Command path：按钮绑定的 handler、command id、REST/WebSocket 路径是否明确。
3. App evidence：应用状态、应用事件日志、`flutter run` 终端日志。
4. Robot evidence：Agent、daemon、mixer、进程状态。
5. Robot logs and reaction：机器端 journal/logs 和真实物理/音频/视频反应。

未执行真实点击且缺少应用日志/机器日志的控制按钮一律不得写成 pass。

## 状态源矩阵

| 状态项 | 当前 UI 来源 | 代码位置 | 审查结论 |
| --- | --- | --- | --- |
| 顶部“连接状态” | `buildConnectionSummary()` 合并 Agent API、live stream、runtime | `lib/src/app/connection_summary.dart:45` | 允许显示“部分在线”，但没有告诉用户是哪一路在线，会造成“连不上机器但摄像头仍有画面”的困惑。 |
| Agent/API 在线 | `OverviewState.status` 或 `agent.health` | `lib/src/app/app_shell.dart:750` | `agentOnline` 只看 `agent.health`；如果 live stream 在线但 Agent API 离线，安全命令会被禁用。 |
| 实时流在线 | `LiveMonitoringState.connection.status` | `lib/src/app/connection_summary.dart:103` | 和 Agent API 是独立通道，因此“视频正常”和“命令不可用”可以同时出现。UI 目前没有把这种分裂解释清楚。 |
| runtime/daemon 状态 | `inferRuntimeMode(snapshot)` | `lib/src/services/monitoring/runtime_mode.dart` | `agent.health` 失败会直接推断 `daemonUnreachable`，即使 live stream 仍在线。 |
| 总览卡片 daemon 状态 | `daemon.status` 或 `testbench.daemon` | `lib/src/features/overview/overview_summary.dart` | 卡片“运行中”和安全面板“daemon 不可达”可能来自不同字段，必须作为状态源冲突审查。 |

## 按钮台账

| Audit id | 页面/区域 | 标签 | 当前状态 | Handler | Command/API | 预期效果 | 本轮判定 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| OVERVIEW-SIDEBAR-COLLAPSE | 侧栏顶部 | 隐藏菜单 | 可见、可点 | `onCollapsedChanged(true)` | 本地 UI 状态 | 折叠侧栏 | 代码可验证；无需机器效果。 |
| OVERVIEW-NAV-OVERVIEW | 左侧导航 | 总览 | 当前选中、仍可点 | `_handleRouteSelected(overview)` | 本地 route + live route | 保持总览页，通知 live controller 当前 route | 代码可验证；建议后续检查重复点击是否重置媒体状态。 |
| OVERVIEW-NAV-TRENDS | 左侧导航 | 趋势 | 可见、可点 | `_handleRouteSelected(trends)` | 本地 route + live route | 切到趋势页 | 代码可验证；无机器控制。 |
| OVERVIEW-NAV-DIAGNOSTICS | 左侧导航 | 诊断 | 可见、可点 | `_handleRouteSelected(diagnostics)` | 本地 route + live route | 切到诊断页 | 代码可验证；无机器控制。 |
| OVERVIEW-NAV-MOTORS | 左侧导航 | 电机 | 可见、可点 | `_handleRouteSelected(motors)` | 本地 route + live route | 切到电机页 | 代码可验证；进入页面本身不应改变电机状态。 |
| OVERVIEW-NAV-MOVES | 左侧导航 | 动作 | 可见、可点 | `_handleRouteSelected(moves)` | 本地 route + live route | 切到动作页 | 代码可验证；无机器控制。 |
| OVERVIEW-NAV-MEDIA | 左侧导航 | 媒体 | 可见、可点 | `_handleRouteSelected(media)` | 本地 route + media route handler | 切到媒体页，媒体 controller 接收 route change | 需要专项审查：切入媒体页不应自动破坏蓝牙音频。 |
| OVERVIEW-NAV-FILES | 左侧导航 | 文件 | 可见、可点 | `_handleRouteSelected(files)` | 本地 route | 切到文件页或占位页 | 代码可验证；若占位必须明示。 |
| OVERVIEW-NAV-APPS | 左侧导航 | 应用 | 可见、可点 | `_handleRouteSelected(apps)` | 本地 route | 切到应用页或占位页 | 代码可验证；若占位必须明示。 |
| OVERVIEW-NAV-NAS | 左侧导航 | NAS | 可见、可点 | `_handleRouteSelected(nas)` | 本地 route | 切到 NAS 页或占位页 | 代码可验证；若占位必须明示。 |
| OVERVIEW-NAV-SETTINGS | 左侧导航 | 设置 | 可见、可点 | `_handleRouteSelected(settings)` | 本地 route | 切到设置页或占位页 | 代码可验证；无机器控制。 |
| OVERVIEW-TOP-REFRESH | 顶部 | 刷新 | 可见、可点 | `_handleRefresh()` | `OverviewController.refresh(manual: true)` -> Agent poll | 刷新 Agent snapshot；仅在媒体页额外刷新媒体 | 有效但语义不完整：总览刷新不刷新 daemon REST 直连或媒体专项状态。 |
| OVERVIEW-TOP-LANGUAGE | 顶部 | EN / 中 | 可见、可点 | `_language = _language.next` | 本地 UI 状态 | 切换语言 | 代码可验证；无需机器效果。 |
| OVERVIEW-TOP-THEME | 顶部 | 亮/暗主题 | 可见、可点 | `_isDarkMode = !_isDarkMode` | 本地 UI 状态 | 切换主题 | 代码可验证；无需机器效果。 |
| OVERVIEW-CMD-STOP-ALL | 安全面板 | 停止全部 | 截图中禁用 | `buildStopAllCommand()` | POST Agent `/api/v2/commands`, id `safety.stop_all` | 停止机器人动作/服务，随后刷新 snapshot | blocked：未实机点击；禁用原因只通过底部“命令 API 离线”间接显示，不够明确。 |
| OVERVIEW-CMD-DAEMON-START | 安全面板 | 启动 daemon | 条件显示；截图中禁用 | `buildDaemonStartCommand()` | POST Agent `/api/v2/commands`, id `daemon.start` | 启动 daemon，随后刷新 snapshot | blocked：入口仅在 `runtimeMode == daemonUnreachable` 显示；如果 Agent API 离线则不能执行，用户会看到 daemon 不可达但启动按钮不可用。 |
| OVERVIEW-CMD-DEEP-STANDBY | 安全面板 | 深度待机 | 截图中禁用 | `buildDeepStandbyCommand()` | POST Agent `/api/v2/commands`, id `robot.deep_standby` | 停止应用/测试台/相关进程并进入深度待机 | unsafe blocked：真实点击会改变机器状态，必须现场确认采证。 |
| OVERVIEW-CMD-RESUME | 安全面板 | 唤醒机器人 | 当前隐藏 | `buildResumeCommand()` | POST Agent `/api/v2/commands`, id `robot.resume` | start daemon、acquire media、enable motors、wake_up、恢复音量 | blocked：只在 `runtimeMode == deepStandby` 显示；当前用户说入口消失，代码行为符合条件隐藏，但 UI 没有解释如何进入可显示状态。 |
| OVERVIEW-CMD-MOTORS-ENABLE | 安全面板 | 启用电机 | 截图中禁用 | `buildMotorModeCommand(enabled)` | POST Agent `/api/v2/commands`, id `motors.enable` | 电机进入 enabled | unsafe blocked：必须现场确认姿态、安全空间和命令回执。 |
| OVERVIEW-CMD-MOTORS-GRAVITY | 安全面板 | 重力补偿 | 截图中禁用 | `buildMotorModeCommand(gravityCompensation)` | POST Agent `/api/v2/commands`, id `motors.gravity_compensation` | 电机进入重力补偿 | unsafe blocked：必须现场确认姿态、安全空间和命令回执。 |
| OVERVIEW-CMD-MOTORS-DISABLE | 安全面板 | 禁用电机 | 截图中禁用 | `buildMotorModeCommand(disabled)` | POST Agent `/api/v2/commands`, id `motors.disable` | 电机 disabled | blocked：无确认弹窗，虽然风险低于启用电机，但仍需实机确认命令是否真正到达。 |

## 已暴露问题

### OBA-001：总览文案仍声称“不发送控制命令”

证据：总览详情文案为“当前页面通过 Control Agent snapshot 做只读健康轮询，不发送控制命令”，但同页安全面板已经提供 `停止全部`、`启动 daemon`、`深度待机`、`启用电机`、`重力补偿`、`禁用电机` 等真实命令按钮。

影响：用户会误以为总览页只是只读页面，但按钮实际上会 POST 到 `/api/v2/commands`。

判定：fail。

### OBA-002：安全按钮禁用原因不够具体

证据：`_CommandButton` 只把 `onPressed` 置空，没有单按钮禁用说明；底部 `_CommandStatus` 只能显示全局 `命令 API 离线`。

影响：用户无法知道某个按钮是因为 Agent 离线、daemon 状态不符、deep standby、已有命令 busy，还是该按钮被条件禁用。

判定：fail。

### OBA-003：“启动 daemon”和“唤醒机器人”都按 runtime 条件隐藏，缺少不可见原因

证据：`showDaemonStart = runtimeMode == RuntimeMode.daemonUnreachable`，`showResume = runtimeMode == RuntimeMode.deepStandby`。

影响：用户只看到入口消失，不知道是状态判断不满足、状态源冲突，还是功能被删除。

判定：fail。

### OBA-004：Agent API 离线但 live stream 在线时，整体状态会显示部分在线

证据：`buildConnectionSummary()` 合并 API 和 live stream；只要其中一路仍在线，整体不会是完全离线。

影响：这解释了“不能连接机器，但摄像头仍有画面/趋势正常”的现象，但 UI 没有把“视频通道在线、命令 API 离线”拆开解释为可操作诊断。

判定：fail。

### OBA-005：总览刷新只刷新 Agent snapshot，不等于全链路恢复

证据：`_handleRefresh()` 调用 `_overviewController.refresh(manual: true)`；只有当前 route 是 media 时才调用 `_mediaController.refresh()`。

影响：在总览页点击刷新不会专项刷新 daemon mixer、蓝牙音频、WebRTC session 或 daemon REST 直连状态，不能作为“恢复连接/修复卡顿”的动作。

判定：fail。

### OBA-006：`停止全部` 没有确认弹窗

证据：`requiresConfirmation: false`。

影响：这是破坏性安全动作，虽然可能用于紧急停止，但当前 UI 没有二级语义区分“紧急立即停止”和“停止全部服务/动作”。用户点击后状态来回变化时，没有足够证据解释它停止了哪些链路。

判定：needs decision。

### OBA-007：切到媒体页会通知 media controller，但没有在总览按钮层说明媒体副作用

证据：`_handleRouteSelected()` 调用 `_mediaController.handleRouteChanged(route, ...)`。

影响：需要继续审查媒体 controller 是否在 route change 中停止 WebRTC、影响蓝牙 source 或清 mixer。当前总览审查只能标记风险，不能判定通过。

判定：blocked by media controller audit。

## 实机点击验收清单

对每个安全命令按钮，现场点击前必须采集：

```powershell
$robot = "192.168.1.108"
$agent = "http://$robot`:8044"
$daemon = "http://$robot`:8000"

Invoke-RestMethod "$agent/api/v2/health"
Invoke-RestMethod "$agent/api/v2/snapshot"
Invoke-RestMethod "$agent/api/v2/audio/diagnostics"
Invoke-RestMethod "$daemon/api/media/audio-mixer/status"
```

点击后必须再次采集同一组证据，并补充：

```powershell
ssh -i C:\Users\99299\.ssh\reachy_mini_ed25519 reachy@192.168.1.108 "uptime; ps -eo pid,pcpu,pmem,comm,args --sort=-pcpu | head -20"
ssh -i C:\Users\99299\.ssh\reachy_mini_ed25519 reachy@192.168.1.108 "systemctl --user status reachy-mini-daemon --no-pager"
```

验收标准：UI snack bar、命令回执、snapshot、daemon 状态、机器端实际效果必须一致。任意一项不一致即 fail，不允许写成“可能成功”。

## Fallback Audit

本轮没有新增或建议任何运行时 fallback。

明确未使用：

- 未使用 `bluealsa-aplay` 绕过 app 音频链路。
- 未使用 PipeWire 绕过 daemon mixer。
- 未使用 Flutter 直连蓝牙播放。
- 未使用 SDK bridge 替代 Agent `/api/v2/commands`。
- 未把刷新、停止全部、route change 当作恢复蓝牙卡顿的隐式补丁。

失败必须表现为：按钮禁用、命令硬错误、状态源冲突缺陷、或实机审查 blocked。

## 下一步

1. 先修文案和禁用原因：总览页不能继续声称“不发送控制命令”；每个禁用按钮必须显示具体原因。
2. 为 “Agent API 离线但 live stream 在线” 增加显式诊断状态，避免用户误以为整机在线。
3. 对 `停止全部` 建立实机点击审查，明确它到底停止哪些服务、为什么会导致状态在正常/离线之间切换。
4. 继续用 `$reachy-functional-audit` 审查媒体页，特别是 route change、WebRTC stop/start、蓝牙 source 保持和 mixer clear 的关系。
