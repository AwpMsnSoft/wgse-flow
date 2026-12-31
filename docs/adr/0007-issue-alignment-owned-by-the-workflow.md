# Issue 的对齐由工作流保证：GitHub 原生联动打底，Engine 核验兜底

Issue 是团队管理任务与缺陷的单元，接入 GitHub Projects，总是先于它的分支存在，Engine 从不创建 Issue。GitHub 只在 PR 目标是仓库默认分支时才解释 `Closes #N` 并自动关闭 Issue，所以我们把 develop 设为默认分支，让原生联动生效；Engine 不复制这套联动，只核验并兜底：Start 时 Issue 必须存在、开放并认领给发起人，Publish 时确保 PR 正文链接该 Issue，Finish 时确保它已关闭，Abandon 时保持开放并取消认领。

## Considered Options

- 完全依赖 GitHub 的自动联动：PR 一旦改投非默认分支它就静默失效，v1 的 PR 全进 develop 而 `Closes #N` 全部无效，正是这个坑。
