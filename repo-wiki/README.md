# Repo Wiki

该目录为当前仓库的本地知识库（Repo Wiki），用于记录：

- 架构与运行入口
- 路由与页面能力
- API 入口与轮询/WS 策略
- 命令模型与恢复行为
- 配置与运行时默认值
- 迁移状态、测试与关键决策

## 使用方式

- 首页入口：[`index.md`](./index.md)
- 核心索引页面：`00-overview.md` 到 `09-change-log.md`
- 模块文档：
  - [`modules/app.md`](./modules/app.md)
  - [`modules/features.md`](./modules/features.md)
  - [`modules/services.md`](./modules/services.md)
  - [`modules/agent.md`](./modules/agent.md)
  - [`modules/commands.md`](./modules/commands.md)
  - [`modules/routes.md`](./modules/routes.md)
- 辅助文档：
  - [`flows/route-overview-to-safety.md`](./flows/route-overview-to-safety.md)
  - [`api/endpoint-table.md`](./api/endpoint-table.md)

## 更新策略

- 主要文档按关键文件变更做同步更新（尤其 `lib/` 下主入口与服务层文件）。
- 大幅改动建议按 `repo-wiki/scripts/repo_wiki_tool.py` 生成检查差异后再人工修订。
- 对外部依赖、路由边界和平台-only 能力改动，需同步更新：
  - 路由状态
  - 决策记录
  - 变更日志

## 生成依据

- `repo-wiki/meta/repo-scan.md`
- `docs/migration-feature-inventory.md`
- `docs/migration-roadmap.md`
- 关键源码目录：`lib/`, `test/`, `agent/`, `tools/`

