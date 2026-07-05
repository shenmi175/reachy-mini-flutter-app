# Code Map

## Top-level areas

| Path | Type | Focus |
|---|---|---|
| `lib/` | Flutter app | 全量产品代码 |
| `test/` | Validation | 28 个 Dart 测试 |
| `agent/` | Embedded Control Agent | Agent 代码快照与可复用运行脚本 |
| `external/` | 外部源码 | 官方 SDK/原始桌面实现参考 |
| `tools/` | 运维脚本 | Agent/daemon 部署辅助 |
| `docs/` | 设计与迁移文档 | 迁移状态与路线图 |
| `repo-wiki/` | 内部知识库 | 当前文档 |

## Primary `lib/src` map

| Module | 关键文件 | 说明 |
|---|---|---|
| `app/` | `main.dart`, `reachy_mini_app.dart`, `app_shell.dart`, `route_registry.dart` | 启动与全局页面框架 |
| `core/config/` | `app_config.dart` | URL、轮询周期与默认行为 |
| `core/logging/` | `event_log.dart`, `machine_log_controller.dart` | 应用/系统日志链 |
| `features/` | `overview/`, `monitoring/`, `diagnostics/`, `control/`, `media/`, `motors/`, `nas/` | 页面与页面级控制器 |
| `services/` | `http/`, `commands/`, `endpoints/`, `monitoring/`, `storage/`, `webrtc/`, `websocket/` | 与 Agent/Daemon/Testbench 通讯 |
| `shared/` | `theme/`, `widgets/` | 跨模块复用的公共 UI |

## Notable entry classes

- `lib/main.dart`: Windows bootstrap + app run.
- `lib/src/app/reachy_mini_app.dart`: service/controller ownership.
- `lib/src/app/app_shell.dart`: page shell and control wiring.
- `lib/src/features/overview/overview_controller.dart`: 健康状态主循环。
- `lib/src/features/monitoring/live_monitoring_controller.dart`: WebSocket/live + fallback。
- `lib/src/features/media/media_controller.dart`: camera/media/audio/bluetooth domain orchestration。
- `lib/src/services/commands/reachy_command_client.dart`: command envelope transport.

