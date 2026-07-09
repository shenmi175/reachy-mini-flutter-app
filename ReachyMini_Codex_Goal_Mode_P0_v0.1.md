# Reachy Mini Codex `/goal` 模式设计（P0 v0.1）

> 目的：把 P0 阶段拆成可由 Codex `/goal` 持续执行、可验证、可回退、可审计的目标卡片。  
> 本文件不是系统架构路线图，也不是长期需求清单；它只用于指导 AI 编码代理在当前 P0 阶段安全推进代码改动。

---

## 1. 设计原则

1. 每个 `/goal` 只做一个 durable objective，必须有明确的停止条件。
2. 长说明放在 `.md` 文件里，`/goal` 命令只指向文件，避免 4000 字符限制和上下文丢失。
3. P0 不使用一个超大 `/goal` 一次性完成；按目标卡片顺序执行。
4. 每个目标卡片必须包含：目标、上下文、允许修改、禁止修改、检查点、验收命令、停止条件、交付格式。
5. Codex 每完成一个检查点必须更新 `docs/codex-goals/P0-GOAL-STATUS.md`。
6. 涉及真实机器动作、daemon 修改、端口暴露、密钥、公网部署时必须暂停并请求用户确认。
7. 旧 JPEG 预览链路只作为 fallback；P0 主线是 Windows 后端、实时视频抽象、命令/状态/日志聚合。
8. 不要把长期 LiveKit、公网、多端、AI 自动化一次性混入 P0；只保留接口预留。

---

## 2. 推荐文件结构

建议在仓库中增加：

```text
docs/
  codex-goals/
    README.md
    P0-00-goal-index.md
    P0-GOAL-STATUS.md
    P0-01-windows-edge-backend-foundation.goal.md
    P0-02-flutter-backend-switch.goal.md
    P0-03-command-status-log-resource-path.goal.md
    P0-04-media-preview-abstraction.goal.md
    P0-05-realtime-video-poc.goal.md
    P0-06-p0-hardening-and-handoff.goal.md
  interface-contracts.md
```

`AGENTIC.md` 只放长期稳定规则；P0 的活跃范围、检查点和验收标准放在 `docs/codex-goals/*.goal.md`。

---

## 3. `/goal` 使用流程

每个目标建议这样跑：

```text
/plan Read AGENTIC.md and docs/codex-goals/P0-01-windows-edge-backend-foundation.goal.md. Inspect the repo and produce a checkpoint implementation plan. Do not edit files yet.
```

你审查计划后，再执行：

```text
/goal Implement docs/codex-goals/P0-01-windows-edge-backend-foundation.goal.md. Work checkpoint by checkpoint, keep docs/codex-goals/P0-GOAL-STATUS.md updated, run the listed validation commands, and stop only when all Done When conditions pass or when blocked by missing user/runtime information.
```

查看进度：

```text
/goal
```

暂停：

```text
/goal pause
```

恢复：

```text
/goal resume
```

清除：

```text
/goal clear
```

---

## 4. Goal 卡片模板

每个 `.goal.md` 使用下面模板：

```md
# P0-XX: <短目标名>

## Goal

一句话说明本目标要完成什么。只能有一个主目标。

## Why This Goal Exists

说明为什么现在要做它，以及它解决哪类 P0 风险。

## Required Reading Before Editing

- `AGENTIC.md`
- `docs/codex-goals/P0-00-goal-index.md`
- 与本目标相关的代码路径
- 与本目标相关的功能需求文档或接口文档

## Current Assumptions

列出本目标允许暂时假设的事实，例如：
- Windows 是当前主客户端。
- 官方 daemon 不改。
- 旧机器端 JPEG 预览只保留 fallback。
- 机器端 Agent 后续轻量化，但本目标不一次性删除旧链路。

## Allowed Changes

列出允许改的目录和类型。

## Forbidden Changes

列出绝对禁止事项，例如：
- 不修改 `external/reachy_mini`。
- 不暴露 daemon 端口到公网。
- 不提交密钥。
- 不让 Flutter widget 直接调用 HTTP/WebRTC/平台 API。
- 不把长期 LiveKit/公网/AI 做进本目标。

## Checkpoints

- [ ] C1: ...
- [ ] C2: ...
- [ ] C3: ...

每个 checkpoint 完成后更新 `docs/codex-goals/P0-GOAL-STATUS.md`。

## Validation

列出必须运行的最小验证命令，例如：
- `flutter analyze`
- `flutter test <focused tests>`
- `python -m compileall ...`
- `python -m unittest ...`
- Windows backend health smoke
- 手动 real-device smoke，如果涉及真实机器

## Done When

列出可验证的完成条件。

## Stop And Ask User When

列出必须暂停的问题：
- 需要真实机器执行动作。
- 需要安装新生产依赖。
- 需要改官方 daemon。
- 需要公网端口、密钥、证书。
- 发现当前代码结构与目标文件路径严重不符。

## Final Handoff Format

要求 Codex 最终输出：
- changed files
- what changed
- validation results
- known gaps
- next recommended goal
```

---

## 5. P0 Goal 集合

### P0-01: Windows Edge Backend Foundation

**目标**：建立 Windows 后端骨架，作为 Flutter 和机器端之间的新主后端入口，但不迁移完整媒体链路。

**应做**：
- 新建或扩展 Windows 后端服务目录。
- 实现 health/status/config/logs 基础接口。
- 建立后端配置模型：robot daemon URL、machine agent URL、backend mode。
- 增加统一错误模型和 request_id。
- 增加基础日志。
- 保持可在 Windows 本地启动。

**不做**：
- 不实现完整实时视频。
- 不替换 Flutter 媒体页面。
- 不删除旧机器端 Agent。
- 不改官方 daemon。

**推荐 `/goal`**：

```text
/goal Implement docs/codex-goals/P0-01-windows-edge-backend-foundation.goal.md. Keep the implementation small and runnable on Windows. Stop when health/status/config/logs endpoints work and focused backend checks pass.
```

---

### P0-02: Flutter Backend Switch

**目标**：让 Flutter 支持连接 Windows 后端和旧机器端 Agent 两种模式，并把连接状态统一显示。

**应做**：
- 新增 `BackendMode`：`legacyMachineAgent` / `windowsEdgeBackend`。
- 新增 `WindowsBackendClient`。
- 配置页支持填写 Windows 后端地址。
- 顶部/状态区显示 Flutter -> Windows 后端、Windows 后端 -> 机器端的连接状态。
- 保留旧 Control Agent 地址作为 fallback。
- UI 不直接拼 endpoint。

**不做**：
- 不实现视频重构。
- 不删除旧 `AgentClient`。
- 不改控制命令语义。

**推荐 `/goal`**：

```text
/goal Implement docs/codex-goals/P0-02-flutter-backend-switch.goal.md. The app must be able to switch between legacy machine agent and windows edge backend modes without breaking existing screens.
```

---

### P0-03: Command, Status, Log, Resource Path

**目标**：让 Windows 后端成为命令、状态、日志、资源信息的聚合入口。

**应做**：
- Windows 后端接收 Flutter 命令请求，转发到机器端 Agent 或 daemon 的既有安全路径。
- 所有命令有 `command_id`、ack、timeout、error_code。
- 聚合机器端状态、Netdata/资源摘要、Agent 状态、daemon 状态。
- Flutter 状态模块消费统一摘要。
- 结构化日志进入统一日志面板。

**不做**：
- 不自动执行真实机器动作；真实动作 smoke 必须请求用户确认。
- 不加入 AI/公网/多端。

**推荐 `/goal`**：

```text
/goal Implement docs/codex-goals/P0-03-command-status-log-resource-path.goal.md. Commands must be traceable by command_id and the UI must show degraded states instead of flickering offline.
```

---

### P0-04: Media Preview Abstraction

**目标**：把 Flutter 媒体页面从旧 JPEG endpoint 解耦，为实时视频主链路做准备。

**应做**：
- 新增 `MediaPreviewController` 抽象。
- 保留 `LegacyJpegPreviewController` 作为 fallback。
- 新增 `RealtimeVideoPreviewController` 接口壳。
- 媒体页面只依赖 controller/service，不直接请求 `/api/v2/media/camera/frame`。
- 保持现有预览可用。
- 状态模型包含 `idle/connecting/streaming/stale/fallback/error`。

**不做**：
- 不实现完整实时视频。
- 不引入 LiveKit。
- 不删除旧 JPEG fallback。

**推荐 `/goal`**：

```text
/goal Implement docs/codex-goals/P0-04-media-preview-abstraction.goal.md. Refactor the media page so it depends on MediaPreviewController, with legacy JPEG preserved as fallback and realtime controller ready for the next goal.
```

---

### P0-05: Realtime Video PoC

**目标**：验证 Flutter 通过 Windows 后端显示实时视频，旧 JPEG 只作为 fallback。

**应做**：
- Windows 后端提供最小实时视频会话接口。
- Flutter 使用 `RealtimeVideoPreviewController` 显示实时视频。
- 如果使用 `flutter_webrtc`，保留 SDP 原文，不裁剪终止 CRLF。
- 保留旧 JPEG fallback。
- 记录 fps、latency、connection state、error reason。
- 完成首帧 smoke 或明确记录阻塞原因。

**不做**：
- 不实现公网远程。
- 不实现 LiveKit Cloud。
- 不实现多端同时观看。
- 不实现 AI tracking。
- 不承诺音画同步已完成。

**推荐 `/goal`**：

```text
/goal Implement docs/codex-goals/P0-05-realtime-video-poc.goal.md. Stop when Flutter can display realtime video through the Windows backend or when a documented upstream/runtime blocker prevents first frame.
```

---

### P0-06: P0 Hardening And Handoff

**目标**：收敛 P0，确保旧功能可回退、新路径可验证、文档可继续迭代。

**应做**：
- 补充 `docs/interface-contracts.md`。
- 补充 `docs/codex-goals/P0-GOAL-STATUS.md`。
- 汇总 known gaps。
- 运行集中验证。
- 输出下一阶段建议。

**推荐 `/goal`**：

```text
/goal Implement docs/codex-goals/P0-06-p0-hardening-and-handoff.goal.md. Focus on verification, interface docs, fallback paths, and a clean handoff rather than new features.
```

---

## 6. P0-GOAL-STATUS.md 模板

```md
# P0 Goal Status

## Current Goal

- Goal ID:
- Status: not_started | running | blocked | done
- Started:
- Last updated:

## Checkpoint Log

| Time | Goal | Checkpoint | Result | Evidence |
|---|---|---|---|---|

## Validation Log

| Time | Command | Result | Notes |
|---|---|---|---|

## Decisions

| Time | Decision | Reason | Owner |
|---|---|---|---|

## Blockers

| ID | Blocker | Needed From User | Status |
|---|---|---|---|

## Handoff Summary

- Changed files:
- Working behavior:
- Known gaps:
- Next recommended goal:
```

---

## 7. 一次性 P0 Master Goal（不推荐首选）

如果必须让 Codex 一次性跑整个 P0，可以使用下面这个 master goal，但风险更高，建议只在目标卡片已经写好后使用：

```text
/goal Complete the P0 goal set in docs/codex-goals/P0-00-goal-index.md, in order from P0-01 through P0-06. Work checkpoint by checkpoint, update docs/codex-goals/P0-GOAL-STATUS.md after each checkpoint, run each goal's validation commands, keep legacy media fallback working, do not modify external/reachy_mini, and stop only when P0-06 handoff is complete or when blocked by a required user/runtime decision.
```

---

## 8. Codex 必须暂停的情况

Codex 遇到以下情况必须暂停，不要自行决定：

1. 需要真实机器执行可能导致运动、休眠、重启、音量突变的命令。
2. 需要修改 `external/reachy_mini` 或官方 daemon。
3. 需要新增生产依赖、安装系统服务、开放端口或配置防火墙。
4. 需要公网、TLS、token、密钥、SSH 私钥。
5. 发现当前代码与 goal 假设冲突，导致需要改目标边界。
6. 实时视频首帧失败且错误原因不明确。
7. 测试失败涉及安全、命令、WebRTC、状态汇总、日志链路。

---

## 9. P0 最小验收定义

P0 结束时至少满足：

1. Flutter 可连接 Windows 后端。
2. Windows 后端可聚合机器端 daemon/Agent 基础状态。
3. 命令路径支持 command_id、ack、timeout、error_code。
4. 资源/日志/状态进入统一 UI 或统一服务模型。
5. Flutter 媒体页不再直接绑定旧 JPEG endpoint。
6. 旧 JPEG 预览仍可作为 fallback。
7. 实时视频 PoC 有明确结果：成功显示首帧，或有可复现 blocker。
8. 不修改官方 daemon。
9. 不暴露 daemon 局域网端口到公网。
10. 所有新增接口写入 `docs/interface-contracts.md`。
