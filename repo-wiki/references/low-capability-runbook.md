# 低能力模型执行清单

这是给低级模型的“不要想太多”流程。每一步完成后再下一步。

## A. 初始化

1. 确认当前目录：`pwd`。
2. 确认项目根：`git rev-parse --show-toplevel 2>/dev/null || pwd`。
3. 进入项目根：`cd <repo_root>`。
4. 运行：`python standalone-skills/repo-wiki-maintainer/scripts/repo_wiki_tool.py init --root .`。
5. 运行：`python standalone-skills/repo-wiki-maintainer/scripts/repo_wiki_tool.py scan --root .`。
6. 打开 `repo-wiki/meta/repo-scan.md`，只读摘要、语言统计、重要文件、入口候选。
7. 打开根配置文件，例如 `package.json`、`pyproject.toml`、`go.mod`、`Cargo.toml`。
8. 打开入口候选文件，记录 `path:line`。
9. 写 `00-overview.md`、`01-architecture.md`、`02-code-map.md`。
10. 写 `09-change-log.md` 第一条。
11. 运行 `check`。
12. 最终回复用户。

## B. 根据 diff 更新

1. 运行 `scan`。
2. 运行 `changed --base HEAD~1`；失败就用 `changed --base HEAD`。
3. 打开 `repo-wiki/meta/changed-files.md`。
4. 对每个 changed file 判断类型：源码 / 测试 / 配置 / 文档 / 删除 / 重命名。
5. 只读相关文件和对应测试。
6. 更新对应模块页；若没有模块页，创建 `repo-wiki/modules/<name>.md`。
7. 如果入口/API 变了，更新 `05-api-and-entrypoints.md` 或 `repo-wiki/api/*.md`。
8. 如果命令/依赖变了，更新 `03-runtime-and-commands.md`。
9. 如果配置/env/schema 变了，更新 `04-data-and-config.md`。
10. 总是更新 `09-change-log.md`。
11. 运行 `check`。
12. 用 `git diff -- repo-wiki` 确认只改了 wiki。

## C. 判断文件属于哪个页面

| 变化 | 更新页面 |
|---|---|
| `package.json`, `pnpm-lock.yaml`, `yarn.lock`, `requirements.txt`, `pyproject.toml` | `03-runtime-and-commands.md`, `04-data-and-config.md` |
| `routes`, `controllers`, `api`, `server`, `handlers` | `05-api-and-entrypoints.md`, `api/*.md` |
| `services`, `domain`, `core`, `lib` | `01-architecture.md`, `modules/*.md` |
| `tests`, `spec`, `e2e` | `07-tests-and-quality.md`, related module page |
| `Dockerfile`, `docker-compose`, `.github/workflows`, CI | `03-runtime-and-commands.md`, `07-tests-and-quality.md` |
| DB migrations/schema/models | `04-data-and-config.md`, related module page |
| README/docs only | `00-overview.md` only if it changes project truth |

## D. 不确定时怎么写

不要猜。写：

```md
- [待确认] <问题>。已检查：`path/a`, `path/b`；未找到明确证据。
```

## E. 常见错误

- 错误：只看文件名就写结论。正确：打开文件，找关键符号和调用关系。
- 错误：全量重写所有 wiki。正确：只更新受影响页面。
- 错误：删除人工说明。正确：保留 human:keep 块。
- 错误：把 repo wiki 当 README。正确：它是 AI 代码定位地图。
- 错误：为了写 wiki 去改代码。正确：不改业务代码。
