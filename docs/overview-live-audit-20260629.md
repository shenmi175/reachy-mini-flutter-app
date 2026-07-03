# Reachy Mini Flutter 总览页 Live 审查记录

审查技能：`$reachy-functional-audit`

审查时间：2026-06-29 01:06-01:13

审查等级：`live UI audit, robot-log blocked`

结论：这次不是单纯代码审查。真实 Flutter Windows 应用已经打开，已通过 Windows UI 自动化抓取窗口截图/可访问文本，并点击了不会主动改变机器状态的总览页控件。但机器端 SSH/journal 日志采集阻塞，缺少机器端日志窗口，因此本轮不能把任何涉及机器状态的功能判定为通过。

## UI Surface Evidence

已打开真实应用窗口：

- App: `reachy_mini_flutter.exe`
- Window title: `Reachy Mini Control`
- Process path: `E:\develop\reachy_mini_flutter\build\windows\x64\runner\Debug\reachy_mini_flutter.exe`
- Launch command: `flutter run -d windows`
- Flutter log: `E:\develop\reachy_mini_flutter\audit-flutter-20260629-010609.log`

应用层日志异常：

```text
Connecting to the VM Service is taking longer than expected...
Still attempting to connect to the VM Service...
Exception attempting to connect to the VM Service: WebSocketException: Connection to 'http://127.0.0.1:64891/-yjrFRMXcNU=/ws#' was not upgraded to websocket, HTTP status code: 503
```

影响：应用窗口可用，但 Flutter debug VM service 连接异常，后续若依赖 Flutter DevTools 或 VM service 采集内部状态会失败。该异常必须作为审查证据，不得忽略。

## Robot Evidence

点击前后 HTTP 证据：

- `GET /api/v2/health`: `ok=true`，但 `mode=daemon_unreachable`，`degraded=true`，`daemonReachable=false`，`testbenchReachable=false`。
- `GET /api/v2/snapshot`: robot 基本字段为空；media collector 报错；audio mixer unavailable；`audiblePathReady=false`。
- `GET daemon :8000 /api/media/audio-mixer/status`: timeout。

机器端 SSH/journal 证据：

- 尝试采集 `uptime/ps`、`journalctl --user`、`systemctl --user status reachy-mini-daemon`、`bluealsa-cli list-pcms`。
- 三条 SSH 采证命令均超过 60 秒无输出。
- 已精确停止本轮启动的三个 `ssh.exe` 采证进程，避免悬挂。

影响：缺少机器端 journal/log 窗口，本轮不满足 `$reachy-functional-audit` 的通过门槛。

## Real UI Click Evidence

以下动作是在真实 Windows 应用窗口内执行，不是代码推断。

| Audit id | UI surface | 控件 | 实际点击 | 应用层结果 | 机器端证据 | 判定 |
| --- | --- | --- | --- | --- | --- | --- |
| LIVE-OVERVIEW-REFRESH | Windows app | 顶部 `刷新` | 已点击 | 状态从 `探测中`/`轮询备用` 之间变化；总览数据刷新，媒体字段变为 6，安全变为 0 daemon 动作 | Agent HTTP 可读；daemon mixer timeout；SSH journal 缺失 | blocked: robot logs missing |
| LIVE-OVERVIEW-LANGUAGE | Windows app | `EN` / `中` | 已点击两次 | 文案切到 English，再恢复中文 | 预期无机器端反应；仍缺少机器端日志窗口 | UI effect observed only |
| LIVE-OVERVIEW-THEME | Windows app | 亮色/暗色主题 | 已点击两次 | 主题切到亮色，再恢复暗色 | 预期无机器端反应；仍缺少机器端日志窗口 | UI effect observed only |
| LIVE-OVERVIEW-SIDEBAR | Windows app | 隐藏/显示菜单 | 已点击 | 侧栏折叠并恢复 | 预期无机器端反应；仍缺少机器端日志窗口 | UI effect observed only |
| LIVE-OVERVIEW-NAV | Windows app | 左侧导航 | 已尝试坐标点击 | 可切换到趋势、动作、媒体、文件、应用、NAS、设置等页面，但坐标点击存在偏移；最终用调整坐标返回总览 | 导航预期无机器端控制；仍缺少机器端日志窗口 | fail: navigation not exposed as reliable button semantics |
| LIVE-OVERVIEW-SAFETY-CMDS | Windows app | 停止全部/启动 daemon/深度待机/启用电机/重力补偿/禁用电机 | 未点击 | 控件在 runtime `daemon 不可达` 下仍可见，且界面显示 `命令 · 就绪` | 未执行命令；缺少 robot logs | unsafe blocked |

## Exposed Defects

### OBA-LIVE-001: 没有打开 UI 的审查不能再写成审查通过

本轮已验证技能必须要求打开真实应用窗口。之前的 `docs/overview-button-audit.md` 只能作为静态预检，不能作为功能审查。

### OBA-LIVE-002: Flutter debug VM service 连接异常

应用窗口运行，但 `flutter run` 无法稳定连接 VM service，持续报 503。这个问题会削弱应用层运行日志和内部状态采集能力。

### OBA-LIVE-003: 机器端 SSH/journal 日志不可取得

HTTP 层还能拿到 Agent health/snapshot，但 SSH journal 采证阻塞超过 60 秒。没有机器端日志，无法证明点击前后 daemon/Agent/BlueALSA/GStreamer 发生了什么。

### OBA-LIVE-004: 总览页仍显示“只读，不发送控制命令”，但安全面板展示真实命令入口

实际 UI 文案仍为“当前页面通过 Control Agent snapshot 做只读健康轮询，不发送控制命令”，同屏却显示 `/api/v2/commands` 和多个控制按钮。这是用户认知混乱的直接来源。

### OBA-LIVE-005: runtime `daemon 不可达` 时仍展示危险命令为可操作入口

实际 UI 在 `运行态 · daemon 不可达` 下展示 `停止全部`、`启动 daemon`、`深度待机`、`启用电机`、`重力补偿`、`禁用电机`，并显示 `命令 · 就绪`。至少应逐按钮显示具体禁用/可用原因；危险动作不应只靠用户猜测。

### OBA-LIVE-006: 左侧导航不是稳定可访问按钮

可访问树中左侧导航项多为 `文本`，不是 `按钮`。自动化审查只能用坐标点击，出现点击目标偏移。结果：无法可靠逐项验证“所有按钮”，也不利于真实集成测试。

### OBA-LIVE-007: 左侧多个页面仍是阶段占位

动作、文件、应用、NAS、设置页面点击后显示 `等待后续阶段`。这些不应在功能审查中被算作已实现功能。

### OBA-LIVE-008: 媒体页点击暴露更多未审查的真实按钮

进入媒体页后可见 `启动实时画面`、`停止实时画面`、监听/按住说话/耳机通话等按钮。这些不是总览页审查范围，但说明媒体页必须单独做 live audit，不能用静态检查替代。

## Fallback Audit

本轮没有引入任何 fallback。

明确未做：

- 没有通过 REST POST 代替 UI 点击。
- 没有点击危险命令按钮。
- 没有使用 `bluealsa-aplay`、PipeWire、Flutter 直连蓝牙或 SDK bridge。
- 没有把 HTTP 成功、截图、代码检查写成通过。

## Required Follow-up

1. 修复审查基础设施：确保 `flutter run` VM service 能连接，确保 SSH/journal 采证命令有超时并能返回。
2. 修复总览文案：不能继续写“只读，不发送控制命令”。
3. 修复安全按钮状态：每个按钮必须有具体 enabled/disabled 原因；runtime `daemon 不可达` 下必须明确哪些命令允许、为什么允许。
4. 修复导航可测试性：左侧导航项应暴露为 Button/semantic button，不能只是 Text + InkWell。
5. 对媒体页单独执行 `$reachy-functional-audit` live audit，尤其是 WebRTC、PTT、蓝牙 source、mixer clear 和路由切换。
