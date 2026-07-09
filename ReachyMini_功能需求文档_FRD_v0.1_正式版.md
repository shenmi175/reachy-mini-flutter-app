# Reachy Mini 控制系统功能需求文档（FRD）v0.1 正式版

- 文档版本：v0.1
- 文档状态：正式草案 / 可评审 / 可继续增删改
- 更新时间：2026-07-08
- 适用范围：Reachy Mini Wireless、Flutter 桌面端、Flutter 手机端、Agent、Mac mini Edge Gateway、远程公网接入、NAS/媒体库、AI 扩展
- 维护方式：以 Markdown 为主版本；需求 ID 不重编号；新增需求使用下划线标识；后续修改直接按 ID 更新。

## 0. 阅读说明与维护规则

### 0.1 变更标识

- 未加下划线的内容：来自你提供的草案，或对草案内容做了产品化重写。
- `<u>带下划线的模块或需求</u>`：我基于官方资料、成熟产品设计、远程/移动端/可维护性目标新增或扩充的内容。
- `> [!CAUTION]`：需要你确认的问题、边界、技术依赖或产品决策。
- `> [!WARNING]`：我认为当前草案中存在重复、矛盾、潜在冲突或容易误解的地方。

### 0.2 需求 ID 规则

格式：`FRD-模块编号-序号`，例如 `FRD-MEDIA-001`。

后续增删改建议：

1. 不修改既有 ID。
2. 废弃需求时将状态改为 `Deprecated`，不要删除。
3. 新需求追加新 ID。
4. 修改需求时补充“变更记录”。
5. 需求拆分时保留原 ID，并新增子需求 ID。

### 0.3 优先级规则

| 优先级 | 含义 | 说明 |
|---|---|---|
| P0 | 必须实现 | 没有该能力无法形成可用闭环，或会导致严重稳定性/安全问题。 |
| P1 | 高优先级 | 核心体验或长期架构必须具备，但可以分阶段交付。 |
| P2 | 中优先级 | 能显著增强体验或运营效率，可在主链路稳定后实现。 |
| P3 | 低优先级 | 长期探索、增强能力、非关键体验。 |

### 0.4 阶段定义

| 阶段 | 名称 | 目标 |
|---|---|---|
| Phase 0 | 当前局域网可用与降抖 | 保留当前实现，降低机器端资源占用和预览抖动，补充观测指标。 |
| Phase 1 | Edge Gateway PoC | 验证 Mac mini 作为现场网关，承接 Agent、媒体桥、录像、截图、监控。 |
| Phase 2 | 主链路重构 | 主实时视频迁移到 WebRTC/LiveKit 或等效媒体 track；JPEG 只做 fallback。 |
| Phase 3 | 手机端与公网远程 | 支持异地访问、手机端控制、远程视频/音频/控制，不暴露 daemon。 |
| Phase 4 | AI 与自动化 | AI 识别、跟踪、语音交互、自动录像/拍照、事件检测。 |
| Continuous | 持续能力 | 监控、日志、更新、权限、文档治理、测试和运维。 |

### 0.5 需求状态

| 状态 | 含义 |
|---|---|
| Draft | 初稿，待确认。 |
| Confirmed | 已确认，可进入设计或开发。 |
| In Progress | 开发中。 |
| Done | 已实现并验收。 |
| Blocked | 被依赖或问题阻塞。 |
| Deprecated | 已废弃，仅保留历史记录。 |

---

## 1. 产品目标与范围

### 1.1 产品定位

本系统用于对 Reachy Mini Wireless 进行桌面端和手机端的统一控制、实时预览、录像截图、状态监控、资源诊断、文件管理、AI 应用管理和未来公网远程访问。

初期按照局域网实现，后期加入远程控制。

长期目标不是继续围绕当前 HTTP JPEG 预览链路做局部优化，而是形成可长期维护、可远程、可扩展、低机器端负载的产品化架构。

### 1.2 当前实现基线

当前代码层面的真实链路如下：

- Flutter 实时预览走 Agent HTTP 图片接口 `/api/v2/media/camera/frame`。
- 视频预览、截图、录像当前使用机器端 Agent 的 `backend="local"` / `GStreamerCamera` 帧源。
- `MediaManager(backend=WEBRTC)` 当前主要用于蓝牙音频链路和 `push_audio_sample()`，不是视频预览主链路。
- JPEG 预览当前参数：`320x180`、`quality=35`、Flutter 约 `100ms` 轮询，frame pump 约 `8fps`。
- 录像当前为 MP4/H.264，当前无音轨。
- 截图基于最新 fresh frame 编码 PNG。
- 机器端资源监控已使用 Netdata 开源代理。

> [!CAUTION]
> 当前实现是阶段性实现，不作为目标架构硬约束。后续可以重构整条媒体链路。尤其是当前视频依赖机器端 local camera backend，这意味着“把 Agent 原样搬到 Mac mini”并不能自动解决视频入口问题，必须先验证新的媒体入口。

### 1.3 官方能力映射

官方资料显示，Reachy Mini daemon 是机器人硬件和应用之间的核心服务：daemon 负责硬件 I/O、安全检查、传感器读取，并暴露 REST API 和 WebSocket；SDK 客户端可以通过网络连接 daemon，AI 代码可以运行在更强的服务器上，而 daemon 运行在连接机器人的设备上。[^official-core]

官方 REST API 包括 Apps、Daemon、State、Move、Motors、Kinematics、Volume、HF Auth 等类别；Wireless 默认 daemon 地址是 `http://reachy-mini.local:8000/api`，并提供 Swagger UI。[^official-rest]

官方媒体架构中，daemon 统一管理摄像头和音频；本地客户端走 LOCAL backend，远程客户端通过 WebRTC backend 获取 camera + audio。[^official-media]

官方桌面端 Reachy Mini Control 已包含 daemon 生命周期、实时 3D 状态、App Store、WebRTC camera feed、DoA 音频可视化、控制器和自动更新等能力。[^official-desktop]

官方 Web/JS 路线支持手机、平板、电脑通过 WebRTC 和 central signaling 远程访问；信令负责 SDP/ICE，视频、音频和命令在 WebRTC 建立后流动。[^official-js]

官方移动 App 介绍中包含远程控制、实时摄像头、头部控制、AI 对话、社区应用浏览与启动等方向。[^official-mobile]

官方 App 生态基于 Hugging Face Spaces，支持构建、发布和一键安装机器人 App。[^official-apps]

官方 Home Assistant 集成使用 mDNS `_reachy-mini._tcp.local.` 发现，暴露 active app、voice direction、awake、remote session、speech detected、camera、motor mode、volume、wake/sleep、restart daemon 等实体和操作。[^official-ha]

---

## 2. 快速索引

| 模块 ID | 模块名称 | 主要目标 | 阶段 | 最高优先级 |
|---|---|---|---|---|
| DOC | <u>文档与需求治理</u> | 建立可持续维护的需求体系 | Continuous | P0 |
| ARCH | <u>系统架构与部署模式</u> | 明确局域网、Edge、远程、公网架构边界 | Phase 1-3 | P0 |
| CONN | <u>设备发现与连接</u> | 局域网发现、手动连接、远程连接、重连 | Phase 0-3 | P0 |
| STATUS | 状态模块 | 统一管理连接、媒体、控制、服务健康状态 | Phase 0+ | P0 |
| MON | 系统资源监控模块 | 资源、网络、进程组、指标趋势可视化 | Phase 0+ | P0 |
| LOG | 日志模块 | 应用端、Agent、机器端、Edge 统一日志和审计 | Continuous | P0 |
| STORAGE | 文件存储模块 | 本地、机器端、NAS、媒体库和文件生命周期 | Phase 1+ | P1 |
| MEDIA | 摄像头与视频媒体模块 | 实时预览、录像、截图、低延迟、质量调节 | Phase 0-2 | P0 |
| AUDIO | 蓝牙、音频与麦克风模块 | 蓝牙播放、手机麦克风上行、AEC、音频监控 | Phase 0-3 | P0 |
| CONTROL | 控制模块 | 头部、躯干、连续控制、动作同步、安全停止 | Phase 0-2 | P0 |
| POWER | 机器唤醒和休眠模块 | 唤醒、休眠、进程降载、可远程恢复 | Phase 0-3 | P0 |
| APPS | APP 模块 | Hugging Face Space 应用安装、启动、停止、管理 | Phase 1+ | P1 |
| SETTINGS | 设置模块 | 设备、网络、音量、AI 开关、更新、皮肤语言 | Phase 0+ | P1 |
| REMOTE | <u>公网远程与安全接入</u> | 异地访问、LiveKit/TURN、Token、不暴露 daemon | Phase 3 | P0 |
| AI | AI 模块 | 识别、追踪、语音、自动录像/拍照、对话控制 | Phase 4 | P2 |
| CLIENT | <u>桌面端与手机端体验</u> | Flutter 多端统一体验、权限、页面生命周期 | Phase 1-3 | P1 |
| OPS | <u>运维、更新与测试</u> | 安装部署、版本升级、回滚、测试矩阵 | Continuous | P1 |

---

## 3. 总体需求

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-ARCH-001 | 局域网优先实现 | 初期先实现局域网环境下桌面端/手机端与机器人、Agent 或 Edge Gateway 的稳定连接、控制、视频预览、录像截图、状态监控。 | 同一局域网内无需公网服务即可完成核心功能；网络异常时有明确提示和重连机制。 | P0 | Phase 0 | Draft |
| FRD-ARCH-002 | <u>目标架构允许重构当前链路</u> | <u>当前 local camera + JPEG HTTP pull 链路仅作为现状和 fallback，不作为长期主媒体架构约束。</u> | <u>架构文档和开发任务明确区分“现状优化线”和“目标重构线”。</u> | P0 | Phase 1 | Draft |
| FRD-ARCH-003 | <u>机器端降载原则</u> | <u>Reachy Mini 机器端长期尽量只运行官方 daemon 和必要轻量守护，不承担主预览 JPEG 编码、AI 推理、重录像、媒体分发等重负载。</u> | <u>在主预览、控制、录像场景下，机器端 CPU 不再因 Agent 媒体 worker 持续高占用。</u> | P0 | Phase 1 | Draft |
| FRD-ARCH-004 | <u>Mac mini Edge Gateway</u> | <u>Mac mini 作为现场 Edge Gateway，承接 Agent、媒体网关、录像、截图、NAS 写入、AI worker、远程桥接等能力。</u> | <u>Edge Gateway 部署后，Flutter 可通过其完成核心功能；Reachy daemon 不直接暴露公网。</u> | P0 | Phase 1 | Draft |
| FRD-ARCH-005 | <u>云服务器职责边界</u> | <u>2c4g 云服务器优先承担 Token、设备注册、远程控制面、轻量业务 API，不承担重媒体转码、AI 推理和长期录像存储。</u> | <u>云端资源规划中明确哪些服务可部署，哪些服务应放在 Edge 或 LiveKit Cloud。</u> | P1 | Phase 3 | Draft |
| FRD-ARCH-006 | <u>统一 Session 模型</u> | <u>预览、录像、截图、音频、控制、远程连接都归属同一个 Session 模型，避免各模块独立抢占资源。</u> | <u>接口可查询 session_id、owner、mode、preview、recording、remote、busy_reason、started_at。</u> | P0 | Phase 1 | Draft |

---

## 4. <u>文档与需求治理模块（DOC）</u>

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-DOC-001 | <u>模块化需求库</u> | <u>所有需求按模块、ID、优先级、阶段、状态、验收标准维护，便于快速索引和修改。</u> | <u>新增需求可以在 1 分钟内定位所属模块；评审时可按优先级和阶段筛选。</u> | P0 | Continuous | Draft |
| FRD-DOC-002 | <u>稳定需求 ID</u> | <u>需求 ID 不随排序变更而变化，废弃需求只标记 Deprecated，不直接删除。</u> | <u>历史讨论、代码任务、测试用例均可长期引用同一个需求 ID。</u> | P0 | Continuous | Draft |
| FRD-DOC-003 | <u>需求变更记录</u> | <u>每次新增、修改、废弃需求，都记录版本、日期、变更原因和影响模块。</u> | <u>文档顶部或独立 changelog 可追溯关键版本变化。</u> | P1 | Continuous | Draft |
| FRD-DOC-004 | <u>验收标准必填</u> | <u>每个功能需求必须有可验证的验收标准，避免只写方向性描述。</u> | <u>进入开发前，P0/P1 需求都具备明确验收标准。</u> | P0 | Continuous | Draft |
| FRD-DOC-005 | <u>问题与冲突显式标记</u> | <u>不确定内容使用 CAUTION，重复或矛盾内容使用 WARNING，方便评审。</u> | <u>评审时可快速定位所有待确认问题和冲突点。</u> | P1 | Continuous | Draft |

---

## 5. <u>设备发现与连接模块（CONN）</u>

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-CONN-001 | <u>局域网自动发现</u> | <u>客户端支持发现局域网内的 Reachy Mini daemon、Agent 或 Edge Gateway。优先使用 mDNS/zeroconf，必要时支持手动输入。</u> | <u>同一局域网内可列出可用设备；发现失败时提供手动 IP/端口入口。</u> | P0 | Phase 0 | Draft |
| FRD-CONN-002 | <u>设备绑定与命名</u> | <u>支持为机器人设置本地显示名称、备注、位置、默认连接方式。</u> | <u>重启应用后仍可显示已绑定设备，并可手动编辑名称。</u> | P1 | Phase 1 | Draft |
| FRD-CONN-003 | 应用端连接 Agent 状态 | 应用端需要实时显示是否成功连接机器端、Agent 或 Edge Gateway。 | 连接状态至少包括：未连接、连接中、已连接、重连中、失败、离线。 | P0 | Phase 0 | Draft |
| FRD-CONN-004 | <u>daemon 连接状态</u> | <u>状态页需要单独显示 daemon 是否可达、daemon API 是否健康、版本信息是否可读取。</u> | <u>daemon 不可达时，UI 明确提示影响范围和建议操作。</u> | P0 | Phase 0 | Draft |
| FRD-CONN-005 | <u>自动重连与退避</u> | <u>应用端和 Agent/Edge 在网络抖动时自动重连，并使用退避策略避免高频重试造成负载。</u> | <u>断网/恢复测试中无崩溃；重连尝试频率可观测。</u> | P0 | Phase 1 | Draft |
| FRD-CONN-006 | <u>连接模式显示</u> | <u>客户端显示当前连接模式：LAN、Remote、VPN、Fallback、Direct daemon、Via Edge。</u> | <u>用户和研发能快速判断当前走哪条链路。</u> | P1 | Phase 2 | Draft |

---

## 6. 状态模块（STATUS）

状态模块统一管理所有功能的状态，是 UI、Agent、Edge Gateway、远程控制和告警系统的状态入口。

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-STATUS-001 | 统一状态中心 | 所有功能状态统一进入状态模块，包括连接、摄像头、蓝牙、录像、截图、控制、Agent、daemon、NAS、AI。 | 状态页能看到所有核心组件状态，并区分正常、异常、未知、降级。 | P0 | Phase 0 | Draft |
| FRD-STATUS-002 | 摄像头状态 | 实时摄像头状态必须进入状态模块，包含开启、关闭、预览中、录像中、异常、降级。 | 摄像头异常时状态页、媒体页都能显示一致错误。 | P0 | Phase 0 | Draft |
| FRD-STATUS-003 | 蓝牙/音频状态 | 蓝牙连接、播放、音频桥、麦克风上行、音频格式、推送异常都纳入状态模块。 | 音频卡顿时可以看到当前音频链路、队列/丢包/错误摘要。 | P0 | Phase 0 | Draft |
| FRD-STATUS-004 | <u>App 运行状态</u> | <u>显示当前是否有 Hugging Face Space App 或本地 App 正在运行，以及是否占用机器人控制权。</u> | <u>当 App 占用机器人时，控制页明确显示 busy/app lock 原因。</u> | P1 | Phase 1 | Draft |
| FRD-STATUS-005 | <u>远程会话状态</u> | <u>显示是否存在远程会话、远程操作者、观看者数量、控制权归属。</u> | <u>公网远程上线后，状态模块可以区分本地控制和远程控制。</u> | P1 | Phase 3 | Draft |
| FRD-STATUS-006 | <u>状态聚合 API</u> | <u>提供一个聚合状态接口，避免前端频繁请求多个小接口导致抖动。</u> | <u>Flutter 可通过一个状态流/接口获取核心状态快照；状态更新频率可配置。</u> | P1 | Phase 1 | Draft |

---

## 7. 系统资源监控模块（MON）

### 7.1 资源占用

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-MON-001 | 机器端资源实时更新 | 机器端 CPU、CPU 核心、磁盘、内存、进程组和进程的当前使用情况与总量需要可视化查看，资源占用每秒实时更新。 | 状态页或监控页以 1s 级别展示核心资源；高占用时能定位到进程组。 | P0 | Phase 0 | Draft |
| FRD-MON-002 | 资源走势图 | 资源占用可视化走势图支持 5 分钟、30 分钟、1 小时、6 小时、24 小时五个阶段。 | 图表可切换时间范围；CPU、内存、磁盘、网络至少四类指标可看趋势。 | P1 | Phase 0 | Draft |
| FRD-MON-003 | 进程组真实名称 | 每个进程组状态要对应真实功能名称，例如自建 Agent 不能只显示 launcher 或 python。 | 监控页面显示 `reachy-control-agent`、`media-worker`、`daemon`、`netdata` 等业务名称。 | P0 | Phase 0 | Draft |
| FRD-MON-004 | 进程组运行状态 | 每个进程组显示正在运行、空闲、异常、重启中、停止等状态。 | 进程状态变化时 UI 能在合理时间内更新。 | P0 | Phase 0 | Draft |
| FRD-MON-005 | <u>Edge Gateway 资源监控</u> | <u>迁移到 Mac mini 后，必须同时监控机器端和 Edge Gateway 的 CPU、内存、网络、磁盘、进程状态。</u> | <u>监控页面能区分机器人端与 Mac mini 端资源。</u> | P0 | Phase 1 | Draft |
| FRD-MON-006 | <u>媒体业务指标</u> | <u>除系统资源外，补充媒体帧率、编码耗时、帧年龄、缓存命中率、录像写入速度、LiveKit RTT、丢包率等业务指标。</u> | <u>发生卡顿时可判断瓶颈是 CPU、IO、网络、编码、媒体桥还是 Flutter UI。</u> | P0 | Phase 1 | Draft |

### 7.2 网络占用

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-MON-007 | 实时网络速度 | 实时统计机器端入站/出站网络下载和上传速度。 | UI 显示当前上行/下行速率，单位自动换算。 | P1 | Phase 0 | Draft |
| FRD-MON-008 | 网络延迟 | 实时显示机器端到操控端的网络延迟。 | 延迟指标至少包括 ping/RTT 或业务心跳往返时间。 | P0 | Phase 0 | Draft |
| FRD-MON-009 | 流量统计 | 显示机器端出入站流量，分最近 1d、3d、7d、30d 和总计。 | 可查看不同时间窗口流量；重启后历史统计不丢失或有明确限制。 | P2 | Phase 1 | Draft |
| FRD-MON-010 | 网络信号 | 显示网络信号强度、连接 Wi-Fi、频段、IP 地址等。 | 支持显示当前 Wi-Fi 名称、信号强度、IP、网关。 | P1 | Phase 1 | Draft |
| FRD-MON-011 | <u>远程媒体网络质量</u> | <u>公网远程时显示 LiveKit/WebRTC 的连接类型、RTT、jitter、丢包、码率、是否 TURN 中继。</u> | <u>用户能看到远程卡顿是网络问题还是设备负载问题。</u> | P1 | Phase 3 | Draft |

---

## 8. 日志模块（LOG）

应用端、机器端、Agent、Edge Gateway 和未来云端的日志统一模块化管理。

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-LOG-001 | 应用层级日志 | 应用端实时显示机器端/Agent 每个功能接口运行情况，包括指令下发是否成功、是否收到返回结果。 | 关键操作在 UI 日志中可见，包括时间、模块、结果、错误原因。 | P0 | Phase 0 | Draft |
| FRD-LOG-002 | 详细日志 | 详细日志显示系统所有功能日志，支持研发排查。 | 可按时间、模块、级别、关键字过滤。 | P1 | Phase 0 | Draft |
| FRD-LOG-003 | 机器端指令日志 | 记录机器端/Agent 是否收到应用端指令、是否执行、是否成功、失败原因。 | 任意一次用户操作可追踪到请求、执行、返回全过程。 | P0 | Phase 0 | Draft |
| FRD-LOG-004 | Agent 功能日志 | Agent 详细统计日志和功能日志，例如摄像头状态、蓝牙状态、录像状态、排错日志。 | Agent 发生异常时，日志能定位模块和上下文。 | P0 | Phase 0 | Draft |
| FRD-LOG-005 | 日志文件滚动 | 日志文件必须滚动或覆盖，限制大小，避免膨胀占满磁盘。 | 配置最大文件大小、保留数量、保留天数；超过后自动轮转。 | P0 | Phase 0 | Draft |
| FRD-LOG-006 | <u>结构化日志</u> | <u>日志采用结构化字段：timestamp、level、module、session_id、request_id、robot_id、error_code、duration_ms。</u> | <u>跨模块排查可通过 session_id/request_id 串起来。</u> | P1 | Phase 1 | Draft |
| FRD-LOG-007 | <u>审计日志</u> | <u>关键操作单独进入审计日志：连接、登录、获取控制权、录像、删除文件、修改配置、远程控制、急停。</u> | <u>远程和多人使用时可追溯谁在何时做了什么。</u> | P1 | Phase 3 | Draft |
| FRD-LOG-008 | <u>日志导出与反馈包</u> | <u>支持一键导出诊断包，包含日志、版本、配置摘要、资源指标、媒体指标。</u> | <u>用户反馈问题时可生成 zip 包给研发。</u> | P1 | Phase 1 | Draft |

---

## 9. 文件存储与媒体库模块（STORAGE）

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-STORAGE-001 | 机器端文件存储 | 拍摄的视频、录制的音频、照片、系统日志文件等需要明确存储路径和清理策略。 | 存储路径可配置；日志文件有上限；媒体文件不会无提示占满磁盘。 | P0 | Phase 0 | Draft |
| FRD-STORAGE-002 | 文件删除 | 增加删除功能。 | 用户可删除录像、照片、音频、日志导出文件；删除前确认；删除后媒体库刷新。 | P1 | Phase 1 | Draft |
| FRD-STORAGE-003 | 文件查看策略 | 不保留机器端文件直接查看；任何文件查看必须下载或通过受控媒体库入口。 | UI 不直接暴露机器端文件系统；下载有进度和失败提示。 | P1 | Phase 1 | Draft |
| FRD-STORAGE-004 | 应用端下载转发 | 机器端不能直接挂载到应用端；如需下载文件需要经过 Agent/Edge 转发。 | 应用端可通过 API 下载目标文件；下载失败有错误码。 | P1 | Phase 1 | Draft |
| FRD-STORAGE-005 | NAS 存储 | 允许将文件默认保存到 NAS。 | NAS 挂载成功后，录像/截图可写入 NAS；失败时有降级路径或明确错误。 | P1 | Phase 1 | Draft |
| FRD-STORAGE-006 | NAS 挂载指引 | 增加 NAS 挂载指引、状态和挂载测试。 | 用户可在设置页完成配置测试；应用重启读取已有挂载状态。 | P1 | Phase 1 | Draft |
| FRD-STORAGE-007 | <u>媒体库索引</u> | <u>视频、照片、音频、日志导出进入统一媒体库索引，记录文件类型、时间、大小、时长、来源、session_id、存储位置。</u> | <u>可按时间、类型、标签、来源筛选媒体。</u> | P1 | Phase 2 | Draft |
| FRD-STORAGE-008 | <u>动作时间线文件</u> | <u>录像需要保存 action timeline sidecar，记录动作命令、状态、时间戳、控制来源。</u> | <u>回放或分析时能将视频与控制动作关联。</u> | P0 | Phase 2 | Draft |
| FRD-STORAGE-009 | <u>存储配额与满盘保护</u> | <u>支持为本地、机器端、NAS 配置配额或保留空间，避免录制导致磁盘满。</u> | <u>低空间时禁止新录像或自动进入降级策略，并提示用户。</u> | P0 | Phase 1 | Draft |

> [!WARNING]
> 你草案中写“允许机器端直接挂载 NAS”，但长期架构又希望机器端降载、Mac mini 作为 Edge Gateway。建议需求表述改为“系统支持 NAS 存储”，具体挂载点可配置为机器端或 Edge Gateway；默认优先 Edge Gateway/NAS，避免机器人端承担过多 IO 和维护成本。

---

## 10. 摄像头与视频媒体模块（MEDIA）

### 10.1 实时摄像头画面

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-MEDIA-001 | 实时摄像头启动/关闭 | 支持启动/关闭实时摄像头，前端渲染和机器端/媒体源都要同时开启/关闭，避免关闭后资源消耗。 | 关闭预览后，媒体资源释放或降到低功耗；再次开启能恢复。 | P0 | Phase 0 | Draft |
| FRD-MEDIA-002 | 页面切换保持预览 | 切换应用页面时实时摄像头不得无故关闭。 | 从媒体页切到控制/状态页后，预览 session 可按策略保持；返回页面不会重新冷启动。 | P1 | Phase 0 | Draft |
| FRD-MEDIA-003 | 帧率自适应 | 帧率可随网络情况调整，确保画面实时显示。 | 网络差或 CPU 高时自动降级 fps/分辨率；状态页显示降级原因。 | P1 | Phase 2 | Draft |
| FRD-MEDIA-004 | 分辨率调整 | 分辨率可以随时调整。 | UI 支持 Low/Balanced/High 或自定义配置；切换过程不中断或短暂重连可接受。 | P1 | Phase 2 | Draft |
| FRD-MEDIA-005 | 录像 | 支持录像。 | 用户可开始/停止录像；录像文件可在媒体库中看到。 | P0 | Phase 0 | Draft |
| FRD-MEDIA-006 | 拍照/截图 | 支持拍照。 | 用户点击拍照后生成图片并入库；失败时有错误提示。 | P0 | Phase 0 | Draft |
| FRD-MEDIA-007 | 音画同步 | 录像、音频、动作需要同步或具备可追溯时间线。 | 录像文件或 sidecar 中记录音频/动作/视频对齐信息。 | P0 | Phase 2 | Draft |
| FRD-MEDIA-008 | <u>主实时视频迁移到 WebRTC/LiveKit</u> | <u>长期主预览不使用 HTTP JPEG 轮询，而使用 WebRTC/LiveKit 或等效媒体 track，由 Flutter 原生媒体组件渲染。</u> | <u>完成端到端 PoC：官方媒体出口或媒体桥 -> Flutter 实时渲染；CPU/延迟优于当前 JPEG 方案。</u> | P0 | Phase 2 | Draft |
| FRD-MEDIA-009 | <u>JPEG fallback</u> | <u>保留 `/api/v2/media/camera/frame` 作为低清预览、失败降级、缩略图、调试入口。</u> | <u>主媒体失败时可切换到 320x180/q35 或配置化 JPEG；UI 明确显示 fallback。</u> | P0 | Phase 0 | Draft |
| FRD-MEDIA-010 | <u>媒体质量统计</u> | <u>采集并显示 fps、分辨率、码率、帧年龄、延迟、jitter、丢帧、客户端渲染 fps。</u> | <u>视频卡顿时能定位原因。</u> | P0 | Phase 1 | Draft |
| FRD-MEDIA-011 | <u>边看边录</u> | <u>实时预览期间可开始录像，录像不应抢占主预览或导致明显降帧。</u> | <u>连续 10 分钟边看边录测试稳定；录像和预览状态一致。</u> | P0 | Phase 2 | Draft |
| FRD-MEDIA-012 | <u>媒体源单消费者/多用途策略</u> | <u>避免 Flutter 预览、录像、截图、AI 分别打开多条高质量媒体源，目标是一源多用。</u> | <u>媒体网关可说明当前媒体源和消费者数量，避免机器人端重复编码/采集。</u> | P0 | Phase 2 | Draft |
| FRD-MEDIA-013 | <u>视频错误码</u> | <u>媒体启动失败、busy、权限失败、网络失败、编码失败、文件写入失败等要有结构化错误码。</u> | <u>UI 不只显示“失败”，而能显示可操作建议。</u> | P1 | Phase 1 | Draft |

> [!WARNING]
> “关闭实时摄像头避免资源消耗”和“切换应用页面实时摄像头不得关闭”并不完全矛盾，但需要定义“用户主动关闭预览”和“UI 页面切换”的不同生命周期。建议用 Session 状态管理：页面切换不关闭 Session，用户点击关闭或进入休眠才释放媒体资源。

> [!WARNING]
> “若存在蓝牙播放，则关闭声音但画面仍需存在”与“录像音画同步”存在边界冲突：关闭的是预览声音、录像音轨，还是机器人播放声？需要在音频模块中定义优先级。

---

## 11. 蓝牙、音频与麦克风模块（AUDIO）

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-AUDIO-001 | 蓝牙连接播放 | 手机等设备能够连接机器蓝牙，播放音乐或手机端声音。 | 可连接、播放、断开、重连；UI 显示连接状态和播放状态。 | P0 | Phase 0 | Draft |
| FRD-AUDIO-002 | 蓝牙延迟目标 | 蓝牙播放能够接受 1.5 秒内延迟，需要优化蓝牙连接和播放避免卡顿。 | 常规播放延迟不超过 1.5 秒；卡顿时日志能显示原因。 | P0 | Phase 0 | Draft |
| FRD-AUDIO-003 | <u>手机麦克风上行</u> | <u>手机端和桌面端可将麦克风音频上行到机器人播放链路。</u> | <u>手机端可讲话，机器人端可播放；支持开始/停止、权限提示、错误处理。</u> | P0 | Phase 3 | Draft |
| FRD-AUDIO-004 | <u>AEC/降噪/自动增益</u> | <u>手机麦克风上行默认启用 WebRTC/LiveKit 的 echoCancellation、noiseSuppression、autoGainControl，机器人侧能力另行确认。</u> | <u>客户端日志或状态可确认音频处理选项；回声问题有排查路径。</u> | P1 | Phase 3 | Draft |
| FRD-AUDIO-005 | <u>音频桥监控</u> | <u>采集音频采样率、声道、格式、chunk、队列、丢包、推送耗时、重采样耗时。</u> | <u>蓝牙或麦克风卡顿时可从指标判断瓶颈。</u> | P0 | Phase 0 | Draft |
| FRD-AUDIO-006 | <u>音频链路迁移策略</u> | <u>当前机器端蓝牙 PCM -> push_audio_sample 链路可保留，但长期应评估迁移到 Edge Gateway 或 LiveKit audio track。</u> | <u>机器端 CPU 因音频桥飙升的问题有 PoC 和数据对比。</u> | P0 | Phase 1 | Draft |
| FRD-AUDIO-007 | <u>音频与录像同步</u> | <u>若录像需要音轨，必须明确音频来源、录制格式、时间戳和同步策略。</u> | <u>录像元数据中记录 audioCodec、采样率、同步方式；无音轨时明确显示。</u> | P1 | Phase 2 | Draft |
| FRD-AUDIO-008 | <u>机器人麦克风下行预留</u> | <u>当前不要求机器人麦克风下行到手机，但接口设计预留扩展空间。</u> | <u>文档标记为 P3，不阻塞当前上行音频。</u> | P3 | Phase 4 | Draft |

---

## 12. 控制模块（CONTROL）

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-CONTROL-001 | 头部控制 | 实时控制机器头部移动。 | UI 控制头部 pitch/roll/yaw 或等效目标；动作响应可见。 | P0 | Phase 0 | Draft |
| FRD-CONTROL-002 | 躯干控制 | 实时控制机器躯干移动。 | UI 控制 body yaw 或等效动作；动作响应可见。 | P0 | Phase 0 | Draft |
| FRD-CONTROL-003 | <u>天线控制</u> | <u>支持控制左右天线角度或预设表情动作。</u> | <u>UI 提供天线控制或表情预设，动作不超过安全限制。</u> | P1 | Phase 1 | Draft |
| FRD-CONTROL-004 | <u>运动安全限制</u> | <u>控制输入需要遵守官方安全限制，并对超限输入做 clamp 或提示。</u> | <u>UI 和后端都不会发送超过安全范围的危险命令；超限有日志记录。</u> | P0 | Phase 0 | Draft |
| FRD-CONTROL-005 | <u>电机模式控制</u> | <u>支持 enabled、disabled、gravity compensation 等电机模式显示和切换。</u> | <u>模式切换成功后状态页同步；失败显示原因。</u> | P1 | Phase 1 | Draft |
| FRD-CONTROL-006 | <u>连续控制通道</u> | <u>摇杆、头部拖动、追踪目标等连续控制使用低延迟通道，旧控制包可丢弃，不堆积。</u> | <u>弱网下不会执行过期控制；控制停止后机器人进入安全状态。</u> | P0 | Phase 2 | Draft |
| FRD-CONTROL-007 | <u>可靠命令通道</u> | <u>录像、截图、唤醒、休眠、启动 App、停止 App 等使用可靠命令通道。</u> | <u>命令有 request_id、超时、重试、幂等策略和返回码。</u> | P0 | Phase 1 | Draft |
| FRD-CONTROL-008 | <u>控制权管理</u> | <u>桌面端、手机端、App、AI 可能同时在线时，需要控制权和只读/主控模式。</u> | <u>多端同时连接时，只有授权主控者可控制；其他端显示只读或申请控制。</u> | P0 | Phase 3 | Draft |
| FRD-CONTROL-009 | <u>急停与失联保护</u> | <u>所有控制模式必须有急停和心跳超时保护。</u> | <u>网络断开或客户端崩溃后，机器人在定义时间内停止连续控制。</u> | P0 | Phase 1 | Draft |
| FRD-CONTROL-010 | <u>控制与录像同步</u> | <u>录像期间记录每次控制输入和动作状态，形成时间线。</u> | <u>录像回放或分析中能看到控制事件时间点。</u> | P1 | Phase 2 | Draft |

---

## 13. 机器唤醒和休眠模块（POWER）

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-POWER-001 | 机器唤醒 | 机器唤醒采用官方链路和操作。 | 点击唤醒后，机器进入可控制状态；状态模块显示 awake。 | P0 | Phase 0 | Draft |
| FRD-POWER-002 | 机器休眠 | 机器休眠后保留唤醒能力，其余不必要进程停止，避免资源消耗。 | 点击休眠后，媒体、录像、AI、重任务停止；可再次唤醒。 | P0 | Phase 0 | Draft |
| FRD-POWER-003 | <u>休眠资源释放</u> | <u>休眠时释放摄像头、音频、录像、AI、远程会话等资源，并记录结束原因。</u> | <u>休眠后 CPU/网络降到空闲水平；媒体会话状态为 stopped/sleep。</u> | P0 | Phase 1 | Draft |
| FRD-POWER-004 | <u>远程唤醒策略</u> | <u>公网远程模式下，需要定义休眠后哪些守护服务仍保留，以便远程唤醒。</u> | <u>远程端能判断机器人是否可唤醒；不能唤醒时给出原因。</u> | P1 | Phase 3 | Draft |
| FRD-POWER-005 | <u>App 占用时休眠策略</u> | <u>如果有 App、录像、AI、远程会话正在运行，休眠前需要确认或自动停止策略。</u> | <u>休眠不会留下僵尸进程；用户知道哪些任务被停止。</u> | P1 | Phase 1 | Draft |

> [!WARNING]
> “休眠仅保留唤醒动作，其余进程全部停止”与“后期公网远程控制/远程唤醒/状态监控”可能冲突。必须定义最小常驻组件：例如 daemon、Edge Gateway 心跳、远程状态代理是否保留。

---

## 14. APP 模块（APPS）

这里的 App 指 Hugging Face Spaces / 官方或社区应用，例如语音对话控制、Radio、Hand Tracker、Conversation App 等。

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-APPS-001 | App 启动策略 | App 可以选择是否在应用启动时开启，默认关闭。 | 每个 App 可配置开机/应用启动时是否自动启动；默认关闭。 | P1 | Phase 1 | Draft |
| FRD-APPS-002 | App 安装 | 能够安装某个应用。 | 用户可从列表或仓库信息安装 App；安装状态和失败原因可见。 | P1 | Phase 1 | Draft |
| FRD-APPS-003 | App 卸载 | 能够随时卸载某个应用。 | 用户可卸载 App；卸载后列表和磁盘占用更新。 | P1 | Phase 1 | Draft |
| FRD-APPS-004 | <u>App 启动/停止/重启</u> | <u>支持启动、停止、重启当前 App，并显示 App 是否占用机器人控制权。</u> | <u>App 运行时，控制页显示 busy/app lock；可停止当前 App。</u> | P1 | Phase 1 | Draft |
| FRD-APPS-005 | <u>App Store 浏览与筛选</u> | <u>支持浏览官方和社区 App，按类别、关键词、来源、安装状态筛选。</u> | <u>用户可快速找到 Conversation、Radio、Hand Tracker 等应用。</u> | P2 | Phase 2 | Draft |
| FRD-APPS-006 | <u>App 权限与资源声明</u> | <u>安装/启动 App 前展示其需要的资源：摄像头、麦克风、控制权、网络、AI API、存储。</u> | <u>用户启动高风险/高资源 App 前有明确确认。</u> | P2 | Phase 3 | Draft |
| FRD-APPS-007 | <u>App 运行日志</u> | <u>App 日志纳入统一日志模块，便于排查 App 导致的控制或媒体冲突。</u> | <u>可按 App 名称查看运行日志和错误。</u> | P1 | Phase 1 | Draft |

---

## 15. 设置模块（SETTINGS）

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-SETTINGS-001 | 长期配置参数 | 机器端 IP 地址等需要长期配置的参数可以保存。 | 应用重启后配置保留；配置错误有校验和提示。 | P0 | Phase 0 | Draft |
| FRD-SETTINGS-002 | 设备型号显示 | 显示设备型号、机器人名称、daemon 版本、Agent 版本、硬件信息。 | 设置页可查看版本和型号；诊断包包含这些信息。 | P1 | Phase 0 | Draft |
| FRD-SETTINGS-003 | 音量调整 | 音量等参数能够调整。 | 支持扬声器音量、麦克风音量或官方支持的音量项；调整后状态同步。 | P1 | Phase 0 | Draft |
| FRD-SETTINGS-004 | 机器端代理 | 增加机器端代理，仅在桌面端支持，因为需要连接 Windows 桌面代理。 | 桌面端可配置代理地址、启动状态、失败提示。 | P2 | Phase 1 | Draft |
| FRD-SETTINGS-005 | AI 功能开关 | 部分 AI 开关功能，例如有人出现录像、人声检测录音等功能性开关。 | AI 功能可逐项启用/关闭，状态可见，开关持久化。 | P2 | Phase 4 | Draft |
| FRD-SETTINGS-006 | 机器重启 | 支持机器重启。 | 重启前二次确认；重启过程状态可见；恢复后自动重连。 | P1 | Phase 1 | Draft |
| FRD-SETTINGS-007 | Wi-Fi 配置与网络切换 | 支持 Wi-Fi 配置、网络切换。 | 用户可查看当前网络并切换；切换后连接可恢复或给出重新连接指引。 | P1 | Phase 1 | Draft |
| FRD-SETTINGS-008 | 皮肤样式 | 支持应用皮肤样式设置。 | 用户可切换主题；重启后保留。 | P3 | Phase 2 | Draft |
| FRD-SETTINGS-009 | 语言设置 | 支持语言设置。 | 至少支持中文；后续可扩展英文。 | P2 | Phase 2 | Draft |
| FRD-SETTINGS-010 | 应用更新 | 支持应用更新。 | UI 能显示当前版本、新版本、更新进度和失败原因。 | P1 | Continuous | Draft |
| FRD-SETTINGS-011 | Agent 更新 | 支持 Agent 更新。 | 更新前检查兼容性；失败可回滚或提示手动恢复。 | P1 | Continuous | Draft |
| FRD-SETTINGS-012 | 日志下载与反馈 | 支持日志下载和反馈。 | 用户可导出日志包并附带问题描述。 | P1 | Phase 1 | Draft |
| FRD-SETTINGS-013 | <u>Edge Gateway 设置</u> | <u>支持设置 Edge Gateway 地址、运行模式、服务状态、开机自启、日志路径、媒体路径。</u> | <u>Mac mini 作为 Edge 后，可在设置页查看和管理。</u> | P1 | Phase 1 | Draft |
| FRD-SETTINGS-014 | <u>远程访问设置</u> | <u>支持配置 LiveKit URL、远程模式、Token 服务、是否允许公网控制。</u> | <u>远程功能上线前可配置和测试连接。</u> | P1 | Phase 3 | Draft |

---

## 16. <u>公网远程与安全接入模块（REMOTE）</u>

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-REMOTE-001 | <u>公网远程查看</u> | <u>异地桌面端和手机端可以查看实时视频、状态和媒体库摘要。</u> | <u>不在同一局域网时，仍可通过授权连接查看机器人状态和视频。</u> | P0 | Phase 3 | Draft |
| FRD-REMOTE-002 | <u>公网远程控制</u> | <u>异地桌面端和手机端可以在授权后控制头部/躯干/动作/录像等。</u> | <u>远程控制必须经过控制权和权限检查；有急停和超时保护。</u> | P0 | Phase 3 | Draft |
| FRD-REMOTE-003 | <u>不暴露 daemon 公网</u> | <u>官方 daemon 只暴露在局域网或安全 VPN 内，不直接开放到公网。</u> | <u>公网访问路径只通过 LiveKit/业务 API/VPN，不直接访问 `:8000` 或 `:8443`。</u> | P0 | Phase 3 | Draft |
| FRD-REMOTE-004 | <u>LiveKit/SFU 接入</u> | <u>公网音视频优先使用 LiveKit Cloud 或自建 LiveKit/TURN/SFU，Flutter 端使用统一 SDK。</u> | <u>远程视频和麦克风上行可在移动网络下使用；状态显示连接类型。</u> | P0 | Phase 3 | Draft |
| FRD-REMOTE-005 | <u>Token 与角色</u> | <u>远程接入使用短期 token，至少区分 viewer、operator、admin。</u> | <u>viewer 只能看，operator 可控制，admin 可修改配置/删除文件。</u> | P1 | Phase 3 | Draft |
| FRD-REMOTE-006 | <u>TURN/STUN 状态显示</u> | <u>远程连接显示是否 direct、STUN 成功、TURN 中继、RTT、丢包。</u> | <u>弱网卡顿时能定位是否因为中继或公网质量。</u> | P1 | Phase 3 | Draft |
| FRD-REMOTE-007 | <u>运维 VPN 通道</u> | <u>Tailscale/WireGuard 可作为内部运维通道，不作为普通用户主路径。</u> | <u>管理员可用 VPN 诊断 Edge Gateway；普通用户不需要安装 VPN。</u> | P2 | Phase 3 | Draft |

> [!CAUTION]
> 远程方案需要确认是否使用 LiveKit Cloud、自建 LiveKit，还是阶段性使用 VPN。自建 LiveKit 需要公网 IP、TLS、UDP/TURN 端口和运维能力；2c4g 云服务器可做小规模 PoC，但不建议承担重媒体转码和 AI。

---

## 17. AI 模块（AI）

这部分可能使用外部 App，例如 Hugging Face Space 的 Conversation App，也可能使用自研 AI worker。

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-AI-001 | 头部实时追踪 | 支持头部实时追踪目标。 | 开启追踪后，机器人头部可跟随指定目标，且可手动停止。 | P2 | Phase 4 | Draft |
| FRD-AI-002 | 手势录像和拍照 | 支持通过手势触发录像和拍照。 | 识别到指定手势后触发录像/截图；有误触发保护。 | P2 | Phase 4 | Draft |
| FRD-AI-003 | 人脸识别 | 支持人脸识别。 | 可识别人脸出现并触发事件；是否做身份识别需另行确认。 | P2 | Phase 4 | Draft |
| FRD-AI-004 | 手势识别 | 支持手势识别。 | 能识别预定义手势并触发动作或媒体操作。 | P2 | Phase 4 | Draft |
| FRD-AI-005 | 语音识别 | 支持语音识别。 | 用户讲话后能转换成文本或控制意图。 | P2 | Phase 4 | Draft |
| FRD-AI-006 | 语音唤醒 | 支持语音唤醒。 | 指定唤醒词触发监听或对话状态。 | P2 | Phase 4 | Draft |
| FRD-AI-007 | 语音活动检测 | 支持语音活动检测。 | 检测到人声时可触发录音或事件。 | P2 | Phase 4 | Draft |
| FRD-AI-008 | 语音录音 | 支持语音录音。 | 触发后保存音频文件，并进入媒体库或事件库。 | P2 | Phase 4 | Draft |
| FRD-AI-009 | AI 实时对话控制 | 支持 AI 实时对话控制，可能使用 Conversation App。 | 用户可与机器人自然对话，AI 可调用受控工具执行动作。 | P2 | Phase 4 | Draft |
| FRD-AI-010 | <u>有人出现自动录像</u> | <u>检测到人出现时自动录像，可配置开关、区域、冷却时间和保存策略。</u> | <u>功能开启后，人员出现触发录像；避免短时间重复触发。</u> | P2 | Phase 4 | Draft |
| FRD-AI-011 | <u>人声检测自动录音</u> | <u>检测到人声时自动录音，可配置触发阈值、前后缓冲、最长时长。</u> | <u>检测到人声后生成音频文件；无声超时自动停止。</u> | P2 | Phase 4 | Draft |
| FRD-AI-012 | <u>AI worker 资源隔离</u> | <u>AI 推理默认不在 Reachy 机器端运行，优先在 Mac mini 或云端运行。</u> | <u>开启 AI 不导致机器人端 CPU 异常高占用。</u> | P1 | Phase 4 | Draft |
| FRD-AI-013 | <u>AI 结果叠加</u> | <u>AI 识别结果可叠加在视频预览上，例如人脸框、手势状态、追踪目标。</u> | <u>叠加层可以开关，不影响原始录像保存。</u> | P3 | Phase 4 | Draft |
| FRD-AI-014 | <u>AI 与控制安全网关</u> | <u>AI 发出的动作建议必须经过 command orchestrator 和安全限制，不允许直接绕过控制模块。</u> | <u>AI 失控或误识别时可急停、可人工接管。</u> | P0 | Phase 4 | Draft |

> [!CAUTION]
> “人脸识别”需要确认是只做“检测到有人脸”，还是做“身份识别/识别具体是谁”。后者涉及隐私、数据存储、训练样本和权限问题。

---

## 18. <u>桌面端与手机端体验模块（CLIENT）</u>

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-CLIENT-001 | <u>Flutter 桌面端主控</u> | <u>桌面端作为主要控制和管理入口，支持视频、控制、状态、日志、文件、设置、App、AI 开关。</u> | <u>桌面端能完成局域网核心闭环。</u> | P0 | Phase 0 | Draft |
| FRD-CLIENT-002 | <u>Flutter 手机端复用核心能力</u> | <u>手机端复用同一套核心接口和媒体/控制抽象，支持同 Wi-Fi 和公网远程。</u> | <u>手机端不需要另写一套完全不同的后端协议。</u> | P1 | Phase 3 | Draft |
| FRD-CLIENT-003 | <u>统一 UI 状态机</u> | <u>客户端明确区分 idle、connecting、connected、streaming、recording、fallback、busy、error、sleep。</u> | <u>用户不会遇到黑屏无提示或按钮状态错误。</u> | P0 | Phase 1 | Draft |
| FRD-CLIENT-004 | <u>页面生命周期管理</u> | <u>页面切换、后台、锁屏、最小化、移动端 App 生命周期都需要明确对媒体和控制的影响。</u> | <u>页面切换不误关预览；后台按策略暂停或保持。</u> | P1 | Phase 3 | Draft |
| FRD-CLIENT-005 | <u>权限管理</u> | <u>手机端需要处理麦克风、局域网、通知、相册/文件、后台音频等权限。</u> | <u>权限拒绝时有替代方案或明确提示。</u> | P1 | Phase 3 | Draft |
| FRD-CLIENT-006 | <u>性能保护</u> | <u>Flutter 端避免重复连接、重复轮询、大范围 setState、每帧重建大图等导致 CPU 占用。</u> | <u>UI 性能指标可观测，预览期间无明显无效重绘。</u> | P0 | Phase 0 | Draft |
| FRD-CLIENT-007 | <u>操作引导</u> | <u>首次连接、NAS 挂载、远程接入、权限申请、App 安装等提供步骤化引导。</u> | <u>非研发用户可以按引导完成基本配置。</u> | P2 | Phase 2 | Draft |

---

## 19. <u>运维、更新与测试模块（OPS）</u>

| ID | 需求名称 | 需求描述 | 验收标准 | 优先级 | 阶段 | 状态 |
|---|---|---|---|---|---|---|
| FRD-OPS-001 | <u>部署脚本</u> | <u>提供机器端、Mac mini Edge Gateway、云端服务、Flutter 客户端的部署说明或脚本。</u> | <u>新环境可按文档复现部署。</u> | P1 | Phase 1 | Draft |
| FRD-OPS-002 | <u>版本兼容矩阵</u> | <u>记录 daemon、SDK、Agent、Flutter、LiveKit、GStreamer、Netdata 等版本兼容情况。</u> | <u>升级前能判断是否兼容。</u> | P1 | Continuous | Draft |
| FRD-OPS-003 | <u>回滚机制</u> | <u>应用、Agent、Edge Gateway、配置更新失败时可回滚。</u> | <u>失败升级不会导致系统不可恢复。</u> | P1 | Continuous | Draft |
| FRD-OPS-004 | <u>健康检查</u> | <u>所有核心服务提供 health check，包括 daemon、Agent、media bridge、recorder、audio bridge、NAS、LiveKit。</u> | <u>状态页和监控页可显示健康检查结果。</u> | P0 | Phase 1 | Draft |
| FRD-OPS-005 | <u>自动化测试矩阵</u> | <u>建立局域网、弱网、断网重连、边看边录、蓝牙播放、休眠唤醒、远程控制等测试矩阵。</u> | <u>每个版本发布前有最小回归测试结果。</u> | P1 | Continuous | Draft |
| FRD-OPS-006 | <u>性能基线</u> | <u>记录当前实现和每次重构后的 CPU、内存、fps、延迟、错误率基线。</u> | <u>是否继续重构有数据依据。</u> | P0 | Phase 0 | Draft |
| FRD-OPS-007 | <u>安全配置检查</u> | <u>检查公网端口、daemon 暴露、token、密钥、NAS 凭据、日志泄密等风险。</u> | <u>远程上线前通过安全检查。</u> | P0 | Phase 3 | Draft |

---

## 20. 阶段路线图

### Phase 0：当前局域网可用与降抖

目标：保留当前实现，先让系统稳定、可观测、可定位问题。

P0 任务：

- 状态模块统一连接、摄像头、蓝牙、录像、Agent、daemon、Netdata 状态。
- 资源监控增加媒体业务指标。
- 日志增加 session_id/request_id。
- 摄像头预览保留 JPEG fallback，但对齐 frame pump 与前端刷新节奏。
- 蓝牙链路增加音频指标。
- Flutter 减少重复请求和无效重绘。

### Phase 1：Edge Gateway PoC

目标：验证 Mac mini 作为现场主节点是否可承接重负载。

P0 任务：

- Agent 非媒体能力迁移或复制到 Mac mini。
- 验证 Mac mini 能消费官方兼容媒体入口。
- Edge Gateway 可管理录像、截图、媒体库、日志、监控。
- 机器端 CPU 显著降载。

### Phase 2：主媒体链路重构

目标：主实时视频不再依赖 HTTP JPEG 轮询。

P0 任务：

- WebRTC/LiveKit 或等效媒体 track 主预览。
- 边看边录。
- 动作时间线。
- JPEG fallback 保留。
- 媒体指标可观测。

### Phase 3：手机端与公网远程

目标：手机端和桌面端均可异地访问查看和控制。

P0 任务：

- 不暴露 daemon。
- LiveKit/TURN/SFU 或同等级远程媒体方案。
- Token/角色/控制权。
- 手机麦克风上行。
- 远程安全审计。

### Phase 4：AI 与自动化

目标：AI 识别、追踪、语音、自动录像和对话控制。

P0/P1 任务：

- AI worker 资源隔离。
- AI 控制安全网关。
- 低清抽帧/低清 track。
- AI 事件与录像/动作时间线关联。

---

## 21. 注意内容与警告内容汇总

> [!CAUTION]
> 当前视频实现依赖机器端 local camera/GStreamerCamera。迁移到 Mac mini 前，必须验证新的媒体入口：daemon WebRTC/H.264、官方兼容媒体出口，或其他稳定媒体桥方案。

> [!CAUTION]
> 远程方案需要确认是否采用 LiveKit Cloud、自建 LiveKit、官方 central signaling、Tailscale/WireGuard，或多方案并存。不同方案会影响权限、成本、部署、延迟和维护难度。

> [!CAUTION]
> AI 功能应明确哪些在 Mac mini 本地运行，哪些在云端运行，哪些调用 Hugging Face Space App。不要默认把 AI 推理放到 Reachy 机器端。

> [!CAUTION]
> 手机麦克风上行与蓝牙播放是两个不同产品链路，长期建议统一到 WebRTC/LiveKit 音频链路；蓝牙可保留为兼容或本地播放能力。

> [!WARNING]
> “机器端直接挂载 NAS”与“机器端降载”可能冲突。建议默认由 Edge Gateway 负责 NAS 挂载和媒体写入，机器端只作为过渡方案。

> [!WARNING]
> “切换页面摄像头不得关闭”与“关闭实时摄像头释放资源”需要通过 Session 生命周期定义解决，否则容易出现 UI 状态和后端资源状态不一致。

> [!WARNING]
> “蓝牙播放时关闭声音但画面仍需存在”与“录像音画同步”需要明确关闭的是预览声音、录制音轨、机器人播放，还是手机端回放声。

> [!WARNING]
> “休眠仅保留唤醒动作，其余进程停止”与“远程控制/远程唤醒/状态监控”有潜在冲突。远程模式下需要保留最小守护组件。

---

## 22. 待确认问题清单

| ID | 问题 | 影响模块 | 优先级 | 建议决策 |
|---|---|---|---|---|
| Q-001 | Mac mini 是否 24h 与机器人同局域网并作为长期 Edge Gateway？ | ARCH / EDGE / REMOTE | P0 | 如果是，目标架构优先围绕 Edge Gateway 设计。 |
| Q-002 | 公网远程优先使用 LiveKit Cloud、自建 LiveKit，还是 VPN 内部访问？ | REMOTE / SECURITY | P0 | 产品化优先 LiveKit；内部测试可用 VPN。 |
| Q-003 | NAS 应挂载在机器端、Mac mini，还是二者都支持？ | STORAGE | P1 | 默认 Edge Gateway 挂载，机器端为兼容。 |
| Q-004 | 录像是否必须包含手机麦克风音频？ | MEDIA / AUDIO / STORAGE | P1 | 若必须，Phase 2 需加入音轨和同步设计。 |
| Q-005 | “人脸识别”是否涉及身份识别？ | AI / SECURITY | P1 | 若涉及身份，需要隐私和权限策略。 |
| Q-006 | 手机端是否需要后台持续预览或后台音频？ | CLIENT / AUDIO | P2 | 影响权限和功耗策略。 |
| Q-007 | 多端同时控制是允许、只读，还是必须互斥？ | CONTROL / REMOTE | P0 | 建议默认一个主控，多端可观看。 |
| Q-008 | 官方 App 与自研控制是否可以同时运行？ | APPS / CONTROL | P1 | 需要 App lock / session owner 策略。 |
| Q-009 | 目标低延迟指标是多少？例如 LAN <200ms，远程 <500ms？ | MEDIA / REMOTE | P1 | 需要设定验收阈值。 |
| Q-010 | 当前版本是否继续短期优化 JPEG，还是直接进入 Edge/LiveKit PoC？ | MEDIA / ARCH | P0 | 建议并行：短期止血 + Edge PoC。 |

---

## 23. 参考资料

[^official-core]: Reachy Mini Core Concepts & Architecture，说明 daemon 负责硬件 I/O、安全检查、传感器读取，并暴露 REST API 和 WebSocket；SDK 客户端可运行在网络上的其他机器。https://huggingface.co/docs/reachy_mini/en/SDK/core-concept

[^official-rest]: Reachy Mini REST API，说明 daemon 暴露 HTTP/WebSocket API，包含 Apps、Daemon、State、Move、Motors、Kinematics、Volume、HF Auth 等类别。https://huggingface.co/docs/reachy_mini/en/API/rest-api

[^official-media]: Reachy Mini Media Architecture，说明 daemon 统一管理 camera/audio，本地客户端使用 LOCAL backend，远程客户端使用 WEBRTC backend。https://huggingface.co/docs/reachy_mini/SDK/media-architecture

[^official-desktop]: Reachy Mini Control 官方桌面应用仓库，说明桌面端支持 daemon 生命周期、实时 3D 状态、App Store、WebRTC camera feed、DoA 音频可视化、控制器和自动更新。https://github.com/pollen-robotics/reachy-mini-desktop-app

[^official-js]: Reachy Mini JavaScript SDK & Web Apps，说明 Web app 通过 central signaling 和 WebRTC 支持手机/电脑远程访问，视频、音频和命令在 WebRTC 建立后流动。https://wiki.seeedstudio.com/reachymini_sdk_javascript-sdk/

[^official-mobile]: Reachy Mini 官方移动 App 页面，说明手机端支持 AI 对话、远程控制、实时摄像头、头部控制、社区应用浏览与启动等。https://apps.apple.com/es/app/reachy-mini/id6766823749?l=en-GB

[^official-apps]: Reachy Mini Building & Publishing Apps，说明 App 生态基于 Hugging Face Spaces，支持构建、发布和一键安装。https://huggingface.co/docs/reachy_mini/SDK/apps

[^official-ha]: Reachy Mini Home Assistant integration，说明 mDNS 发现、状态传感器、摄像头、音量、电机模式、wake/sleep、restart daemon 等集成能力。https://huggingface.co/docs/reachy_mini/en/integrations/home_assistant

[^livekit-flutter]: LiveKit Flutter SDK 支持 Flutter 多平台：Android、iOS、Web、macOS、Windows、Linux。https://github.com/livekit/client-sdk-flutter

[^livekit-deploy]: LiveKit self-hosting deployment 与 ports/firewall 文档，涉及 TURN、UDP、TLS、公网部署要求。https://docs.livekit.io/transport/self-hosting/deployment/

---

## 24. 后续编辑模板

新增需求时复制以下模板：

```markdown
| FRD-MODULE-XXX | <u>需求名称</u> | <u>需求描述。</u> | <u>验收标准。</u> | P? | Phase ? | Draft |
```

修改已有需求时建议追加变更记录：

```markdown
- 2026-07-08：修改 FRD-MEDIA-008，原因：确认主链路从 JPEG 迁移到 LiveKit。
```
