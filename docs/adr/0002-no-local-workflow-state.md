# 工作流状态全部从 GitHub 与 git 推导，Engine 不保存本地状态

v1 把 PR 与分支、Issue 的对应关系以及版本号存在本机的 `.git/config` 里，换一个 clone 就失效。我们决定 Engine 不保存任何流程状态：PR 用 `gh pr list --head` 现场查询，Issue 编号写进分支名，当前 Version 取 product 上最新的 Tag，Release 的唯一性看 product 上的开放 PR。

## Consequences

- 任何 clone、任何机器上，人和 AI Committer 看到同样的真相；命令重跑天然幂等，不需要本地进度日志。
- 代价是每条命令多几次 `gh` 调用，以及分支名一旦创建就不再改名。
