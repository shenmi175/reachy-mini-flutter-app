# 媒体页面全量联调评估 - 2026-07-05

本文件补全 `docs/media-page-orchestration-audit-20260705.md` 中偏摄像头的结论，范围覆盖媒体页四个页签：摄像头、媒体库、音频、蓝牙，以及它们之间的状态切换和资源互斥。本文是审查评估文档，不包含业务代码修复。

## 结论

当前媒体页不是一个统一调度器，而是多个局部控制面并列：摄像头 WebRTC、录像/截图、媒体库、daemon mixer、BlueALSA、蓝牙设备管理各自读取不同状态源。结果是局部功能可以成立，但全局状态会互相矛盾。

最关键的问题：

1. 摄像头实时画面可以从真实 UI 启动并看到机器画面，但停止后 UI 仍显示 `DAEMON 媒体状态: 运行中` 和 `WebRTC connected`，而 daemon runtime 已经是 `camera.enabled=false/running=false`。
2. 蓝牙手机当前已连接且 BlueALSA 有 A2DP stream，但 daemon mixer 的 `bluetoothAudio` runtime 关闭，`audiblePathReady=false`，Agent 明确报 `audio_stream_not_audible`。也就是“手机在播/BlueALSA 有流”不等于“机器人扬声器可听”。
3. 启动蓝牙音频会静音 WebRTC；反向不成立。点击实时摄像头或 WebRTC 语音时，代码只记录“Bluetooth source remains owned by daemon”，没有停止、暂停、duck 或恢复蓝牙音源。
4. 录像按钮只检查 Agent 在线、recording busy 和粗略 camera availability，不检查 camera runtime、可见帧、首帧、存储可写和质量状态。因此摄像头关闭/无输入时仍可启动录像，后续 stop 生成空文件错误。
5. 媒体库页面只读列表是可用的，但 Agent 暴露的下载、缩略图、归档、删除接口没有 UI 控件；文件管理链路没有联调闭环。列表中还存在 `sizeBytes=0` 的录像文件，被作为普通文件显示。

## 证据

证据目录：`audit-evidence/media-page-full-audit-20260705-132352`

主要证据文件：

| 证据 | 文件 |
| --- | --- |
| 四个页签 UI 树和截图 | `ui-media-camera-*`, `ui-media-library-*`, `ui-media-audio-*`, `ui-media-bluetooth-*` |
| 启动实时画面前后 UI | `scenario-camera-before-start-ui.txt`, `scenario-camera-after-start-screenshot.jpg` |
| 停止实时画面后 UI | `scenario-camera-after-stop-screenshot.jpg`, `scenario-camera-after-stop-ui.txt` |
| daemon runtime/mixer | `daemon-media-runtime.json`, `daemon-audio-mixer-status.json`, `scenario-after-*-daemon-*` |
| Agent 媒体/音频/蓝牙 | `agent-cameras.json`, `agent-audio-diagnostics.json`, `agent-bluetooth-status.json`, `agent-media-library-*.json` |
| 机器人线程/BlueALSA | `robot-thread-top.txt`, `robot-bluealsa-pcms.txt`, `scenario-after-stop-plus20-robot-state.txt` |

证据边界：

- 真实 UI 已打开并点击了“启动实时画面”和“停止实时画面”。
- 没有点击录像、截图、清空 mixer、修复音频、配对、忘记设备、设默认音频路由等有写入或破坏性副作用的按钮。
- 没有人耳现场确认扬声器是否出声；所有蓝牙声音结论只能标记为机器证据，不标记为可听通过。
- 当前 app 没有完整 Flutter terminal log 文件；使用了 UI 事件日志文本和后端/机器人证据。

## 当前实机状态

采集时间：Windows 2026-07-05 13:23-13:36，机器人本地日志时间约 06:25-06:36 BST。

| 项目 | 证据 | 结论 |
| --- | --- | --- |
| 摄像头 runtime 初始状态 | `daemon-media-runtime.json` | `camera.enabled=false`, `camera.running=false` |
| 蓝牙 runtime 初始状态 | `daemon-audio-mixer-status.json` | `bluetoothAudio.enabled=false`, `bluetoothDesired=false`, no sources |
| 蓝牙设备 | `agent-bluetooth-status.json` | `Mate 60 RS` 已连接、已配对、已信任、支持 A2DP |
| BlueALSA stream | `agent-audio-diagnostics.json`, `robot-bluealsa-pcms.txt` | A2DP PCM 存在，`streamActive=true` |
| 机器人扬声器路径 | `agent-audio-diagnostics.json` | `audiblePathReady=false`, `audio_stream_not_audible` |
| 媒体库 | `post-ui-agent-media-library-status.json` | NFS automount 触发后 ready/readable/writable |
| 媒体文件 | `post-ui-agent-media-library-files.json` | 9 个文件，其中 2 个录像 `sizeBytes=0` |
| 停止实时画面 20 秒后 | `scenario-after-stop-plus20-*` | camera runtime 仍关闭；daemon CPU 约 24.4%-25.5%；无 camera 热线程 |

## 完整接口清单

### 页面和数据源

| 页面区域 | Flutter 入口 | 主要状态源 |
| --- | --- | --- |
| 媒体页页签 | `lib/src/features/media/media_page.dart:104/1672/1897/2352` | `MediaState`, Agent snapshot, dedicated media refresh |
| 媒体读刷新 | `media_controller.dart:134` | `GET /api/v2/media/library/status`, `GET /api/v2/media/library/files?limit=100`, `GET /api/v2/media/recordings/status`, `GET /api/v2/media/stream-quality` |
| 摄像头源 | `GET /api/v2/cameras` | daemon `/api/camera/specs`, `/api/media/status`, `/api/media/runtime`, recordings/quality |
| 音频状态 | `GET /api/v2/audio/routes`, `GET /api/v2/audio/diagnostics` | daemon mixer `/api/media/audio-mixer/status`, BlueALSA, volume endpoints |
| 蓝牙状态 | `GET /api/v2/bluetooth/status`, `GET /api/v2/bluetooth/devices` | `bluetoothctl`, BlueALSA backend |

### 摄像头页签

| 控件/状态 | Flutter handler | Agent/daemon 接口 | 当前问题 |
| --- | --- | --- | --- |
| 启动实时画面 | `controller.startDaemonWebRtc` -> `DaemonWebRtcSessionController.start` | command `media.camera_runtime.start` -> daemon `POST /api/media/runtime`; WebSocket `WS /ws/v2/daemon-webrtc` | 可启动且能看到画面；不处理蓝牙音频互斥 |
| 停止实时画面 | `controller.stopDaemonWebRtc` | command `media.webrtc_ptt.stop`; close WS/peer; command `media.camera_runtime.stop` -> daemon runtime false | runtime 释放成功；UI 状态仍显示 `WebRTC connected` |
| 截图 | `controller.captureStill` | `POST /api/v2/media/camera/captures` -> daemon `/api/media/camera/capture`; 成功后刷新媒体库 | 未实测；需要摄像头 ready/首帧/存储 ready 门禁 |
| Start recording | `controller.startRecording` | `POST /api/v2/media/recordings/start` -> daemon `/api/media/recordings/start` | 当前在 camera runtime disabled 时仍可点；应提示摄像头问题或禁用 |
| Stop recording | `controller.stopRecording` | `POST /api/v2/media/recordings/stop` -> daemon `/api/media/recordings/stop`; 成功后刷新 files | 既有证据显示空文件错误 `media_recording_empty_file` |
| Refresh quality | `controller.refreshStreamQuality` | `GET /api/v2/media/stream-quality` -> daemon `/api/media/stream-quality` | 摄像头关闭时 `media_runtime_camera_disabled`；运行中仍可能 `stream_quality_metrics_incomplete` |
| 语音模式 | `controller.setWebRtcAudioMode` | local peer audio + `media.webrtc_ptt.start/stop` + `media.clear_incoming_audio` | 与蓝牙音源没有统一 audio focus |
| 按住说话 | `controller.setPushToTalkActive` | `media.webrtc_ptt.start/stop`, `media.clear_incoming_audio` | answer 无 upstream audio 时 PTT 被阻断；UI 需明确 |
| 远端音频静音 | `controller.setRemoteAudioMuted` | Flutter WebRTC peer local control | 停止实时画面后应保证不再接收机器端声音，目前只靠 peer close 和状态清理 |

### 媒体库页签

| 控件/接口 | Flutter/Agent | 当前问题 |
| --- | --- | --- |
| 刷新媒体 | `controller.refresh` | 同时读 status/files/recording/quality；读接口可用 |
| 文件列表 | `GET /api/v2/media/library/files` | UI 显示 9 个文件；缺少大小/异常突出显示，0-byte 录像被正常列出 |
| 媒体库状态 | `GET /api/v2/media/library/status` | NFS automount 初始可能显示 not ready，后续 list/status 触发挂载后 ready；UI 需要区分“挂载中/已恢复/陈旧状态” |
| 下载 | `GET /api/v2/media/library/files/{file_id}/download` | Agent 有接口，页面显示“延后到第 8 阶段”，没有控件 |
| 缩略图 | `GET /api/v2/media/library/files/{file_id}/thumbnail` | Agent 有接口，页面未展示缩略图 |
| 归档 | `POST /api/v2/media/library/files/{file_id}/archive` | Agent 有接口，页面无控件 |
| 删除 | `DELETE /api/v2/media/library/files/{file_id}` | Agent 有接口，页面无控件 |
| 更新配置 | `PUT /api/v2/media/library/config` | Agent 有接口，媒体页无配置入口 |

### 音频页签

| 控件/状态 | Command/API | 当前问题 |
| --- | --- | --- |
| 输出音量 | `audio.set_output_volume` -> daemon volume set | 可改全局输出；未与 WebRTC/蓝牙活动状态互斥 |
| 麦克风音量 | `audio.set_microphone_volume` -> daemon mic volume set | 可改全局输入；未与 WebRTC PTT 状态互斥 |
| 修复音频服务 | `audio.repair_restart_user_audio` | 有确认；未点击。属于服务变更，不应作为普通恢复路径静默触发 |
| 启动蓝牙音频源 | `prepareBluetoothAudioPlayback` then `media.bluetooth_audio.start` -> daemon `/api/media/audio-mixer/bluetooth/start` | 启动前会静音 WebRTC；但若 BlueALSA 已有 stream 且 mixer 未启，页面只显示“源未激活” |
| 停止蓝牙音频源 | `media.bluetooth_audio.stop` -> daemon `/api/media/audio-mixer/bluetooth/stop` | 只看 daemon mixer source；不会断开 BlueALSA stream |
| 清空音频混音器 | `media.audio_mixer.clear` -> daemon `/api/media/audio-mixer/clear` | 有破坏性副作用但无确认；不应成为常规状态恢复依赖 |
| 设为默认路由 | `audio.route_default` | 当前只有 `bluealsa-reachy-speaker`，但缺少与 mixer speaker path 的冲突提示 |

### 蓝牙页签

| 控件/状态 | Command/API | 当前问题 |
| --- | --- | --- |
| 开启配对 | `bluetooth.pairing_start` | 未点击；会改变 discoverable/pairing 状态 |
| 关闭配对 | `bluetooth.pairing_stop` | 仅 pairing active 时可用 |
| 信任 | `bluetooth.device_trust` | 有确认；对已信任设备仍显示可点，语义应改为状态或禁用 |
| 连接 | `bluetooth.device_connect` | 仅未连接时可用 |
| 断开 | `bluetooth.device_disconnect` | 对已连接设备可用；无确认 |
| 忘记 | `bluetooth.device_forget` | 有确认且 destructive；未点击 |
| 蓝牙音频源状态 | daemon mixer status | 当前显示 `--`，但 BlueALSA stream active；UI 应同时显示“手机 A2DP 已流入但未接入 speaker mixer” |

## 功能状态流程

### 实时摄像头流程

```mermaid
flowchart LR
  A["点击 启动实时画面"] --> B["media.camera_runtime.start"]
  B --> C["daemon POST /api/media/runtime camera=true"]
  C --> D["连接 /ws/v2/daemon-webrtc"]
  D --> E["WebRTC answer/remote track"]
  E --> F["Flutter renderer 显示画面"]
  F --> G["点击 停止实时画面"]
  G --> H["media.webrtc_ptt.stop + close peer/socket"]
  H --> I["media.camera_runtime.stop"]
  I --> J["daemon camera=false/running=false"]
```

实测结果：

- `scenario-camera-after-start-screenshot.jpg`：前端出现机器摄像头画面。
- `scenario-after-start-daemon-runtime.json`：`camera.enabled=true/running=true`。
- `scenario-after-start-daemon-mixer.json`：mixer 仍 `running=false`, `webrtc=[]`, `incomingAudioPeers=0`。
- `scenario-after-stop-daemon-runtime.json`：`camera.enabled=false/running=false`。
- `scenario-camera-after-stop-ui.txt`：UI 仍显示 `WebRTC connected`，属于状态未收敛。

### 录像/截图/存储流程

```mermaid
flowchart LR
  A["截图"] --> B["POST /api/v2/media/camera/captures"]
  B --> C["daemon camera capture"]
  C --> D["写入 /mnt/reachy-media/captures"]
  D --> E["刷新 library status/files"]

  R1["Start recording"] --> R2["POST /api/v2/media/recordings/start"]
  R2 --> R3["daemon recording pipeline"]
  R3 --> R4["Stop recording"]
  R4 --> R5["POST /api/v2/media/recordings/stop"]
  R5 --> R6["写入 recordings + 刷新 files"]
```

当前缺口：

- Start recording 没有检查 camera runtime 和可见帧。摄像头关闭、WebRTC 未连接、quality unavailable 时仍显示可用。
- Stop recording 后如果文件为空，UI 只显示后端错误，没有把根因回指到“录像前无有效摄像头输入”。
- 文件列表已有 0 字节录像，应作为损坏/无效文件显示，而不是普通历史文件。

### 蓝牙音频流程

```mermaid
flowchart LR
  A["手机连接/播放"] --> B["BlueALSA A2DP PCM active"]
  B --> C{"daemon mixer bluetoothAudio enabled?"}
  C -- no --> D["UI 应显示: 有手机流但未接入扬声器"]
  C -- yes --> E["bluealsasrc -> audiomixer -> reachy speaker"]
  E --> F{"audiblePathReady?"}
  F -- yes --> G["机器扬声器可听"]
  F -- no --> H["audio_stream_not_audible"]
```

当前证据：

- `agent-audio-diagnostics.json`：`playback.streamActive=true`, `activePcms=[...C8:68:DE:49:E8:08...]`。
- `daemon-audio-mixer-status.json`：`sources=[]`, `bluetoothDesired=false`, `audiblePathReady=false`。
- 所以当前是“手机 A2DP 流存在，但未进入 daemon speaker mixer”。

### WebRTC 与蓝牙音频互斥流程

现有代码是单向的：

```mermaid
flowchart TD
  BT["启动蓝牙音频源"] --> Prep["prepareBluetoothAudioPlayback"]
  Prep --> Mute["peer local audio off + remote muted"]
  Mute --> PttOff["media.webrtc_ptt.stop + clear incoming audio"]
  Mute --> BTStart["media.bluetooth_audio.start"]

  Cam["启动实时摄像头/语音"] --> CamRuntime["media.camera_runtime.start"]
  CamRuntime --> WebRTC["WebRTC session"]
  WebRTC --> Focus["acquireVoiceAudioFocus"]
  Focus --> LogOnly["只记录 Bluetooth remains owned by daemon"]
```

应有行为：

- 如果 daemon Bluetooth source 正在 active/audible，点击实时摄像头或 WebRTC 语音前必须进入统一 audio focus：
  - 暂停/停止 daemon bluetooth source，或显式 duck；
  - 记录 suspend token；
  - 打开 WebRTC 所需的 incoming/remote/local audio；
  - 停止实时画面后关闭 PTT、clear incoming、确认 `incomingAudioPeers=0`；
  - 是否恢复蓝牙应由策略决定并在 UI 明示。
- 当前行为：没有调用 `media.bluetooth_audio.stop`，没有 duck 状态，只有日志。

## 状态源矩阵

| 状态 | 权威来源 | 当前 UI 使用风险 |
| --- | --- | --- |
| 摄像头硬件可用 | `GET /api/v2/cameras`, daemon camera specs | 不等于 camera runtime running，也不等于有可见帧 |
| 摄像头正在采集 | daemon `/api/media/runtime` `camera.running` | UI 把 daemon media available 显示成“运行中” |
| WebRTC 连接 | Flutter session state + peer connection | Status overview 停止后仍显示 connected |
| 画面可见 | Flutter renderer actual surface/frame size | 不能只用 WebRTC connected/decoded frames |
| 录像可开始 | camera running + first frame + storage writable + no recording | 现在只用粗略 availability |
| 媒体库 ready | Agent media library status | Automount 状态会变化，需刷新并显示挂载中 |
| 文件有效 | library item `sizeBytes`, mime, category, errors | 0-byte recording 未标记损坏 |
| 手机蓝牙连接 | Bluetooth status/devices | 不等于音频可听 |
| A2DP 有流 | BlueALSA active PCM | 不等于 daemon mixer source active |
| 扬声器可听 | daemon mixer `audiblePathReady` | 页面部分地方仍以 playback streamActive/connected 诱导判断 |
| WebRTC 接收机器端声音 | peer remote audio state + daemon mixer `incomingAudioPeers` | 停止后缺少显式 UI 断言 |

## 控件审查表

| ID | 控件 | 实测方式 | 结果 | 缺陷 |
| --- | --- | --- | --- | --- |
| MEDIA-CAM-START | 启动实时画面 | 真实 UI 点击 | 通过机器证据：画面可见，runtime true | 无蓝牙互斥调度 |
| MEDIA-CAM-STOP | 停止实时画面 | 真实 UI 点击 | runtime false，画面停止 | UI 仍显示 WebRTC connected |
| MEDIA-CAM-CAPTURE | 截图 | 未点击，避免额外写入 | 代码路径完整 | 需要 camera/frame/storage 门禁 |
| MEDIA-CAM-REC-START | Start recording | 未点击；已有空文件失败证据 | 当前不应在 runtime disabled 时可用 | 门禁错误 |
| MEDIA-CAM-REC-STOP | Stop recording | 未点击；已有空文件失败证据 | 空文件错误会浮到 UI | 根因提示不足 |
| MEDIA-CAM-QUALITY | Refresh quality | 未点击；HTTP 探测 | disabled/incomplete 被当作不可用 | 状态语义不清 |
| MEDIA-LIB-REFRESH | 刷新媒体 | 页签采样 + HTTP 探测 | 读列表可用 | 缺少挂载中/陈旧状态解释 |
| MEDIA-LIB-FILE-ACTIONS | 下载/缩略图/归档/删除 | 未点击；无 UI 控件 | Agent 接口存在，页面没有闭环 | 功能面不完整 |
| MEDIA-AUDIO-VOLUME | 输出/麦克风音量 | 未点击，避免改音量 | 命令路径存在 | 缺少活动流互斥 |
| MEDIA-AUDIO-REPAIR | 修复音频服务 | 未点击，有确认 | 服务变更路径存在 | 不应作为静默 fallback |
| MEDIA-AUDIO-BT-START | 启动蓝牙音频源 | 未点击 | 当前手机 connected + A2DP stream active，但 mixer source inactive | 状态表达不足 |
| MEDIA-AUDIO-BT-STOP | 停止蓝牙音频源 | 未点击 | 只停止 daemon source，不等于断开手机流 | UI 文案需区分 |
| MEDIA-AUDIO-CLEAR | 清空音频混音器 | 未点击，破坏性 | 无确认 | 高风险常规按钮 |
| MEDIA-BT-PAIR | 开启/关闭配对 | 未点击，改变配对状态 | 路径存在 | 应显示影响范围 |
| MEDIA-BT-DEVICE | 信任/连接/断开/忘记 | 未点击 | 信任/连接/忘记有确认，断开无确认 | 已信任仍可点“信任”语义不佳 |
| MEDIA-WEBRTC-AUDIO | 语音模式/PTT/远端音频 | 未点击 | PTT 被 upstream audio 阻断 | 与蓝牙 audio focus 未统一 |

## 缺陷列表

| 缺陷 ID | 严重度 | 问题 | 证据 |
| --- | --- | --- | --- |
| MEDIA-FULL-001 | P0 | 缺少统一媒体调度器，摄像头、WebRTC 音频、蓝牙音频、录制、存储各自判断状态 | 代码路径分散；`_cameraBluetoothInterlockActive()` 固定 `false` |
| MEDIA-FULL-002 | P0 | WebRTC 启动不暂停/停止 active Bluetooth audio source；当前只有反向静音 | `daemon_webrtc_session_controller.dart:441`, `:990` |
| MEDIA-FULL-003 | P0 | 录像按钮在 camera runtime disabled/无可见帧时仍可点击 | `ui-media-camera-accessibility.txt`, previous empty-file evidence |
| MEDIA-FULL-004 | P1 | 停止实时画面后 UI 状态未收敛，仍显示 `WebRTC connected` | `scenario-camera-after-stop-ui.txt` |
| MEDIA-FULL-005 | P1 | daemon media available 被显示成“运行中”，与 runtime false 冲突 | `ui-media-camera-accessibility.txt`, `daemon-media-runtime.json` |
| MEDIA-FULL-006 | P1 | BlueALSA stream active 但 mixer off/audible false 时，UI 没有明确提示“未接入扬声器” | `agent-audio-diagnostics.json`, `ui-media-audio-accessibility.txt` |
| MEDIA-FULL-007 | P1 | 文件管理接口存在但媒体页无下载/缩略图/归档/删除控件 | Agent router + `ui-media-library-accessibility.txt` |
| MEDIA-FULL-008 | P1 | 0-byte 录像文件被作为普通媒体文件展示 | `post-ui-agent-media-library-files.json` |
| MEDIA-FULL-009 | P1 | `stream_quality_metrics_incomplete` 与 `media_runtime_camera_disabled` 都会推动“质量不可用”，UI 未区分“未启动/指标未实现/故障” | `scenario-after-start-agent-stream-quality.json`, `scenario-after-stop-agent-stream-quality.json` |
| MEDIA-FULL-010 | P2 | clear mixer 无确认且容易被当作恢复手段 | `media_page.dart:2198-2214` |
| MEDIA-FULL-011 | P2 | 已信任蓝牙设备仍显示“信任”可点击 | `ui-media-bluetooth-accessibility.txt` |
| MEDIA-FULL-012 | P2 | 机器人日志 unit 名称采集为空，现场审计缺少稳定 journal 源 | `robot-daemon-journal-tail.txt`, `robot-agent-journal-tail.txt` |

## 推荐的全局状态机

不要继续按按钮各自修。媒体页应先有一个统一 scheduler，至少包含这些资源：

| Resource | 状态 | Owner |
| --- | --- | --- |
| cameraRuntime | disabled, starting, running, stopping, failed | livePreview, capture, recording |
| videoFrames | none, waitingFirstFrame, visible, stalled | WebRTC renderer / daemon stream |
| recording | idle, starting, recording, stopping, failedEmptyFile | recording |
| mediaStorage | unknown, automounting, ready, readOnly, unavailable | media library |
| bluetoothDevice | disconnected, connectedNoStream, streamActive | bluetooth |
| bluetoothSpeakerSource | disabled, waitingForDevice, waitingForAudio, active, audible, failed | daemon mixer |
| webRtcVoice | off, listenOnly, pttReady, pttActive, headsetActive, blockedNoUpstream | WebRTC |
| audioFocus | idle, bluetoothOwnsSpeaker, webRtcOwnsSpeaker, suspendedBluetoothForWebRtc | scheduler |

目标规则：

1. `Start recording` 只有在 `cameraRuntime.running && videoFrames.visible && mediaStorage.ready` 时启用；否则点击应给出“摄像头未启动/无画面/存储未就绪”的明确提示。
2. `Stop recording` 只在 `recording.recording` 时启用；如果 daemon 报空文件，UI 应显示根因和失败文件处理状态。
3. `Start live` 前如果 `bluetoothSpeakerSource.audible`，scheduler 必须显式执行 suspend/duck/stop，并记录恢复策略。
4. `Stop live` 后必须确认 `cameraRuntime=false`、`webRtcVoice=off`、`incomingAudioPeers=0`、`remoteAudioActive=false`，UI 才能显示完全停止。
5. 蓝牙页要同时显示三层状态：设备 connected、BlueALSA stream active、daemon mixer audible。只有第三层可作为“机器人有声音”的通过条件。
6. 媒体库文件列表要标记 `sizeBytes=0`、缺缩略图、已归档、下载可用性；不能只显示路径。

## 下一轮真实验收计划

在做修复前，先按以下矩阵确认目标行为：

1. 手机播放音乐，点击“启动蓝牙音频源”，人耳确认机器扬声器连续 60 秒出声；同时保存 daemon mixer `audiblePathReady=true`。
2. 保持蓝牙音乐可听，点击“启动实时画面”；期望 UI 显示蓝牙音频被临时暂停/duck，daemon mixer 不再有 active Bluetooth source，WebRTC 画面可见。
3. 停止实时画面；期望 `incomingAudioPeers=0`、`ptt.active=false`、camera runtime false，应用端不再接收机器端声音。是否恢复蓝牙音乐必须由产品策略明确定义。
4. 摄像头未启动时点击录像入口；期望按钮禁用或弹出摄像头问题提示，不能创建空文件。
5. 摄像头 live 可见后再启动录像 10 秒并停止；期望文件 size > 0、媒体库刷新显示有效 mp4。
6. NAS automount 未挂载时打开媒体库；期望显示 `automounting` 或 `mount inactive`，刷新后显示 ready，不出现陈旧“在线”。
7. 蓝牙设备已信任时，“信任”按钮应隐藏或禁用；忘记设备必须确认且清楚说明会影响后续自动连接。

