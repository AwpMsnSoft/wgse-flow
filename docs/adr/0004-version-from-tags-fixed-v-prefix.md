# Version 取自 product 上最新的 Tag，Release 开始时即确定，Tag 前缀固定为 v

v1 把版本号存进每台机器各自的 git config，`release finish --auto` 会给 `release/2.0.0` 打上存量版本号的 tag。我们决定：当前 Version 就是 Product Branch 上最新的 Tag；Version 与 Release Name 在 Release 开始时一起确定，并构成分支名（`release/1.4.0_Ayaka`）；Release Name 必填、只含字母数字、在历史上不重复，出现在分支名和 GitHub Release 的标题里；Tag 只含 Version，前缀固定为 `v`，不做项目配置。预发布版本第一版不做。

## Consequences

- 没有存起来的版本号，也不需要 bump 命令。
- 分支名与前缀仍可按项目配置，唯独 Tag 的形状全项目统一。
