# 外部贡献是普通 PR：不经 Engine、可以没有 Issue、约定只提示不阻断

采用这套工作流的项目以 fork PR 的外部贡献者为主。我们决定：Issue 是团队的任务与缺陷管理单元，总是先于分支存在，Engine 从不创建 Issue；凡经 Engine 起分支的 Feature、Bugfix、Hotfix 都必须从一个已有的开放 Issue 出发。没有写权限的贡献者不走 Engine，直接向 develop 提 PR，可以没有 Issue；`check` 对主仓库里的分支是必需检查，对 fork PR 只提示不阻断，修正留给合并的人在合并时处理。

## Considered Options

- 让 Engine 支持无 Issue 的 `feature start --slug`，供外部贡献者及其 AI agent 使用：它与「经 Engine 的 Feature 必须有 Issue」相抵触，只为一条模型已经划给普通 PR 的路径多养一套命名、检查与测试，没有必要。
- 对 fork PR 也强制 `check`：每个来加一个 pest 语法文件的人都得先学会改分支名和标题，而合并本来只由 Releaser 做。

## Consequences

- 对 fork PR 硬性成立的只有 GitHub 原生保证的三件事：只能合入 develop、只能 squash、只能由有写权限的人合并。
- 项目里的 skill 要告诉没有写权限的 AI agent：不要用 Engine，按普通 PR 的约定提交。
- CI 里只有 `check` 一个工作流，不需要机器人令牌代劳指派与关闭 Issue。
