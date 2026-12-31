# Feature 与 Bugfix 以 squash 合入 develop，Release 与 Hotfix 以真 merge 合入 master

GitFlow 式双长活分支靠 back-merge 保持 develop 与 master 同步。我们决定：合入 develop 的 Feature 与 Bugfix 一律 squash（一个 PR 对应一个 commit，PR 标题即提交主题），合入 master 的 Release 与 Hotfix 一律用真正的 merge commit，禁止 squash 与 rebase。

## Considered Options

- 全部 squash：历史最干净，但分支被 squash 后两边失去共同祖先，后续合并只能从更早的分叉点做三方合并，凡是两边内容不同的行都会冲突。六组沙盒实验钉死了触发条件：release 被 squash 时，稳定期改过的行（develop 没有前进也冲突）、切出后 develop 又改过且 release 也碰过的行都会冲突，两边内容一致则干净；back-merge 被 squash 时，下一次 release 再碰稳定期改过的行就冲突，只改其他文件则干净；全程真 merge 则所有情形干净。v1 的 `finish` 用 `git branch -d` 删分支，在 squash 合并后也会直接报错。
- 全部 merge commit（经典 git-flow）：back-merge 同样干净，但 develop 的历史充满合并气泡，变更日志的质量取决于每一个提交的说明。
- rebase：与 squash 一样丢失祖先关系，还会重写提交哈希。

## Consequences

- develop 的 first-parent 历史是线性的，变更日志可以直接由 PR 标题生成。
- back-merge 本身必须是真 merge，所以 develop 的「仅 squash」规则要对 Releaser 设 bypass（ADR 0005）。
- 引擎的 `finish` 以「PR 已合并」这个 GitHub 侧结论作为删除分支的依据，用 `git branch -D`，不依赖 `-d` 的祖先判断。
