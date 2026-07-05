# 媒体页面调度联调审查

日期：2026-07-05  
对象：Flutter Windows 媒体页、Control Agent 媒体接口、daemon media runtime/audio mixer  
证据目录：`audit-evidence/media-page-orchestration-audit-20260705-124727`

## 结论

当前问题不是“停止录像”单点错误，而是媒体页缺少统一调度层，导致摄像头硬件可用、daemon runtime 是否运行、WebRTC 是否有画面、是否已有输入帧、存储是否可写、录像是否正在运行这些状态被混用。

直接后果：

- 摄像头 runtime 关闭、没有实时画面、没有可验证输入帧时，页面仍允许点击 `Start recording`。
- Agent/daemon 在 `recordings/start` 阶段没有等待首帧/关键帧或明确判断摄像头输入就绪，先返回成功。
- 失败被推迟到 `recordings/stop` 后由 Agent 检查文件大小暴露为 `media_recording_empty_file`。
- 一次录像尝试失败后，daemon camera runtime 可能遗留在运行态，机器人端继续跑 `snapshot_queue`、`CameraManager`、`v4l2h264enc` 等媒体线程，解释了“前端看似关了但 CPU 仍高”的现象。

本轮没有修改代码。只在保存证据后执行了一次运行态清理：`POST /api/media/runtime` 关闭 `camera=false`、`bluetoothAudio=false`，用于停止遗留采集并验证高占用来源。

## 实机证据

目标机器人：`192.168.1.108`

### 录像失败链路

Agent journal 记录：

- `2026-07-05 05:39:02 BST`：`POST /api/v2/media/recordings/start` 返回 `200 OK`。
- `2026-07-05 05:39:27 BST`：`POST /api/v2/media/recordings/stop` 返回 `200 OK`，随后 Agent 校验输出失败：
  `media_recording_empty_file Recording file is empty or too small after daemon stop`。

对应证据：

- `robot-agent-journal.txt`
- `agent-media-recordings-status.json`
- `daemon-recordings-status.json`

### 遗留高占用

清理前 daemon runtime：

```json
{
  "camera": {
    "enabled": true,
    "running": true,
    "lastReason": "recording_start"
  },
  "bluetoothAudio": {
    "enabled": false,
    "running": false
  }
}
```

同时录像状态是：

```json
{
  "running": false,
  "cameraRunning": true,
  "path": null,
  "sizeBytes": 0
}
```

清理前热点线程包括：

- `snapshot_queue` 约 `99.9%`
- `CameraManager` 约 `10%`
- `queue_w...` 约 `10%`
- `IPAProxy...` 约 `10%`
- `v4l2h26...` 仍在 daemon 线程组内

清理后 runtime：

```json
{
  "camera": {
    "enabled": false,
    "running": false,
    "lastReason": "audit_cleanup_camera_left_running_after_recording"
  },
  "bluetoothAudio": {
    "enabled": false,
    "running": false
  }
}
```

清理 15 秒后 `top -H` 显示 daemon 线程数从 44 降到 27，系统 CPU 空闲约 `97.5%`，热点摄像头线程不再跑热。

对应证据：

- `daemon-media-runtime.json`
- `daemon-runtime-cleanup-response.json`
- `daemon-runtime-after-cleanup.json`
- `daemon-recordings-status-after-cleanup.json`
- `robot-daemon-hot-threads.txt`
- `robot-daemon-hot-threads-after-cleanup-15s.txt`

### 页面状态证据

使用 computer-use 打开 Flutter Windows app 并进入媒体页。清理后后端 runtime 已是 `camera.enabled=false/running=false`，但媒体页摄像头页显示：

- `DAEMON 媒体状态`：`运行中`
- 原始载荷里能看到 `runtime.camera.enabled=false, running=false`
- `WEBRTC`：页面卡片为 `未连接`
- 操作按钮仍暴露：`启动实时画面`、`停止实时画面`、`截图`、`Start recording`、`Refresh quality`
- Status overview 仍列出 `Camera available`，并出现 `WebRTC connected` 文案，和上方 `WEBRTC 未连接` 不一致

对应证据：

- `ui-media-accessibility.txt`
- `ui-overview-accessibility.txt`
- `flutter-run.log`

### 存储与蓝牙现状

媒体库状态：

- mode：`direct-nas`
- mediaRoot：`/mnt/reachy-media`
- exists/readable/writable/ready 均为 `true`

蓝牙/音频状态：

- mixer available：`true`
- mixer running：`false`
- activeSources：`0`
- bluetoothDesired：`false`
- bluetoothReconnectPending：`false`
- trusted phone `C8:68:DE:49:E8:08` 已配对/已信任，但当前 `Connected: no`
- 本轮未做人耳可听确认，蓝牙音频只能判定为机器证据通过到“空闲/未连接”，不能判定播放链路通过

对应证据：

- `agent-media-library-status.json`
- `daemon-audio-mixer-status.json`
- `robot-bluealsa-pcms.txt`
- `ui-media-audio-accessibility.txt`
- `ui-media-bluetooth-accessibility.txt`

## 代码路径审查

### Flutter 页面调度

`lib/src/features/media/media_page.dart`

当前摄像头按钮门禁核心逻辑：

```dart
final livePreviewAvailable = !_cameraHardUnavailable(...);
final mediaRootWritable =
    state.libraryStatus == null || libraryStatus.ready;
final captureAvailable = livePreviewAvailable && mediaRootWritable;
final recordingAvailable = captureAvailable;
```

问题：

- `livePreviewAvailable` 只表示摄像头不是硬故障，不表示 daemon camera runtime 已运行。
- `state.libraryStatus == null` 被当作可写，存储状态尚未加载时会提前放行写操作。
- `recordingAvailable = captureAvailable` 把截图和录像当成相同前置条件；录像实际还需要输入帧、编码/封装链路、录制 pipeline 状态。
- 录像按钮只检查 `agentOnline`、`recordingBusy`、`recording.running`、`recordingAvailable`，没有检查 runtime、WebRTC live、首帧、质量状态或 daemon recording readiness。

`_cameraHardUnavailable()` 只判断：

- daemon media released/unavailable
- source status unavailable/offline
- diagnostic code `daemon_media_released` / `daemon_media_unavailable`

它没有覆盖：

- `media_runtime_camera_disabled`
- WebRTC 未连接
- renderer 没有可见帧
- stream quality incomplete
- capture/recording pipeline 没有输入

### Flutter 控制器

`lib/src/features/media/media_controller.dart`

`startRecording()` 直接调用 `agent.media_recordings_start`，没有本地 preflight。成功后才刷新 recording status。  
`stopRecording()` 直接调用 `agent.media_recordings_stop`，成功后才刷新媒体文件列表。

这意味着页面把“是否应该允许点击”完全压在 UI 计算上，但 UI 又没有足够状态。

### Agent 录像接口

`agent/reachy-control-agent/reachy_control_agent/services/media_operations_route.py`

`_start_recording_now()`：

- 只分配输出路径。
- 调 daemon `recording_start`。
- daemon 返回 ok 就认为 start 成功。
- 不读取 daemon runtime。
- 不等待 first frame/keyframe。
- 不判断 stream quality 或 camera input age。

`_stop_recording_now()`：

- 调 daemon `recording_stop`。
- 然后校验本地文件。
- 文件不存在、过小、不是 MP4 时才失败。

`_validate_recording_stop_payload()` 当前把 `<=4096` bytes 归为 `media_recording_empty_file`。这个校验本身合理，但它发生得太晚，用户已经完成了“开始录像 -> 停止录像”的错误流程。

### Daemon media server

`external/reachy_mini/src/reachy_mini/media/media_server.py`

`start_recording()` 会执行：

- `start_camera_runtime("recording_start")`
- 从 `video_tee` 拉一路到 `x264enc ! mp4mux ! filesink`
- `sync_state_with_parent()`
- 立刻记录 `_recording_start_monotonic`
- 返回 `recording_status()`

缺口：

- 没有等待 tee 分支收到首个 buffer。
- 没有等待 encoder/muxer 写入有效 MP4 header 或关键帧。
- 如果 recording 自己拉起了 camera runtime，`stop_recording()` 没有基于 owner/lease 自动释放 camera runtime。

`stream_quality_status()` 在 runtime disabled 时会返回 `media_runtime_camera_disabled`；runtime enabled 但质量字段未暴露时返回 `stream_quality_metrics_incomplete`。这两个状态都不应该被 UI 当成“摄像头硬件不可用”，但应该进入操作门禁和文案。

### 蓝牙/音频调度

`lib/src/features/media/media_models.dart` 已能归一化：

- `bluetoothRunning`
- `bluetoothWaitingForAudio`
- `audiblePathReady`
- `bluetoothFailed`
- stutter/gap/queue 风险

`agent/.../command_bluetooth_audio.py` 也允许 `waitingForAudio` / `waitingForDevice` 作为 start 成功的可恢复状态。

缺口在页面调度：

- 音频页仍把“WebRTC 音频焦点清理”、“启动蓝牙音源”、“清空 mixer”、“实际可听状态”放在同一个操作面板，没有独立的 operation readiness。
- `_cameraBluetoothInterlockActive()` 当前直接 `return false`，所以摄像头与蓝牙之间没有真实仲裁。
- 蓝牙页可以连接/断开设备，音频页可以启动/停止 source，但两个页没有统一展示“设备连接态 -> source desired -> waitingForAudio -> active -> audiblePathReady”的完整链路。

## 状态权威矩阵

| 状态域 | 当前来源 | 当前问题 | 建议权威 |
| --- | --- | --- | --- |
| 摄像头硬件可用 | daemon `/api/media/status`、Agent camera catalog | 被页面显示成“运行中” | 只代表 hardware/source available |
| daemon camera runtime | daemon `/api/media/runtime` | UI 原始载荷可见，但按钮门禁未使用 | 所有采集/录像/质量动作必须读取 |
| WebRTC 会话 | Flutter session state、Agent websocket | Status overview 文案与上方卡片不一致 | 只代表信令/peer，不代表可录制 |
| 实际可见帧 | Flutter renderer/frame counters | 当前没有进入录像门禁 | Start live 的成功条件 |
| 录像输入帧 | daemon tee/recording branch | 当前缺失 | daemon recording readiness/first buffer |
| 存储可写 | Agent media library status | `null` 被当作 ready | unknown 时禁用写操作并显示 loading |
| 录像运行态 | daemon/Agent recording status | start 可早成功，stop 才发现空文件 | start 必须返回 ready 或明确失败 |
| 蓝牙设备连接 | Agent bluetooth status | 音频页与蓝牙页分裂 | 作为 source 启动前置或 waiting reason |
| 蓝牙可听链路 | daemon audio mixer | 已有字段但 UI 没形成完整状态机 | `audiblePathReady` 为最终在线依据 |

## 缺陷清单

### MEDIA-SCHED-001：录像按钮门禁过宽

严重级别：高  
证据：`ui-media-accessibility.txt`、`media_page.dart`

`Start recording` 在 `camera runtime disabled`、`WebRTC 未连接`、无可见帧时仍可点击。应改为基于 operation readiness，而不是 `recordingAvailable = captureAvailable`。

### MEDIA-SCHED-002：录像 start 缺少首帧/关键帧 preflight

严重级别：高  
证据：`media_operations_route.py`、`media_server.py`、`robot-agent-journal.txt`

Agent/daemon 在 start 阶段没有证明录制 pipeline 已收到有效视频输入。错误延迟到 stop 后暴露为空文件。

### MEDIA-SCHED-003：录像结束不释放由录像拉起的 camera runtime

严重级别：高  
证据：`daemon-media-runtime.json`、`daemon-recordings-status.json`、`robot-daemon-hot-threads.txt`

录像已停止但 `camera.running=true`，`lastReason=recording_start`，导致高占用线程继续运行。需要 runtime owner/lease 或引用计数。

### MEDIA-SCHED-004：媒体状态文案混用

严重级别：中高  
证据：`ui-media-accessibility.txt`

页面显示 `DAEMON 媒体状态：运行中`，但原始载荷里 camera runtime 是 disabled/running false。这里把 daemon media available 和 runtime running 混成了一个“运行中”。

### MEDIA-SCHED-005：WebRTC 状态显示不一致

严重级别：中  
证据：`ui-media-accessibility.txt`

上方卡片显示 `WEBRTC 未连接`，Status overview 同屏显示 `WebRTC connected`。应拆成 `WebRTC runtime available`、`session connected`、`renderer visible`。

### MEDIA-SCHED-006：存储 unknown 被当作 writable

严重级别：中  
证据：`media_page.dart`

`state.libraryStatus == null || libraryStatus.ready` 会让存储状态未加载时放行截图/录像。写操作应在 storage ready 明确为 true 后才启用。

### MEDIA-SCHED-007：截图和录像共享同一 readiness

严重级别：中  
证据：`media_page.dart`

截图可以是一次性显式采集，录像是持续 pipeline 和文件封装，不能共享同一个 `captureAvailable`。

### MEDIA-SCHED-008：蓝牙音频缺少跨页状态机

严重级别：中  
证据：`ui-media-audio-accessibility.txt`、`ui-media-bluetooth-accessibility.txt`

当前字段足够表达 `waiting/active/audible`，但页面没有把“设备连接、音源 desired、等待手机音频、可听链路”串成一个可解释状态。人耳可听状态仍需要现场确认。

### MEDIA-SCHED-009：摄像头/蓝牙互斥仲裁未实现

严重级别：中  
证据：`media_page.dart`

`_cameraBluetoothInterlockActive()` 直接返回 false。页面没有真正阻止或解释摄像头、WebRTC 音频、蓝牙 A2DP 同时抢资源的场景。

## 建议的整体调度方案

不要只局部禁用一个录像按钮。建议在 Flutter 媒体页引入统一的 `MediaOperationReadiness` 或 `MediaSchedulerState`，所有按钮只读取这个对象。

### 状态分层

建议分成 6 层：

1. `hardware`: camera/audio/bluetooth/storage 是否存在、可访问。
2. `runtime`: daemon camera/bluetoothAudio gate enabled/running、owner、lastReason。
3. `transport`: WebRTC session/signaling/peer/renderer visible。
4. `input`: camera first frame、frame age、quality metrics、recording branch first buffer。
5. `output`: mediaRoot writable、recording file path、muxer state、audio audible path。
6. `operation`: 当前按钮操作是否 busy、可重试、需要恢复、需要清理。

### 操作门禁

建议每个操作有独立 preflight：

- `canStartLive`: Agent online + WebRTC runtime available + camera not hard unavailable + camera runtime can be enabled。
- `canStopLive`: WebRTC session not idle；停止后 best-effort 释放 camera runtime owner。
- `canCaptureStill`: storage ready + camera can be started + capture first frame timeout；不要求 WebRTC 已 live。
- `canStartRecording`: storage ready + camera runtime enabled/running + recording branch first buffer/keyframe ready；否则返回 `media_recording_camera_not_ready` 或 `media_recording_no_frames`。
- `canStopRecording`: daemon/Agent recording running；如果 stale，则显示“恢复/清理录制状态”，不要显示普通 stop。
- `canRefreshQuality`: 只读操作，允许点击，但结果必须显示为 `runtime disabled` 或 `metrics incomplete`，不作为硬故障。
- `canStartBluetoothAudio`: Bluetooth service online + target device connected/trusted 或明确进入 `waitingForDevice`；source 启动后以 `waitingForAudio/active/audiblePathReady` 分级显示。
- `canStopBluetoothAudio`: source running/desired/reconnect pending 任一为 true 时可停止。

### Agent/daemon 合同

建议新增或规范化返回字段：

- `cameraRuntime.enabled/running/owner/lastReason`
- `cameraInput.firstFrameSeen`
- `cameraInput.lastFrameAt`
- `cameraInput.frameAgeMs`
- `recording.inputReady`
- `recording.branchState`
- `recording.firstBufferAt`
- `recording.firstKeyframeAt`
- `recording.ownerStartedRuntime`

`recordings/start` 必须满足以下之一：

- 返回 success，且 `recording.running=true`、`inputReady=true`。
- 返回结构化失败，例如 `media_recording_camera_not_ready`、`media_recording_no_frames`、`media_recording_storage_not_ready`。

`recordings/stop` 不应承担“发现没有录到东西”的第一责任；它可以继续校验文件，但这应是保护线，不是主要门禁。

### Runtime owner/lease

daemon camera runtime 需要 owner/lease：

- `livePreview` owner：由 WebRTC start/stop 持有。
- `capture` owner：一次性 acquire/release。
- `recording` owner：start 持有，stop 释放。
- 多 owner 可引用计数；最后一个 owner 释放时 camera runtime 才停。

这样可以避免录像失败后 `lastReason=recording_start` 的 camera runtime 残留。

### UI 文案

按钮禁用时需要明确原因：

- `摄像头未启动，请先启动实时画面或允许录像启动摄像头`
- `摄像头没有输入帧，无法开始录像`
- `存储状态加载中`
- `NAS 不可写`
- `蓝牙设备未连接，启动后将等待设备`
- `蓝牙音源已建立，等待手机播放音频`

Status overview 建议拆成：

- Camera hardware available
- Camera runtime running
- WebRTC session connected
- Renderer visible
- Recording input ready
- Storage writable

## 回归测试建议

### 摄像头/录像

1. camera runtime disabled、WebRTC idle、storage ready：`Start recording` 应禁用或点击后立即返回 `media_recording_camera_not_ready`，不能创建空文件。
2. 启动实时画面但 renderer 无可见帧：录像不可开始，提示 renderer/input frame 问题。
3. camera runtime running 且 first frame ready：开始录像后 daemon 返回 `inputReady=true`。
4. 停止录像后文件大于阈值且 MP4 header 有效。
5. 停止录像后 10 秒内，如果没有 live/capture owner，`camera.running=false`，热点线程不再跑热。
6. `Refresh quality` 在 camera runtime disabled 时只显示 runtime disabled，不影响按钮状态为“摄像头硬故障”。

### 存储

1. media library status loading：截图/录像写操作禁用，显示“存储状态加载中”。
2. NAS 不可写：截图/录像禁用，读列表仍可尝试并显示只读/错误状态。
3. NAS 恢复可写：刷新后写操作恢复。

### 蓝牙/音频

1. 手机未连接：启动蓝牙音频要么禁用并提示连接手机，要么进入明确 `waitingForDevice`。
2. 手机连接但未播放：显示 `waitingForAudio`，不是失败。
3. 手机播放：daemon mixer `active=true`、`audiblePathReady=true`，现场人耳确认机器扬声器出声。
4. 暂停/恢复：UI 在 waiting 和 active 间切换，不能要求手动 clear mixer。
5. 停止蓝牙音频：`bluetoothDesired=false`、无 reconnect pending、无 bluetooth source。
6. 摄像头 live + 蓝牙音频同时操作：必须有明确仲裁策略和状态文案。

## 当前不通过项

- 录像前置条件：不通过。
- 录像失败后的 runtime 释放：不通过。
- 摄像头状态显示一致性：不通过。
- 存储 unknown 写操作门禁：不通过。
- 蓝牙现场可听验收：本轮未执行，不能判定通过。

## 当前可通过项

- Agent/daemon 基本在线。
- NAS 媒体根目录当前可读写。
- daemon audio mixer 当前可用且空闲。
- trusted phone 信息可从蓝牙服务读取。
- runtime gate 可手动关闭并停止摄像头热点采集。
