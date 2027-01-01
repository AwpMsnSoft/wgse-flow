# P2 真机冒烟报告

日期：2026-12-31。试验田：`AwpMsnSoft/wgse-flow-pilot`（公开仓库，组织 AwpMsnSoft 在 GitHub Free 计划下；规则集只对公开仓库可用）。执行者：MiracleSNeko——组织 owner、`Releaser` team（id 21373707）唯一成员。gh 2.108.0，网页授权 token（scopes 含 `repo`、`read:org`、`workflow`）。所有终端操作经本机代理（`HTTPS_PROXY=http://127.0.0.1:7890`）。

## 验证结果

| # | 验证项 | 结果 |
|---|---|---|
| 1 | `doctor` 全部非规则集检查（环境、远端、配置、默认分支、合并方式设置、标签、team 读取、模板） | ✅ 一次通过，jq 表达式零修改 |
| 2 | `doctor` 的 11 项规则集检查（bypass 列表、合并方式、状态检查名、`v*` 模式等） | ✅ 网页配置与设计一致时全绿 |
| 3 | Releaser 无批准 squash 合并进 develop（approvals 规则的 bypass） | ✅ 生效 |
| 4 | Issue 原生联动关闭（develop 是默认分支，`Closes #1`） | ✅ `CLOSED/COMPLETED` |
| 5 | 必需检查上下文与 job 名 `wgse-flow/check` 精确匹配 | ✅ job 名带 `/` 合法 |
| 6 | master 的 Restrict updates：Releaser 看到 "Merging is blocked / Cannot update this protected ref" 加 bypass 按钮 | ✅ |
| 7 | master 的仅 merge commit：合并框固定 Create a merge commit | ✅ |
| 8 | Releaser 直推 master、直推 develop、force-push develop、删 master | ✅ 全部被拒（core 规则对 Releaser 也生效） |
| 9 | Releaser 建/删 `v*` 标签（version-tags 的 Always bypass） | ✅ 生效 |
| 10 | 非 `v*` 前缀的标签不受任何规则集限制 | ✅（符合设计：规则只护 `v*`） |
| 11 | **bypass 能否豁免「合并方式」规则** | ❌ **不能**（见下） |
| 12 | 非 team Member 的反例：PR 4 对 awp9835 显示 Review required、合并按钮灰置（无 bypass 复选框） | ✅ |
| 13 | 非 team Member 创建 `v9.9.9-probe` 标签（网页 Release 流程） | ✅ 被拒（Restrict creations） |
| 14 | 修订后的 develop（允许 squash+merge）：back-merge PR 以 **Create a merge commit** 由 Releaser 合入 | ✅ `59f2214`，双亲 |
| 15 | **祖先校验**：develop 包含 `v1.0.0` 所指提交作为祖先（`finish` 第二段的判据） | ✅ `git merge-base --is-ancestor` 通过 |
| 16 | 非 team Member 对 master 探针 PR（合并按钮禁用） | ⏸ 跳过：探针 PR（#5）与 master 有冲突的版本被看到时未能区分原因，重建为无冲突版本后按指示未再复核；已关闭 PR 并删除分支。依据间接成立：PR 4 对 awp9835 只灰置按钮而无 bypass 勾选框（#12），Restrict updates 未见反证 |

## 关键发现：bypass 豁免不了合并方式（ADR 0005 修订）

back-merge PR（master → develop）无法以 merge commit 合入只许 squash 的 develop：

- 网页：勾选 "Merge without waiting for requirements to be met (bypass rules)" 后，按钮固定为 **"Bypass rules and merge (squash)"**，无下拉可选其它方式；
- API：Releaser 身份执行 `gh pr merge --merge --admin`，服务端拒绝：`Merge commits are not allowed on this repository`。

即：bypass 豁免评审与检查，**永远豁免不了合并方式**。ADR 0005 的「squash-only 单独成规则集 + Releaser bypass」方案作废，已按方案 A 修订（ADR 0005「修订」一节、架构 §3.3）：

- develop 允许 squash 与 merge commit，禁止 rebase；工作分支以 squash 落地是**约定**；
- `release finish` 第二段校验 develop 包含 Tag 所指提交作为祖先，误用 squash 的 back-merge 过不了这一关，补救是再开一个 back-merge PR 正确合并（可恢复）；
- 合并框里 rebase 必须保持禁用；`doctor` 新增 `rulesets.<branch>.methods` 检查（squash+merge 在、rebase 不在）。

## 踩坑与教训

1. **必需检查 + 无 bypass 的规则集 = 死锁**。占位 check 工作流初版有 YAML 语法错误（未加引号的标量里含 `": "`），检查永不出现，而修复工作流的提交也进不了 develop—— PR 门槛挡住了修门槛的提交。**教训：`check` 工作流必须先存在并通过，才能启用带必需检查的规则集**；`templates/rulesets/README.md` 与将来的 `init` 都按此顺序执行。
2. **规则集在网页上默认是 Disabled**。六条规则集建完若不逐个拨到 Active，`doctor` 只会说"没有生效的规则集"。已在 `doctor` 增加 `rulesets.<branch>.disabled` 检查，点名"存在但被禁用"的规则集。
3. **规则集支持 JSON 导入**。采用方不要再手填：引擎仓库 `templates/rulesets/` 提供 5 份可直接导入的模板（`enforcement: "active"`，team 数字 id 需替换，`init` 将自动替换）。
4. **squash 提交主题 = PR 标题 + ` (#PR号)`**。默认标题以 `(#Issue号)` 结尾时，develop 上的主题形如 `feat: xxx (#1) (#2)`；阶段 4 的变更日志生成要按此解析。
5. **规则集导入会自动补 rebase**。导入 JSON 里 `allowed_merge_methods` 写 `["squash","merge"]`，导入后变成 `["merge","squash","rebase"]`——导入不忠实，需要导入后核对（doctor 会抓到）。
6. **规则集 API 会把省略的合并方式"具体化"**。PUT/POST 的 pull_request 规则若不带 `allowed_merge_methods`，服务器补全为仓库启用的全部方式（含 rebase）。所以 develop 上每条 pull_request 规则都必须显式写 `["squash","merge"]`；`templates/rulesets/` 已全部显式化。

## 附带结论

- `gh pr update-branch` 首次发布于 gh **2.53.0**（2024-07-17，PR cli/cli#8953）；引擎的 `WF_GH_MIN_VERSION` 已从 2.40.0 抬到 2.53.0。
- 推送含 `.github/workflows/*` 的提交需要 gh token 的 `workflow` scope（已写入 README 前置条件）。
- Windows 环境的终端工具不走系统代理：gh/git/curl 需要 `HTTPS_PROXY` 指向本机代理，直连 github.com 会被间歇性掐断（另见 DNS 污染）。

## 未验证项

- 非 team Member 对 master 探针 PR 的复核（PR #5 已按指示关闭未合并）。其余全部机制均已验证，或按预期失败。
