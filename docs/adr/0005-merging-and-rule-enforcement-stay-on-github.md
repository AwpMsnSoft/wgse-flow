# 合并与规则执行都留在 GitHub，Engine 不合并、也不复制评审规则

我们决定：合并动作只发生在 GitHub 页面上，由人在规则集的约束下完成，Engine 没有合并命令。合并方式由规则集按目标分支限定（develop 只许 squash，master 只许 merge commit），评审数量与必需检查也由 GitHub 定义；Engine 只读取 PR 的合并状态，另提供只读的 `check` 给 CI，校验分支命名、PR 标题、Issue 关联等工作流约定。

## Considered Options

- Engine 提供 `land` 代为合并：能保证方式正确并防竞态，但合并会绕开「只在 GitHub 上操作」的要求，AI 也多了一条无需人参与的合并路径。

## Consequences

- back-merge 也走 PR：`release finish` 与 `hotfix finish` 先开出 back-merge 的 PR 并停下，由 Releaser 在 GitHub 上以 merge commit 合并，再跑一次同一条命令完成清理。为此 develop 的规则拆开：核心保护不设 bypass，「所需批准数」与「仅 squash」各自单独成规则集，并对 Releaser 设 bypass。
- AI Committer 在任何模式下都不合并；宽松模式指的是 Engine 的全部命令。

## 修订（2026-12-31，来自 P2 真机冒烟）

真机冒烟推翻了 bypass 对合并方式的效力：**GitHub 不允许 bypass 挑战「允许的合并方式」规则**。在试验田上，网页的 bypass 按钮固定为规则允许的方法（"Bypass rules and merge (squash)"，无下拉），以 Releaser 身份执行 `gh pr merge --merge --admin` 也被服务端拒绝（"Merge commits are not allowed on this repository"）。bypass 能豁免评审与检查，永远豁免不了合并方式。

据此修订（替代上面第一条的后半句）：

- develop 的规则改为允许 squash 与 merge commit，禁止 rebase。用哪种是约定：工作分支以 squash 落地，back-merge 以 merge commit 落地；`release finish` 会校验 develop 包含 Tag 所指的提交作为祖先，合错了（比如误用 squash）就拒绝收尾——补救办法是再开一个 back-merge PR 正确合并，可恢复。
- 「仅 squash」单独成规则集的做法废除；合并方式规则并入 develop-core。develop-approvals 及其 Releaser bypass 保留（已验证：Releaser 可以在零批准的情况下合并 develop 上的 PR）。规则集 API 会把省略的合并方式补全为仓库启用的全部方式（含 rebase），所以 develop 上每条 pull_request 规则都必须显式写出 squash 与 merge。
- back-merge 仍由人在 GitHub 网页上用合并框里的 **Create a merge commit** 合并，Engine 依旧没有合并命令。
