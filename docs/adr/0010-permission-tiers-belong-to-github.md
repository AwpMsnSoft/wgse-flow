# 权限分层交给 GitHub：Engine 只认 Releaser，不做自己的权限模型

团队里的权限分两层：有写权限的 Member 可以合并进入 develop 的 PR；属于指定 GitHub team 的 Releaser 才能把改动送上 master、创建版本 Tag、执行 Release 与 Hotfix。我们决定这两层完全由 GitHub 的规则集表达——master 上的 Restrict updates 与 `v*` Tag 上的 Restrict creations，都以该 team 为 bypass——Engine 只在 Release 与 Hotfix 的命令前核对 team 成员资格，不维护名单，也不定义角色。

## Consequences

- 今天项目上的两个人都是 Releaser。将来出现只合并、不发版的成员，只需给他写权限而不拉进 team，GitHub 设置与 Engine 都不用改。
- Engine 的其余命令不检查角色：推送本身已经要求写权限。
- 仓库必须在组织名下。个人仓库没有 team，规则集里的 team bypass 无从配置。
