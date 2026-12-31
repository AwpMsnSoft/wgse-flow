# Release 只以 minor 或 major 起，patch 递增只留给 Hotfix

每个 Release Name 对应一条 Version Line（x.y 相同的一组 Version）。我们决定：Release 只能以 minor 或 major 起，Version 的 z 恒为 0 并带来一个新的 Release Name，`release start patch` 直接拒绝；patch 递增只由 Hotfix 产生，Hotfix 沿用最新 Release 的 Release Name，并且总是针对最新的 Version Line。仓库还没有 tag 时，第一次 Release 只接受显式的 `X.Y.0 <Name>`。

## Consequences

- Version 与 Release Name 一一对应到 x.y，变更日志可以按 Version Line 分组。
- 不能从 develop 切出一个只含若干修复的补丁版本；已发布版本需要的修复只能走 Hotfix。
- 不维护更早的 Version Line（没有 support 分支）。
