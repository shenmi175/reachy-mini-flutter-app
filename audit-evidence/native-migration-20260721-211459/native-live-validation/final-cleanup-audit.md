# Reachy Mini 原生后端最终清理与实机验证审计

日期：2026-07-21（Asia/Shanghai）

## 结论

旧 Docker/WHIP/Ingress/Egress/Redis 媒体链路及其仓库实现已从 Reachy 运行路径中清除。当前产品运行时只保留 Windows 原生 LiveKit 与 Edge 两个手动启动服务，机器人地址由 hardware ID、mDNS 和实际路由动态解析。

本轮已验证诊断、趋势、原生实时视频和本地录像。实时音频/PTT 按要求未验证；电机功能和 Windows 重启后的冷启动策略也不在本轮通过结论内。

## 永久清理结果

| 项目 | 最终结果 |
| --- | --- |
| Reachy Compose 容器 | 已删除；Docker 中无容器 |
| `reachy_mini_flutter_default` 网络 | 已删除；仅保留 Docker 标准 `bridge`、`host`、`none` |
| `reachy_mini_flutter_livekit_redis_data` 卷 | 已删除 |
| 精确识别的 Reachy LiveKit/Ingress/Egress/Redis 镜像 | 已删除；Docker 中无镜像 |
| 无法严格证明归属的匿名卷 | 保留 3 个，不做越权删除 |
| 仓库旧 Docker/Compose/Dockerfile 实现 | 已删除；根目录 `docker` 路径不存在 |
| WHIP/Ingress API | 已删除；GET/POST 均返回标准 404 |
| Redis、Ingress、RTMP 旧端口 | 6379 无监听；旧 Ingress/RTMP 链路不再存在 |
| 固定机器人 URL、`bind_address`、固定 ICE 地址 | 已从 schema v2 运行配置和连接决策中删除 |
| 登录恢复任务 | `Reachy Mini Backend Resume` 不存在 |
| Docker Desktop HKCU 自启动项 | 不存在 |
| Reachy 服务启动方式 | `ReachyMiniLiveKit`、`ReachyMiniEdge` 均为 Manual |

Docker Desktop/WSL 属于用户外部运行时，Reachy 不再启动、停止或计入其健康状态。本轮没有执行 `wsl --shutdown`、宽泛 `taskkill`，也没有删除录像、外部容器或归属不明的数据。

## 关键实现校验

- 原生视频链：GStreamer I420 appsink → 容量 1 最新帧队列 → LiveKit `VideoSource` / `LocalVideoTrack`。
- 原生 LiveKit Python SDK 的视频发布参数已按真实 protobuf 构造方式修正，并加入真实 SDK 回归测试。
- Agent、Daemon 和媒体请求统一使用动态机器人解析与实际路由本机 IPv4；持久固定地址不再具有运行时权威性。
- Windows 控制器状态文件替换改为唯一临时文件加 `MoveFileExW(REPLACE_EXISTING | WRITE_THROUGH)` 重试，避免并发替换导致锁死或状态损坏。
- 静态源代码门禁禁止旧 Docker、WHIP、Ingress、Egress、Redis 编排及已删除配置字段重新进入产品路径。
- `/api/v1/config` 为 schema 2、自动地址模式，不含旧固定地址或旧媒体字段。

## 实机功能验证

### 诊断与趋势

- Release 诊断页实际显示 Agent、原生 LiveKit 服务/运行时、Edge 运行时、媒体桥、录像等阶段。
- 趋势页加载真实指标和曲线。
- Agent 指标代理连续返回 HTTP 200，未复现旧 `.106` 绑定导致的 502。
- 机器人日志确认请求来源为当前本机地址 `.104`，目标机器人保持 hardware ID 绑定并解析到 `.108`。

### 原生实时视频

- Release UI 中实际显示 1280×720 摄像头画面，帧率约 31–58 FPS。
- 连续观测区间：2026-07-21T15:10:08.127Z 至至少 15:27:54.782Z，约 17 分 47 秒。
- 媒体桥 PID 全程为 12684；参与者 SID `PA_cVMEDsPCGZmS`；视频轨道 SID `TR_VCKW5TJRk9r9XM`，未发生轨道或进程替换。
- 末次长稳态数据：输入帧 23847、发布帧 23671、丢弃 176、队列深度 0、状态 ready、issues 0。
- 压力测试期间出现一次 UI 租约心跳延迟警告，随后自动续租；同一 PID、SID、轨道和帧计数持续增长，视频未中断。

### 本地录像

- 实际生成并保留：`E:\develop\reachy_mini_flutter\edge-media\recordings\2026-07-21\reachy-mini-lan-20260721-230652.mp4`
- 大小 18,639,322 字节，时长 40.7712 秒。
- `ffprobe`：H.264 1280×720、50 FPS，并含 AAC 音轨。
- UI 自动化元素索引漂移曾误触发一次 0 帧录像，产生 1,099 字节无效文件；确认精确路径和大小后仅删除该无效文件，正常录像未受影响。

### 控制器重启与停止

- Release 设置页真实执行原生后端重启，operation `1784647726228072-1511995107` 完成并进入 running。
- 重启后所有权有效：LiveKit 服务/运行时 PID 为 26408/25336，Edge 服务/运行时 PID 为 35164/36020；实时视频再次正常显示。
- Release 设置页真实执行停止，operation `1784647877534916-437171191` 完成并进入 off。
- 停止后两个服务均为 Stopped/Manual，Reachy 运行时及媒体桥进程全部消失，端口全部释放。

## 自动化测试和构建

| 检查 | 结果 |
| --- | --- |
| `windows_edge_backend/tests` | 112 passed |
| Agent 测试 | 310 passed |
| Flutter 测试 | 229 passed |
| 控制器 Dart analyze | No issues found |
| 全项目 Flutter analyze | No issues found |
| Windows Release 构建 | 成功 |
| 最终旧链路门禁 + 原生发布回归 | 33 passed（项目 `.venv`） |

测试警告为第三方依赖弃用、测试密钥和 Flutter 测试 hit-test 提示，无测试失败。

## 最终冷态证据

在重新构建并打开 Release 前端、等待状态稳定后再次检查：

- `reachy_mini_flutter.exe` 正常运行，工作集约 193 MiB。
- `ReachyMiniLiveKit`：Stopped、Manual、PID 0。
- `ReachyMiniEdge`：Stopped、Manual、PID 0。
- 6379、7880、8050 均无监听。
- 无 `livekit-server`、Edge、媒体桥或 Reachy Python 进程。
- 无 `dartaotruntime.exe`、`dart.exe`、`dartvm.exe`。
- 无登录恢复任务，无 Docker Desktop HKCU Run 项。
- 打开 Release、刷新并等待均未隐式启动后端；前端设置页保持“电脑后端已关闭”，可由用户手动启动。

## 未纳入通过结论与后续人工动作

- 实时音频/PTT：按用户要求本轮未验证。
- 电机：未测试；机器人日志中另有 body rotation 通信警告及较早的 `motors.self_test` 失败记录，需另行专项审计。
- Windows 重启验收：尚未执行，避免未经确认重启用户电脑。需人工重启后确认 Reachy 服务、Docker Desktop 和 Reachy 相关 WSL 不自动启动。
- Docker Desktop 当前仍是用户外部进程；清理完成后由用户手动退出。Reachy 不再依赖或管理它。
- 总览在后端手动关闭时，局部系统卡片仍可能短暂显示“恢复中/正在确认”，但全局后端横幅和设置页正确显示“已关闭”。这是展示语义问题，不代表后端被启动，也不影响上述冷态证据。
