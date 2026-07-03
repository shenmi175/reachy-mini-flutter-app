# Reachy Mini Flutter 功能按钮与实机效果审查计划

## 背景

当前 Flutter Windows 应用已经出现多个状态来源互相矛盾的问题：

- 总览页显示“连接状态：部分在线”，但智能体卡片显示“离线 / media collector timed out”。
- Daemon 卡片显示“运行中”，安全面板又显示“运行态：daemon 不可达”。
- 点击“停止全部”后状态在正常和离线之间来回变化。
- 用户侧反馈无法连接机器，但摄像头仍有画面，趋势页也能正常更新。
- “恢复 / 重连 daemon”相关入口被隐藏或移除后，用户无法判断该如何恢复机器。
- 蓝牙音乐卡顿仍存在，现有测试和日志没有证明每次 UI 点击后机器端发生了什么。

这份文档不是修复补丁清单，而是专门约束后续审查工作的执行计划。目标是把每一个可见按钮、每一条后端命令、每一个状态来源和机器端实际反应逐项核对清楚，禁止再用“页面能渲染”代替功能验收。

## 总目标

1. 建立完整的按钮审查台账：每个可点击或禁用的控件都必须记录页面位置、按钮文案、可见条件、禁用条件、绑定 handler、命令 ID/API、预期机器效果、实际机器效果。
2. 找出状态维护分散的问题：明确 Overview、Shell、Media、Trends、Diagnostics、WebRTC、Agent snapshot、daemon REST、live WebSocket 各自读取的状态来源，并记录互相矛盾时谁是权威。
3. 用实机验证替代假通过：点击按钮前后必须同步读取 Control Agent、daemon、audio mixer、进程占用和必要日志。
4. 对蓝牙音乐卡顿建立专项证据链：不能只看 Flutter 页面，也不能只看 daemon mixer counters；必须同时采集人耳确认、机器负载、蓝牙链路、BlueALSA PCM、daemon mixer 和并发 WebRTC 状态。
5. 对所有失败路径保持硬错误：审查中不得引入 fallback 播放路径、备用命令、静默忽略或自动重试补丁。

## 非目标

- 本文档不承诺某个功能已经通过。
- 审查阶段不应顺手修复大范围功能；发现问题先记录证据、复现步骤、影响面和建议修复顺序。
- 不把 placeholder 当作功能完成。
- 不把 widget snapshot、页面 smoke、模型解析单测当作真实机器验收。
- 不使用 `bluealsa-aplay`、PipeWire、Flutter 直连蓝牙或 SDK bridge 作为蓝牙音乐回退路径。

## 审查环境

| 项目 | 当前值 | 审查要求 |
| --- | --- | --- |
| Windows app workspace | `E:\develop\reachy_mini_flutter` | 审查前记录 git diff 和当前分支 |
| Reachy target | `192.168.1.108` | 所有实机读数必须标注目标 IP |
| Control Agent | `http://192.168.1.108:8044` | 命令与 snapshot 的主要入口 |
| Daemon REST | `http://192.168.1.108:8000` | daemon/media/mixer 权威读数 |
| Testbench | `http://192.168.1.108:8042` | 若不可达，记录为 degraded，不阻塞媒体审查 |
| WebRTC signaling | `ws://192.168.1.108:8044/ws/v2/daemon-webrtc` | 摄像头/语音链路审查 |
| 手机蓝牙设备 | `C8:68:DE:49:E8:08` | 蓝牙专项审查默认设备 |
| Windows 代理 | `127.0.0.1:10808` | 只影响依赖下载，不作为 Reachy LAN 访问路径 |

## 每轮审查的固定证据

每次点击按钮前后都要记录以下证据。缺任意一项，本轮按钮审查不能标记为通过。

```powershell
# 1. Agent health
Invoke-RestMethod http://192.168.1.108:8044/api/v2/health

# 2. Agent snapshot
Invoke-RestMethod http://192.168.1.108:8044/api/v2/snapshot

# 3. Audio diagnostics
Invoke-RestMethod http://192.168.1.108:8044/api/v2/audio/diagnostics

# 4. Daemon status
Invoke-RestMethod http://192.168.1.108:8000/api/daemon/status

# 5. Daemon media status
Invoke-RestMethod http://192.168.1.108:8000/api/media/status

# 6. Daemon audio mixer
Invoke-RestMethod http://192.168.1.108:8000/api/media/audio-mixer/status
```

需要 SSH 时记录：

```powershell
$key = "C:\Users\99299\.ssh\reachy_mini_ed25519"
ssh -i $key pollen@192.168.1.108 "systemctl is-active reachy-mini-daemon.service reachy-control-agent.service bluealsa.service bluealsa-aplay.service"
ssh -i $key pollen@192.168.1.108 "systemctl --user list-unit-files 'pipewire*' 'wireplumber*' --no-pager"
ssh -i $key pollen@192.168.1.108 "ps -eo pid,pcpu,pmem,stat,comm,args --sort=-pcpu | head -n 20"
```

## 审查记录模板

每一个按钮都用同一格式记录。

| 字段 | 要求 |
| --- | --- |
| 编号 | `PAGE-SECTION-NN` |
| 页面/Tab | 例如 `总览 / 安全`、`媒体 / 蓝牙` |
| 控件文案 | UI 实际显示文字 |
| 控件类型 | 按钮、图标按钮、segmented control、tab、菜单、滑块、文本输入 |
| 当前状态 | 可点击 / 禁用 / 隐藏 |
| 禁用原因 | UI 显示的具体原因；不得为空 |
| 绑定 handler | Dart 类和方法名 |
| 命令/API | `ReachyCommandId`、HTTP endpoint、WebSocket action |
| 前置状态 | 点击前 Agent、daemon、runtime、mixer、WebRTC、蓝牙状态 |
| 预期 UI 变化 | busy、toast/event、禁用、状态卡变化 |
| 预期机器效果 | motor/audio/media/process 具体变化 |
| 实际 UI 变化 | 点击后截图和事件日志 |
| 实际机器效果 | API/SSH 读数 |
| 结论 | Pass / Fail / Blocked / Placeholder / Destructive skipped |
| 问题 ID | 若 Fail，关联到问题清单 |

## 阶段计划

### Phase 0: 冻结现场

目标：在任何修复前保留当前混乱状态的证据。

步骤：

1. 记录 git 状态和最近修改文件。
2. 截图当前所有页面：总览、趋势、诊断、电机、动作、媒体、文件、应用、NAS、设置。
3. 记录当前 Agent/daemon/Testbench/live WebSocket 状态。
4. 记录点击“停止全部”后的 2 分钟状态变化曲线，重点是“正常 / 离线”来回变化。
5. 记录“无法连接机器但摄像头仍有画面”的完整状态组合。

退出标准：

- 有截图、API JSON、事件日志和时间戳。
- 不能只写“看起来离线”。

### Phase 1: 页面与按钮枚举

目标：列出所有可见按钮和隐藏/禁用按钮，不遗漏 placeholder。

范围：

- Shell：刷新、语言切换、主题切换、侧边栏折叠、全部导航项。
- 总览：安全动作、状态卡、事件日志入口。
- 趋势：全部 tabs、进程搜索/排序/选择、刷新入口。
- 诊断：状态、接口、原始数据、日志 tabs；复制、导出、清空日志。
- 电机：停止全部、电机模式按钮、表格交互。
- 动作：所有 placeholder 或真实按钮。
- 媒体：Camera、Media Library、Audio、Bluetooth 全部 tabs 和按钮。
- 文件/应用/NAS/设置：placeholder 和任何可点击按钮。

退出标准：

- 每个按钮都能对应到 Dart handler 或明确记录为 placeholder。
- 可见按钮不得只有文案没有 handler。
- 禁用按钮必须显示具体禁用原因。

### Phase 2: 状态来源审查

目标：解释为什么“daemon 不可达但摄像头仍有画面”“趋势正常但总览离线”会同时出现。

需要建立状态来源矩阵：

| 状态名 | UI 使用处 | 来源 | 当前权威性 | 风险 |
| --- | --- | --- | --- | --- |
| overall connection | Shell、侧边栏 | `connection_summary.dart` + OverviewState | 待审查 | 可能把 partial/error/offline 混合 |
| Agent online | Shell、诊断、总览 | `/api/v2/health`、snapshot | 待审查 | snapshot collector 局部失败可能误伤整体 |
| Daemon running | 总览、安全、电机 | `/api/daemon/status`、Agent snapshot | 待审查 | `state=running` 与 `backend_status.ready=false` 解释不清 |
| Live stream online | 侧边栏、趋势 | WebSocket live topics | 待审查 | live 正常时总览仍可显示离线 |
| Media collector | 总览媒体卡 | Agent snapshot media collector | 待审查 | timeout 后是否错误扩大成机器离线 |
| WebRTC live | 媒体 Camera | WebRTC session controller | 待审查 | 可以独立于 daemon status 卡存在 |
| Bluetooth audio active | 媒体 Audio/BT | audio diagnostics + daemon mixer | 待审查 | source active 不等于人耳不卡 |

退出标准：

- 每一种“离线/部分在线/不可达/运行中”都有唯一含义。
- 同屏矛盾状态必须有解释，或登记为 bug。

### Phase 3: 安全与恢复按钮审查

目标：修复前先确认“恢复”和“重连 daemon”到底应何时出现。

按钮清单：

| 按钮 | 预期命令/API | 必测场景 |
| --- | --- | --- |
| 停止全部 | `safety.stop_all` | active、daemon unreachable、Agent partial、WebRTC live 中 |
| 启动 daemon | `daemon.start` | daemon stopped/unreachable 时显示；active 时隐藏或禁用 |
| 唤醒机器人 | `robot.resume` | deep standby 时显示；普通离线不得替代 daemon start |
| 深度待机 | `robot.deep_standby` | active 时可用；busy 和 offline 时禁用 |
| 启用电机 | `motors.enable` | active 且非 deep standby |
| 禁用电机 | `motors.disable` | active 且非 deep standby |

必须记录：

- 点击前按钮是否存在。
- 点击后 Agent command response。
- 点击后 daemon status、motor control mode、snapshot runtime mode。
- 是否导致状态在正常和离线之间震荡。
- 若按钮隐藏，隐藏条件是否正确。

退出标准：

- 用户能够从 UI 判断当前应该“启动 daemon”还是“唤醒机器人”。
- 停止全部不得让状态机进入不可恢复或解释不清的中间态。

### Phase 4: 媒体与蓝牙专项审查

目标：把蓝牙卡顿从“感觉卡”变成可复现、有证据、有归因的测试。

#### 4.1 蓝牙音乐独占

前置条件：

- WebRTC live 停止。
- `bluealsa-aplay.service=inactive/disabled`。
- PipeWire/WirePlumber 服务和 socket 状态记录清楚。
- daemon mixer 清空后重新 start Bluetooth source。
- 手机正在连续播放音乐。

采样至少 5 分钟，不再只采 60 秒。

采集：

- 人耳每 30 秒记录：不卡 / 轻微卡 / 每秒卡 / 长停顿。
- daemon mixer：`bufferGapCount`、`maxBufferGapMs`、`droppedBuffers`、QOS/WARNING/ERROR、queue events。
- Agent diagnostics：`audioLoadRisk`、daemon CPU、outputUsers。
- SSH top：daemon、Agent、systemd user、dbus、Bluetooth 相关进程 CPU。
- BlueALSA PCM 是否持续存在。
- 手机是否仍连接、是否切换 codec/profile。

通过标准：

- 人耳确认无每秒级卡顿。
- `bluetooth.active=true` 全程不掉。
- `audiblePathReady=true`。
- 不出现持续增长的 buffer gap/QOS/WARNING/ERROR。
- daemon CPU 和系统 CPU 没有长时间压满。

若 counters 全部正常但人耳仍卡顿：

- 结论必须写成“现有 daemon mixer 指标无法覆盖实际听感卡顿”。
- 下一步审查 BlueALSA/ALSA sink/蓝牙射频/手机 codec，不得继续改 Flutter UI 状态机。

#### 4.2 蓝牙与 WebRTC 冲突

场景：

1. 蓝牙音乐播放中点击 Start live。
2. WebRTC live 中点击 Start Bluetooth source。
3. 蓝牙播放中按住说话。
4. 释放 PTT 后继续播放蓝牙。
5. 停止 live 后蓝牙是否保持 active。

必须记录：

- UI 是否阻止冲突，并显示“蓝牙音乐优先”等明确原因。
- 如果允许，daemon mixer 是否 duck/drop，而不是删除 Bluetooth source。
- PTT 释放后 `bluetooth.active`、`dropReason`、`bufferGapCount` 是否正常。

### Phase 5: WebRTC 语音与回声审查

目标：区分监听模式、按住说话、耳机通话，并停止把 PC 外放当作全双工通过。

按钮/模式：

- 监听模式。
- 按住说话。
- 耳机通话。
- 麦克风静音。
- 远端音频静音/取消静音。
- AEC/NS/AGC 状态显示。

必测：

- answer 是否协商 upstream audio。
- 未协商时按钮是否禁用，并显示硬错误。
- PTT 模式远端音频是否强制静音。
- 耳机通话下是否存在明显回声。
- PC 外放场景只作为负例记录。

通过标准：

- 每个模式都有明确状态机。
- 切换模式不会破坏蓝牙 source。
- 回声测试必须有人耳确认，日志不能替代。

### Phase 6: 诊断与测试有效性审查

目标：找出现有测试为什么没有拦住这些问题。

检查项：

- Widget tests 是否只检查文本存在，而不点击按钮。
- Controller tests 是否验证 command ID，但不验证真实机器状态。
- 是否有 integration_test 覆盖真实 UI 点击。
- 是否有 fake Agent 与 real device smoke 的边界说明。
- 是否有测试覆盖“状态来源互相矛盾”。
- 是否有测试覆盖“Stop All 后状态震荡”。
- 是否有测试覆盖“摄像头 still live 但 daemon status unavailable”。
- 是否有测试覆盖“PTT 后蓝牙仍 active 且 diagnostics 不误报”。

建议新增测试层级：

| 层级 | 目的 | 必须覆盖 |
| --- | --- | --- |
| Dart unit | 模型、状态归一化 | partial/ready/offline 冲突组合 |
| Widget | 按钮显示/禁用原因 | 每个 visible command button |
| Controller fake API | 点击后命令序列 | stop all、daemon start、resume、BT、PTT |
| Integration fake Agent | 真实 UI 点击流程 | 导航、点击、状态更新 |
| Real-device smoke | 机器效果 | 媒体、蓝牙、PTT、状态恢复 |

### Phase 7: 审查报告输出

最终报告必须包含：

- 按钮台账。
- 状态来源矩阵。
- 实机点击证据。
- 蓝牙卡顿专项证据。
- 回声专项证据。
- 现有测试缺口。
- 问题优先级。
- 禁止 fallback 审计。
- 建议修复顺序。

## 当前已知问题清单初稿

| ID | 严重级别 | 现象 | 当前证据 | 下一步 |
| --- | --- | --- | --- | --- |
| AUDIT-001 | P0 | 总览显示 daemon running，但安全面板显示 daemon 不可达 | 用户截图 | 追踪 Overview summary 与 SafetyControlsPanel 使用的 runtime mode 来源 |
| AUDIT-002 | P0 | 停止全部后状态正常/离线震荡 | 用户反馈 | 记录 stop_all 前后 2 分钟 snapshot/live/daemon/health |
| AUDIT-003 | P0 | 用户认为无法连接机器，但摄像头仍有画面、趋势页正常 | 用户反馈 | 建立状态来源矩阵，确认 WebRTC/live 与 daemon REST 的独立性 |
| AUDIT-004 | P0 | 蓝牙音乐仍卡顿 | 用户反馈 | 执行 5 分钟蓝牙专项采样和人耳记录 |
| AUDIT-005 | P1 | 恢复/重连 daemon 入口消失导致不可维护 | 用户反馈 | 审查按钮显示条件，区分 daemon start 与 robot resume |
| AUDIT-006 | P1 | 测试没有覆盖真实点击和机器反应 | 当前测试结构 | 增加 integration fake Agent 与 real-device smoke 计划 |
| AUDIT-007 | P1 | 媒体状态维护分散 | 用户反馈 + 代码结构 | 梳理 MediaController、OverviewController、LiveMonitoringController、ConnectionSummary |

## 通过/失败判定规则

功能只能在满足以下条件时标记 Pass：

1. UI 按钮可见/禁用逻辑符合当前状态。
2. 点击后发送了预期 command/API，且无多余命令。
3. command 返回成功时，机器端状态也达到预期。
4. command 返回失败时，UI 显示硬错误和具体原因。
5. 事件日志包含足够的时间戳和命令信息。
6. 没有 fallback 路径。
7. 真实机器行为由 API/SSH/人耳或人工观察确认。

以下情况必须标记 Fail：

- UI 显示成功但机器端未变化。
- UI 显示离线但仍有其他功能正常，且没有解释。
- 按钮可点击但没有 handler。
- 禁用按钮没有具体原因。
- 点击一个按钮触发不相关的清空、重启、fallback 或静默恢复。
- 蓝牙卡顿仅凭日志“看起来正常”就判定通过。

## 后续执行顺序建议

1. 先审查状态来源和 Stop All 震荡问题。
2. 再审查恢复/启动 daemon/唤醒机器人按钮显示条件。
3. 然后审查媒体页面按钮和 WebRTC/蓝牙冲突。
4. 最后做长时间蓝牙卡顿专项，不再在状态机混乱时继续调音频链路。

状态统一前，不应继续大改蓝牙播放逻辑；否则会把 UI 状态、daemon mixer、Agent diagnostics 和实际听感继续混在一起，导致问题更难维护。
# 强制证据门槛

任何后续“功能审查”必须同时包含以下证据，否则只能标记为 `static pre-audit` 或 `blocked`，不得写成通过：

1. 真实 UI 表面：必须打开 Flutter Windows 应用窗口；如果审查 Web 构建，则必须打开浏览器页面。没有打开应用/浏览器，只能算静态预检。
2. 应用层按钮：实际点击应用中的按钮，记录页面、按钮、可见状态、禁用原因、busy 状态、点击前后截图或可见状态。
3. 应用层状态：记录点击前后的状态 pill、错误提示、snackbar、当前 tab/mode、连接状态、命令结果。
4. 应用层日志：记录 app 事件日志面板和 `flutter run -d windows` 终端输出；如果应用没有足够日志，必须作为 instrumentation 缺陷记录。
5. 机器端状态：记录点击前后的 Agent health/snapshot、daemon status、media/mixer、Bluetooth/WebRTC、进程 CPU/内存。
6. 机器端日志：记录点击窗口内的 `journalctl`、daemon 日志、Agent 日志、BlueALSA/GStreamer 相关日志。
7. 机器端反应：记录真实物理、音频、视频反应；蓝牙音乐和 WebRTC 回声必须包含人工听感确认和时间戳。

只读代码、只看页面渲染、只打 REST API、只看日志、只跑 widget test 都不能作为真实功能验收。
