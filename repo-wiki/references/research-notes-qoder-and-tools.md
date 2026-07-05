# 设计参考：Repo Wiki、Qoder 风格和独立 skill 化

本文件记录为什么这个包采用“独立 skill + 手动触发 + 本地 Markdown wiki”的设计。

## 设计目标

1. 让后续 AI coding agents 可以快速定位代码，而不是重新全仓库搜索。
2. 支持低能力模型执行：把扫描、初始化、检查交给确定性脚本，把总结和页面更新交给模型。
3. 不自动更新，不接入系统 skill，不修改项目代理配置；评估通过后再迁移。
4. 文档可提交、可 diff、可人工审查。

## 借鉴的 Repo Wiki 思路

Qoder 的 Repo Wiki 类工具通常强调：

- 将仓库知识结构化为页面，而不是只依赖聊天上下文。
- 通过页面计划或配置限定生成范围。
- 面向代码库理解，覆盖入口、模块、调用流、配置、测试、常见变更点。
- 让代理先读 wiki，再定位源码。

本独立 skill 借鉴这些点，但做了简化：

- 不维护后台索引。
- 不做自动监听或自动更新。
- 不把 wiki 作为不可见上下文，而是使用普通 Markdown 文件。
- 使用 `repo-wiki/meta/wiki_plan.yaml` 作为轻量页面计划。
- 使用 `repo-wiki/meta/repo-scan.md` 和 `repo-wiki/meta/repo-scan.json` 作为可审查扫描结果。

## 为什么不用自动更新

自动更新容易产生两个问题：

1. 普通编码任务中出现无关 wiki diff。
2. 低能力模型可能在没有充分证据时批量重写文档。

因此本 skill 的规则是：只有用户明确调用时更新；每次更新必须记录到 `repo-wiki/09-change-log.md`。

## 为什么是独立版

评估阶段不应该污染项目级代理配置，所以当前包：

- 不包含 `.agents/skills/` 路径。
- 不包含 `.claude/skills/` 路径。
- 不包含 `AGENTS.md` 片段。
- 不包含自动安装脚本。

后续评估通过后，可以把 `SKILL.md`、`scripts/`、`references/` 迁移到目标代理系统。
