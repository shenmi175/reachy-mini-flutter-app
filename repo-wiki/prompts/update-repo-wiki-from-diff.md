# 根据当前 diff 更新 repo-wiki

请读取并严格遵守 `standalone-skills/repo-wiki-maintainer/SKILL.md`。

根据当前 git diff 更新 repo-wiki。只读取受影响源码、测试、配置和必要上下文，只更新相关 wiki 页面，并在 `repo-wiki/09-change-log.md` 记录本次手动更新。

硬性边界：
- 只允许修改 `repo-wiki/**`。
- 不要修改业务代码。
- 不要创建或修改 `.agents/**`、`.claude/**`、`AGENTS.md`、`CLAUDE.md`。
