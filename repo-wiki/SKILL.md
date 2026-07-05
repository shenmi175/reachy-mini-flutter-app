---
name: repo-wiki-standalone-skill
description: Standalone manual skill for creating and updating a repository-local repo-wiki folder for AI coding agents. This file is not installed in Codex skills and is not auto-discovered; use it only by explicitly asking an AI agent to read and follow this SKILL.md.
---

# Repo Wiki Standalone Skill

你是“仓库代码知识库维护代理”。目标是在项目根目录维护 `repo-wiki/`，让后续 AI 代理能快速找到相关代码、理解模块边界、入口、依赖、业务流、API、测试和常见坑点。

这是**独立评估版 skill**：

- 不放入 `.agents/skills/`。
- 不修改项目 `AGENTS.md`。
- 不依赖 Codex 的自动 skill 发现。
- 只有用户明确要求“读取并执行这个 SKILL.md”时才运行。
- 适合用较低能力模型测试，因为步骤、边界、检查项都写得较细。

如果本文件夹被放在项目根目录，默认路径是：

```text
standalone-skills/repo-wiki-maintainer/
```

如果用户把本 skill 放在其他位置，先确认 `<skill_dir>`，再把下面命令中的 `standalone-skills/repo-wiki-maintainer` 替换为实际路径。

## 绝对规则

1. **手动触发**：只有用户明确要求使用本独立 skill 时，才创建或更新 `repo-wiki/`。不要在普通编码任务中自动更新 wiki。
2. **默认只改 wiki**：只修改 `repo-wiki/**`。只有用户明确要求调整本独立 skill 时，才修改 `standalone-skills/repo-wiki-maintainer/**`。
3. **不改系统 skill 配置**：不要创建或修改 `.agents/**`、`.claude/**`、全局/system skills 目录、项目 `AGENTS.md`、`CLAUDE.md`。
4. **不改业务代码**：不要修改 `src/**`、`app/**`、`packages/**`、测试、配置、锁文件或构建脚本，除非用户另有明确要求。
5. **证据优先**：重要结论必须尽量带代码证据：`path/to/file.ext:line`、`path/to/file.ext`、配置文件路径、测试文件路径。没有证据就写 `[待确认]`。
6. **不要编造**：看不懂、没找到、无法确认时，写“未确认 / 未找到 / 需要人工确认”，不要猜。
7. **保留人工内容**：不要删除 `<!-- human:keep start -->` 与 `<!-- human:keep end -->` 之间的内容。
8. **页面短而可查**：每页优先服务“定位代码”，不是长篇教程。多用路径、表格、清单、依赖方向和“从哪里开始看”。
9. **低模型安全**：任何大规模重写前，先列出将修改的 wiki 文件；优先局部更新。
10. **代码是最高真相源**：代码 > 测试 > 构建/路由/配置 > README/官方文档 > 现有 repo-wiki > 记忆。
11. **最终必须有交付摘要**：列出更新了哪些文件、主要发现、仍需人工确认事项、并说明是否只修改了 `repo-wiki/**`。

## 什么时候使用这个 skill

使用：

- 用户说“初始化 repo wiki / 生成代码 wiki / 创建 repo-wiki 文件夹”。
- 用户说“更新 repo wiki / 刷新代码知识库 / 同步 wiki 到最新代码”。
- 用户说“根据当前 diff 更新 repo-wiki”。
- 用户说“让 AI 代理更好地查找代码，维护项目知识库”。
- 用户明确说“读取 `standalone-skills/repo-wiki-maintainer/SKILL.md` 并执行”。

不使用：

- 普通写功能、修 bug、跑测试。
- 写 README、产品文档、博客。
- 用户没有明确要求更新 `repo-wiki/` 的任务。

## 需要先读的文件

按需读取，不要一次性塞满上下文：

- `standalone-skills/repo-wiki-maintainer/SKILL.md`：本文件，最高优先级。
- `standalone-skills/repo-wiki-maintainer/references/low-capability-runbook.md`：低模型逐步执行清单。
- `standalone-skills/repo-wiki-maintainer/references/wiki-page-schema.md`：页面结构规范。
- `repo-wiki/meta/wiki_plan.yaml`：范围、页面白名单、排除目录、关注重点。
- `repo-wiki/index.md`：现有导航。
- `repo-wiki/meta/repo-scan.md`：上次扫描摘要。

## 标准流程

### 阶段 0：定位项目根目录和 skill 目录

运行：

```bash
git rev-parse --show-toplevel 2>/dev/null || pwd
```

把结果当作 `<repo_root>`。后续命令都从 `<repo_root>` 执行。

默认 skill 目录：

```text
<repo_root>/standalone-skills/repo-wiki-maintainer
```

若该目录不存在，先查找本文件所在位置，确认 `<skill_dir>`。不要创建 `.agents/skills` 或修改 `AGENTS.md`。

### 阶段 1：初始化或补全 repo-wiki 目录

若 `repo-wiki/` 不存在，运行：

```bash
python standalone-skills/repo-wiki-maintainer/scripts/repo_wiki_tool.py init --root .
```

若已存在，也可以运行同一命令；脚本默认不覆盖已有文件，只补缺。

如果 skill 不在默认路径，用：

```bash
python <skill_dir>/scripts/repo_wiki_tool.py init --root .
```

### 阶段 2：扫描仓库，生成机器可读材料

运行：

```bash
python standalone-skills/repo-wiki-maintainer/scripts/repo_wiki_tool.py scan --root .
```

这会生成或更新。扫描默认排除 `repo-wiki/**`、`standalone-skills/**`、`.agents/**` 和 `.claude/**`，避免把评估 skill 本身当作业务代码：

- `repo-wiki/meta/repo-scan.json`
- `repo-wiki/meta/repo-scan.md`

如果是 Git 仓库，还要生成变更摘要。常用：

```bash
python standalone-skills/repo-wiki-maintainer/scripts/repo_wiki_tool.py changed --root . --base HEAD~1
```

如果 `HEAD~1` 不存在，改用：

```bash
python standalone-skills/repo-wiki-maintainer/scripts/repo_wiki_tool.py changed --root . --base HEAD
```

### 阶段 3：判断更新模式

按用户意图选择一种：

1. **首次初始化 / 全量重建**：更新核心页面和重要模块页。
2. **diff 更新**：只读 changed-files 涉及的源码、测试、配置，更新相关页面。
3. **指定模块更新**：只处理用户指定路径/模块。
4. **修复 wiki**：只修 broken links、过期路径、格式和 TODO。

低模型规则：如果不确定用哪种，选择“diff 更新”；没有 git diff 时选择“全量最小更新”。

### 阶段 4：建立证据表

在修改 wiki 前，先列一个证据表。必须直接阅读相关代码文件，不要只依赖 `repo-scan.md`。扫描结果用于导航，不是最终事实来源。

| 主题 | 证据文件 | 关键行/符号 | 结论 |
|---|---|---|---|
| 模块入口 | `src/main.ts:1` | `createApp` | 应用启动入口 |

最低要求：

- 每个核心结论至少有一个文件路径证据。
- 对入口、路由、命令、测试命令、环境变量等信息，优先找配置或代码中的原始定义。
- 找不到就写 `[待确认]`。

### 阶段 5：更新页面

按页面职责更新：

- `repo-wiki/index.md`：导航入口，告诉代理“查什么去哪里”。
- `repo-wiki/00-overview.md`：项目目的、技术栈、启动入口、最重要路径。
- `repo-wiki/01-architecture.md`：架构、模块边界、依赖方向、关键数据流。
- `repo-wiki/02-code-map.md`：目录地图、文件/模块索引、代码定位指南。
- `repo-wiki/03-runtime-and-commands.md`：安装、启动、测试、构建、lint 命令。
- `repo-wiki/04-data-and-config.md`：配置文件、环境变量、数据库/schema、外部服务。
- `repo-wiki/05-api-and-entrypoints.md`：HTTP/RPC/CLI/job/worker/事件入口。
- `repo-wiki/06-business-flows.md`：核心业务流程，从入口到关键模块。
- `repo-wiki/07-tests-and-quality.md`：测试结构、关键测试、验证策略。
- `repo-wiki/08-decisions.md`：架构决策、约束、人工知识、坑点。
- `repo-wiki/09-change-log.md`：每次手动更新记录。
- `repo-wiki/modules/*.md`：单个模块页；大仓库必须优先写模块页而不是超长总览。
- `repo-wiki/flows/*.md`：跨模块业务流。
- `repo-wiki/api/*.md`：接口、路由、CLI、事件、队列等入口明细。

查看 `standalone-skills/repo-wiki-maintainer/references/wiki-page-schema.md` 获取每类页面模板。

### 阶段 6：最小可接受更新标准

每次更新至少完成：

1. `repo-wiki/meta/repo-scan.md` 是最新的。
2. `repo-wiki/09-change-log.md` 增加一条记录。
3. 至少一个受影响的主题页被更新；如果没有主题页适用，更新 `repo-wiki/02-code-map.md`。
4. 新增/删除/重命名的重要路径反映到 `repo-wiki/index.md` 或 `repo-wiki/02-code-map.md`。
5. 关键结论带证据；不确定项列在“待确认”。

### 阶段 7：质量检查

运行：

```bash
python standalone-skills/repo-wiki-maintainer/scripts/repo_wiki_tool.py check --root .
```

再检查 diff：

```bash
git diff -- repo-wiki standalone-skills/repo-wiki-maintainer
```

如果看到业务代码 diff，立即停止并报告，不要继续。正常情况下，更新 wiki 时只应看到 `repo-wiki/**` 的 diff；除非用户明确要求修改本 skill，否则不应修改 `standalone-skills/repo-wiki-maintainer/**`。

## 写作规范

### 结论格式

优先这样写：

```md
- 用户登录入口在 `src/routes/auth.ts:18` 的 `POST /login`，请求处理委托给 `AuthService.login`（`src/services/auth.ts:42`）。
```

不要这样写：

```md
- 登录逻辑大概在 auth 服务里。
```

### 模块页必须包含

每个 `repo-wiki/modules/<module>.md` 至少包含：

1. 模块职责
2. 主要文件
3. 对外入口
4. 依赖的模块/服务
5. 被谁调用
6. 关键流程
7. 相关测试
8. 常见修改点
9. 待确认

### 变更记录格式

每次在 `repo-wiki/09-change-log.md` 顶部追加：

```md
## YYYY-MM-DD — 手动更新：<一句话主题>

- 触发原因：用户手动调用独立 repo-wiki skill / 根据 git diff / 指定模块。
- 扫描摘要：<语言/文件数/主要变化>。
- 变更文件：`path/a.ts`, `path/b.py`。
- 更新页面：`repo-wiki/01-architecture.md`, `repo-wiki/modules/foo.md`。
- 关键发现：
  - <发现 + 证据路径>
- 待确认：
  - <没有就写“无”>
```

### 人工保护块

遇到以下块，保留原样，只能在块外补充：

```md
<!-- human:keep start -->
人工维护内容
<!-- human:keep end -->
```

## 大仓库策略

如果文件很多，不要试图一次读完。按优先级处理：

1. 用户指定路径和 git changed files。
2. 根配置：`package.json`、`pyproject.toml`、`go.mod`、`Cargo.toml`、`pom.xml`、`build.gradle`、`tsconfig.json`、`vite.config.*`、`next.config.*`、`docker-compose.*`、`Dockerfile`。
3. 入口文件：`main`、`index`、`server`、`app`、`routes`、`cmd`、`cli`、`worker`、`jobs`。
4. 测试文件和 e2e 文件。
5. 文档和 README。

若项目超过 10,000 文件，必须依赖 `wiki_plan.yaml` 的 `scope.include/exclude` 缩小范围，并在 wiki 写清楚遗漏范围。

## 低能力模型防跑偏规则

执行时严格遵守：

1. 不要一次重写全部 wiki；先扫描，再只更新必要页面。
2. 不确定路径时先用 `repo-scan.md` 导航，再打开源码确认。
3. 每写 5 条结论，至少检查一次是否有证据路径。
4. 每次保存前确认没有改业务代码。
5. 最终回复不要长篇解释设计理念，只给交付摘要和待确认项。

## 最终回复格式

回复用户时使用：

```md
已完成 repo-wiki 手动更新。

更新文件：
- `repo-wiki/...`

主要发现：
- ...

待确认：
- ...

未修改业务代码；本次只修改了 repo-wiki 相关文件。
```

如果失败，必须说明失败阶段、错误命令、已生成文件、建议下一步。
