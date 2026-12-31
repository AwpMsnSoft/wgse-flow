# PR 标题采用标准的 Conventional Commits 类型，并按类型分配给分支种

Feature 与 Bugfix 以 squash 落地，PR 标题就是 develop 上的提交主题，也是变更日志的来源。我们决定 PR 标题只用约定俗成的标准类型前缀——`feat`、`fix`、`docs`、`style`、`refactor`、`perf`、`test`、`build`、`ci`、`chore`、`revert`——外加发布用的 `release`，并按类型分配给分支种：`fix` 与 `revert` 归 Bugfix 与 Hotfix，`release` 归 Release，其余全部归 Feature。

`revert` 同时对 Feature 开放，也对 Bugfix 与 Hotfix 开放：修复紧急缺陷时，第一时间回退已经合入的改动是常用手段，它不应该被分支种挡住。

## Consequences

- 文档、重构、杂务这类任务都是 Feature，从 Issue 起分支，不为它们另设分支种。
- back-merge 的 PR 统一用 `release: back-merge <Tag>`，不引入非标准的类型。
- 类型与分支种不符的标题，在主仓库的分支上会被 `check` 阻断；fork PR 上按标题推断分支种时，`revert` 推断为 Feature，因为 fork PR 只进 develop。
