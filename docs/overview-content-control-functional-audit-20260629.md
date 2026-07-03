# Reachy Mini 总览内容区控制功能审查

日期: 2026-06-29  
目标: Flutter Windows 总览页内容区安全控制面板  
证据目录: `audit-evidence/overview-content-controls-20260629-214346/`

## 结论

这次审查使用真实 Flutter Windows 窗口和 Computer Use 执行内容区按钮，不把左侧菜单、顶部刷新、语言、主题、轮询状态当作功能按钮。

总览页安全控制不是“页面只读”。它实际发送机器人控制命令，但页面正文仍写着“只读健康轮询，不发送控制命令”。这会直接误导操作员。

核心问题:

1. `重力补偿`真实点击后失败，UI 显示 `Command failed: motors.gravity_compensation - Command failed`，机器端电机模式保持 `enabled`，没有自动回到安全禁用态。
2. `深度待机`真实点击后 UI 显示命令完成，但总览仍显示 `运行态 · 运行中`，内容区没有出现 `唤醒机器人`；机器人端却已 `media.released=true`、音量为 0、手机蓝牙断开、mixer source 清空。
3. 因为 `唤醒机器人`没有出现在总览内容区，本次不能通过 UI 完成深度待机后的恢复闭环。没有用 REST/SSH 直接恢复，因为那会变成 fallback 控制路径。
4. 本次没有人工可见的物理观察记录，所以即使 UI 和机器状态匹配的按钮，也只能标为 `machine-evidence-only`，不能写 `pass`。

最终机器安全态: `motors.mode=disabled`、running moves 为 0。  
最终媒体态: `media.released=true`、输出音量 0、蓝牙手机 `C8:68:DE:49:E8:08` 已配对/信任但 `connected=false`。这解释了为什么执行这类恢复/待机路径后蓝牙音乐不会自动恢复。

## 使用的审查 Skill

已重构并校验:

- `C:\Users\99299\.codex\skills\reachy-functional-audit\SKILL.md`
- `C:\Users\99299\.codex\skills\reachy-functional-audit\references\live-audit-evidence.md`
- `C:\Users\99299\.codex\skills\reachy-functional-audit\references\button-audit-record.md`
- `C:\Users\99299\.codex\skills\reachy-functional-audit\agents\openai.yaml`

校验命令:

```powershell
python C:\Users\99299\.codex\skills\.system\skill-creator\scripts\quick_validate.py C:\Users\99299\.codex\skills\reachy-functional-audit
```

结果: `Skill is valid!`

## UI Surface

真实窗口:

- App: `E:\develop\reachy_mini_flutter\build\windows\x64\runner\Debug\reachy_mini_flutter.exe`
- Window title: `Reachy Mini Control`
- Computer Use window id: `2820876`
- 目标页面: `总览`
- 目标区域: 主内容区右侧 `安全` 面板

明确排除:

- 没有把 `刷新`按钮作为功能审查目标。
- 没有把左侧菜单切页作为功能审查目标。
- 没有把语言、主题、顶部状态 chip 作为功能审查目标。
- REST/SSH 只读采集证据，没有替代 UI 点击发送控制命令。

## Evidence Index

主要证据:

- `state-cu-20-stop-all-element-after.json`: Computer Use 点击 `停止全部`后的机器状态。
- `state-cu-30-enable-motors-after.json`: Computer Use 点击并确认 `启用电机`后的机器状态。
- `state-cu-40-gravity-after.json`: Computer Use 点击并确认 `重力补偿`后的失败状态。
- `state-cu-50-disable-motors-after.json`: Computer Use 点击 `禁用电机`后的机器状态。
- `state-cu-60-deep-standby-after.json`: `深度待机`后的 Agent/daemon/SSH 只读证据。
- `ui-cu-60-deep-standby-after.json`: `深度待机`后的真实 UI accessibility tree 和事件日志摘录。
- `ui-cu-60-deep-standby-after.jpg`: `深度待机`后的真实窗口截图。
- `journal-cu-20-stop-all-services.txt`: 早期服务日志采集。

早期坐标校准文件:

- `click-10-*`、`click-11-*`、`click-12-*`、`click-13-*`、`click-20-*`、`click-21-*`
- 这些来自 Computer Use 前的窗口/坐标校准失败，只能作为过程记录，不能作为功能通过证据。

## Button Inventory

| 内容区按钮 | 目标命令 | 真实点击 | 确认弹窗 | 结论 |
| --- | --- | --- | --- | --- |
| 停止全部 | `safety.stop_all` | 是，Computer Use element 54 | 无 | machine-evidence-only |
| 启用电机 | `motors.enable` | 是，element 58 | 已确认 Send | machine-evidence-only |
| 重力补偿 | `motors.gravity_compensation` | 是，element 56 | 已确认 Send | fail |
| 禁用电机 | `motors.disable` | 是，element 57 | 无 | machine-evidence-only |
| 深度待机 | `robot.deep_standby` | 是，element 55 | 已确认 Send | fail |
| 唤醒机器人 | `robot.resume` | 否，按钮未出现 | 不适用 | fail / unavailable |

## Timeline

| 时间 | 动作 | UI 证据 | 机器端证据 | 判定 |
| --- | --- | --- | --- | --- |
| 22:07 | 点击 `停止全部` | app event log 显示 `Command sent/completed: safety.stop_all` | daemon `state=running`，motors `disabled`，running moves 0 | machine-evidence-only |
| 22:09 | 点击 `启用电机`并确认 | app event log 显示 `Command completed: motors.enable` | robot `motor_control_mode=enabled`，daemon motors `enabled` | machine-evidence-only |
| 22:10 | 点击 `重力补偿`并确认 | app event log 显示 `Command failed: motors.gravity_compensation - Command failed` | robot/daemon motors 仍是 `enabled` | fail |
| 22:11 | 点击 `禁用电机` | app event log 显示 `Command completed: motors.disable` | robot/daemon motors `disabled` | machine-evidence-only |
| 22:12 | 点击 `深度待机`并确认 | app event log 显示 `Command completed: robot.deep_standby` | daemon `state=running`，media `released=true`，motors `disabled`，volume 0，Bluetooth phone disconnected | fail |
| 22:17 | 期望点击 `唤醒机器人` | UI 只有 `深度待机`，没有 `唤醒机器人` | Agent health mode 仍是 `active`，daemon media 已 released | fail / unavailable |

## State Source Matrix

深度待机后主要状态:

| 来源 | 状态 |
| --- | --- |
| UI 安全面板 | `运行态 · 运行中`，显示 `停止全部`、`深度待机`、`启用电机`、`重力补偿`、`禁用电机` |
| UI 事件日志 | `Command completed: robot.deep_standby` |
| Agent health | `mode=active`，`degraded=true`，issue 为 `testbench` |
| Agent snapshot robot | `state=running`，`motor_control_mode=disabled` |
| Agent snapshot media | `available=false`，`released=true` |
| daemon status | `state=running`，`media_released=true` |
| daemon media | `released=true` |
| daemon motors | `mode=disabled` |
| daemon audio mixer | `sources=[]`，`activeSources=0`，`bluetooth=null`，`audiblePathReady=false` |
| daemon volume | `volume=0` |
| Bluetooth | 手机 `C8:68:DE:49:E8:08` paired/trusted，但 `connected=false` |
| process load | daemon python 约 43.5% CPU，Agent 约 14.7%，BlueALSA 0.0% |

关键矛盾:

- UI 与 Agent health 都说 active/running。
- daemon/media 又说 `media_released=true`。
- 因为 UI runtime inference 优先把 `running` 判为 active，`media.released=true` 没有使总览显示 deep standby，所以 `唤醒机器人`被隐藏。

## Function Results

### 停止全部

实际点击: 是。  
命令路径: `CommandController` -> Control Agent `/api/v2/commands` -> `safety.stop_all`。  
结果:

- UI 显示命令完成。
- 机器端 motors 保持 `disabled`。
- running moves 为 0。
- 缺少人工物理观察，所以不能写 pass。

Verdict: `machine-evidence-only`

### 启用电机

实际点击: 是，确认弹窗已发送。  
命令路径: `/api/v2/commands` -> `motors.enable` -> daemon `/api/motors/set_mode/enabled`。  
结果:

- UI 显示命令完成。
- 机器端 motor mode 从 `disabled` 变为 `enabled`。
- 缺少人工确认电机是否真实上电/保持力。

Verdict: `machine-evidence-only`

### 重力补偿

实际点击: 是，确认弹窗已发送。  
命令路径: `/api/v2/commands` -> `motors.gravity_compensation` -> daemon `/api/motors/set_mode/gravity_compensation`。  
结果:

- UI 显示 `Command failed: motors.gravity_compensation - Command failed`。
- 机器端 motor mode 仍是 `enabled`。
- App 没有自动进入安全禁用态，也没有明确解释失败原因。

Verdict: `fail`

### 禁用电机

实际点击: 是。  
命令路径: `/api/v2/commands` -> `motors.disable` -> daemon `/api/motors/set_mode/disabled`。  
结果:

- UI 显示命令完成。
- 机器端 motor mode 为 `disabled`。
- 缺少人工确认电机保持力是否释放。

Verdict: `machine-evidence-only`

### 深度待机

实际点击: 是，确认弹窗已发送。  
命令路径: `/api/v2/commands` -> `robot.deep_standby`。  
Agent 实现会执行多个破坏性媒体/音频动作，包括清 mixer、断蓝牙、音量置 0、release media、播放 sleep pose、禁用电机。

结果:

- UI 事件日志显示 `Command completed: robot.deep_standby`。
- daemon media 变为 `released=true`。
- 输出音量变为 0。
- Bluetooth connected devices 为空，手机 `C8:68:DE:49:E8:08` 变为 `connected=false`。
- motors 为 `disabled`。
- UI 仍显示 `运行态 · 运行中`，仍显示 `深度待机`，没有显示 `唤醒机器人`。

Verdict: `fail`

### 唤醒机器人

实际点击: 否。  
原因: 深度待机后总览内容区没有出现 `唤醒机器人`按钮。  
没有用 REST/SSH 直接发送 `robot.resume`，因为这会违反本次审查的“真实 UI 控制，不使用 fallback 控制路径”原则。

Verdict: `fail / unavailable`

## Defects

### OVERVIEW-CONTROL-001: 总览文案声明只读，但同页按钮真实发送控制命令

证据: `ui-cu-60-deep-standby-after.json` 中同时出现:

- `当前页面通过 Control Agent snapshot 做只读健康轮询，不发送控制命令。`
- `第 5 阶段命令路径：Control Agent /api/v2/commands。`
- `停止全部`、`深度待机`、`重力补偿`、`禁用电机`、`启用电机`

影响: 操作员会误以为总览页只读，但实际可以触发真实机器人控制。

### OVERVIEW-CONTROL-002: 深度待机状态源不统一，导致恢复入口隐藏

证据:

- UI: `运行态 · 运行中`
- Agent health: `mode=active`
- daemon status: `state=running`, `media_released=true`
- daemon media: `released=true`
- UI 按钮清单没有 `唤醒机器人`

影响: 用户执行 `深度待机`后，媒体/蓝牙/音量被破坏性清理，但同一总览页无法执行恢复。

### OVERVIEW-CONTROL-003: `robot.deep_standby` 会断蓝牙、release media、音量置 0，但 UI 没有把这些副作用暴露为硬状态

证据:

- `daemon.volume.volume=0`
- `daemon.media.released=true`
- Bluetooth phone `connected=false`
- audio mixer `sources=[]`, `activeSources=0`, `audiblePathReady=false`

影响: 这与“蓝牙音乐没有重新激活、机器没有声音”的现象直接相关。执行深度待机后，没有恢复闭环时，不应期望蓝牙音乐继续播放。

### OVERVIEW-CONTROL-004: `重力补偿`失败后机器保持 enabled，没有安全回收

证据:

- UI: `Command failed: motors.gravity_compensation - Command failed`
- 后续机器状态: `motor_control_mode=enabled`

影响: 命令失败后仍处在上电模式，操作员需要手动点击 `禁用电机` 才回到安全态。

### OVERVIEW-CONTROL-005: UI command status 和事件日志不足以做机器级审查

证据:

- App 事件日志能看到 command sent/completed/failed。
- systemd journal 主要是 GET/POST access log 或轮询日志，未提供稳定结构化 command result。

影响: 目前审查仍需要额外 REST 状态采集才能判断真实机器状态；日志本身不足以定位失败原因。

### OVERVIEW-CONTROL-006: 总览卡片状态仍会把部分在线/运行中/媒体 released 混在一起

证据:

- 顶部显示 `连接状态 · 部分在线`
- `DAEMON 运行中`
- `媒体 已上报`
- 安全面板 `运行态 · 运行中`
- 但 media `available=false`, `released=true`, audio `audiblePathReady=false`

影响: 状态维护不统一，会让用户以为机器整体正常，但媒体/蓝牙实际上已经不可用。

### OVERVIEW-CONTROL-007: 安全面板 destructive 按钮视觉弱化

证据: `停止全部`是可点击真实控制按钮，但视觉上接近灰色禁用态。  
影响: 操作员难以判断按钮是禁用、危险动作，还是普通动作。

## Bluetooth / Media Implication

本次是总览内容区控制审查，不是蓝牙音乐卡顿专项审查。但深度待机后的只读证据给出一个明确链路事实:

- phone `C8:68:DE:49:E8:08` 不再 connected。
- daemon mixer 没有 bluetooth source。
- speaker path `audiblePathReady=false`。
- output volume 是 0。
- media is released。

所以在这个状态下，机器没有蓝牙音乐声音是预期结果，不是单纯 CPU 或网络问题。要恢复音乐，必须先让 UI 暴露并成功执行恢复闭环，再重新连接/启动蓝牙音频 source。当前总览页没有完成这个闭环。

CPU 方面，本次深度待机后采样:

- daemon: 约 43.5% CPU
- Agent: 约 14.7% CPU
- BlueALSA: 0.0% CPU

这个采样不能解释“蓝牙音乐每秒卡顿 1-2 次”，因为采样时蓝牙音乐链路已断开且 media released。蓝牙卡顿必须在“蓝牙 source active、手机正在播放、WebRTC 状态明确”的场景下另做专项审查。

## Fallback Audit

没有使用以下 fallback/control bypass:

- 没有用 REST/SSH 发送 `safety.stop_all`、`motors.enable`、`motors.gravity_compensation`、`motors.disable`、`robot.deep_standby` 或 `robot.resume`。
- 没有调用 `bluealsa-aplay`。
- 没有启用 PipeWire、Flutter 直连蓝牙或第二音频播放路径。
- 没有用后台 `robot.resume` 强制恢复，因为总览内容区没有显示 `唤醒机器人`，这必须记录为 UI 功能失败。

保留的后台访问:

- `GET` health/snapshot/status/motors/media/audio-mixer/volume/current-app。
- SSH `journalctl`、`ps` 只读采集。

## Next Required Fixes

1. 修正 runtime mode 推断: `media_released=true` 或 `daemon.media.released=true` 必须使总览进入 deep standby/recovery 状态，不能被 `robot.state=running` 或 `daemon.state=running` 覆盖。
2. 深度待机按钮文案/确认弹窗必须说明它会断开蓝牙、清空 mixer、释放 media、音量置 0。
3. 深度待机完成后必须显示 `唤醒机器人`，并在唤醒成功后恢复 media、音量和可用控制状态。
4. `重力补偿`失败时必须显示 daemon 原始错误；是否需要自动禁用电机需要单独安全决策，但当前至少要明确提示“电机仍 enabled”。
5. 总览页只读文案必须删除或改成“状态轮询只读，安全面板会发送真实控制命令”。
6. Agent/daemon command logs 需要结构化 command id、request id、result、daemon payload；否则日志仍无法支持功能审查。
7. 蓝牙卡顿需要单独用媒体页内容区按钮执行专项审查，测试条件必须是手机音乐播放中、Bluetooth source active、WebRTC 明确停止或明确 active，并同时采集 CPU、mixer gap/xrun/QOS、BlueALSA PCM 和人工听感。

