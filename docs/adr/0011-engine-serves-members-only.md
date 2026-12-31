# Engine 只服务有写权限的 Member：不支持 fork 与 upstream

第三轮的机械默认曾让引擎支持「上游仓库 + 自己的 fork」两个远端。第四轮定下「经引擎的 Work Branch 必须从 Issue 起分支、外部贡献不经引擎」之后，这条路径失去了用户：外部贡献者不走引擎，有写权限的 Member 直接在主仓库工作。我们决定引擎只面对一个远端（默认 `origin`，即宿主仓库），不做 fork 与 `upstream` 的处理。

## Considered Options

- 保留 fork 支持：为一条没有调用方的路径维护两套远端语义。

## Consequences

- 想用引擎又执意用 fork 的 Member，请回到主仓库工作；`doctor` 会在 `origin` 不是配置仓库时报错。
- 与第三轮的机械默认「引擎支持 fork」相抵触，以本决定为准。
