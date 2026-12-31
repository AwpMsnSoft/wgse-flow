# 合并与规则执行都留在 GitHub，Engine 不合并、也不复制评审规则

我们决定：合并动作只发生在 GitHub 页面上，由人在规则集的约束下完成，Engine 没有合并命令。合并方式由规则集按目标分支限定（develop 只许 squash，master 只许 merge commit），评审数量与必需检查也由 GitHub 定义；Engine 只读取 PR 的合并状态，另提供只读的 `check` 给 CI，校验分支命名、PR 标题、Issue 关联等工作流约定。

## Considered Options

- Engine 提供 `land` 代为合并：能保证方式正确并防竞态，但合并会绕开「只在 GitHub 上操作」的要求，AI 也多了一条无需人参与的合并路径。

## Consequences

- back-merge 也走 PR：`release finish` 与 `hotfix finish` 先开出 back-merge 的 PR 并停下，由 Releaser 在 GitHub 上以 merge commit 合并，再跑一次同一条命令完成清理。为此 develop 的规则拆开：核心保护不设 bypass，「所需批准数」与「仅 squash」各自单独成规则集，并对 Releaser 设 bypass。
- AI Committer 在任何模式下都不合并；宽松模式指的是 Engine 的全部命令。
