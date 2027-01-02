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

---

# 阶段 3 真机验证：`check` 作为必需状态检查

日期：2027-01-01。试验田同上。载体是试验田的 PR #8（分支 `feature/6-real-check-workflow`，Issue #6）：它用 `templates/workflows/wgse-flow.yml` 换掉占位的 `zz-min` 工作流。每发现一处问题就发一个引擎补丁版本，再在 PR 里重新固定 `WGSE_FLOW_REF`——这个 PR 因此成了「检查检查它自己的那份工作流」。

## 验证结果

| # | 验证项 | 结果 |
|---|---|---|
| 1 | v0.4.0 首次运行 | ❌ 4 秒失败：`wgse-flow: error: not inside a git repository`（退出码 3） |
| 2 | v0.4.1（工作流先检出 PR） | ❌ 6 秒失败：`gh api user` → `Resource not accessible by integration`（HTTP 403） |
| 3 | v0.4.2：通过路径 | ✅ 10 秒，5 条 `ok`（标题类型、分支名、目标分支、Issue 开放、正文链接），检查 SUCCESS，无注解、无评论 |
| 4 | v0.4.2：阻断路径——临时把 PR #8 的标题改成无类型标题（触发 `edited`） | ✅ 检查失败（退出码 1）；注解 `failure: title: title is not a Conventional Commits subject…`；`github-actions[bot]` 发出「Must fix」评论 |
| 5 | v0.4.2：标题改回 | ⚠️ 检查转绿，但旧评论留在已通过的 PR 上 |
| 6 | v0.4.3：通过且无待办时撤掉旧评论 | ✅ 评论数 1 → 0 |
| 7 | 必需检查 `wgse-flow/check` 由真工作流满足 | ✅ PR #8 `mergeable: MERGEABLE`（`BLOCKED` 只因需要 1 个批准，Releaser 可绕过） |
| 8 | 外部（fork）PR 只给提示、不阻断 | ✅ 见下「外部（fork）PR 验证」一节 |
| 9 | 引擎自身 CI（ubuntu / macOS / Windows） | ❌ 连红四次（见教训 5）→ `796aa9d` 三平台全绿 |
| 10 | v0.4.4：PR 评论超过一页时仍更新同一条评论、doctor 的标签跨页仍判 ok | ✅ 假 gh 的分页模拟覆盖（见教训 8）；真机上没有为此制造 100 条评论 |

## 踩坑与教训

1. **工作流必须先检出 PR，再检出引擎**。引擎从合并提交里读 `wgse-flow.conf`；单独检出的引擎不是一个可检查的仓库。v0.4.1 起模板多了一步「check out the pull request」，并且没有这一步时，在 Actions 下报错会直接点名它。
2. **`GITHUB_TOKEN` 没有「当前用户」**。它是安装令牌，`GET /user` 一律 403。引擎原先在每条命令前读登录人；v0.4.2 起只在以用户身份行动时才读（`wf_user_require`：`start` 认领 Issue、`abandon` 释放 Issue）。只读命令要的是仓库，不是用户。
3. **`pull-requests: write` 就够用**。安装令牌可以列出、发布、修改、删除 PR 评论（署名 `github-actions[bot]`）。`::error` / `::warning` 写在步骤的 stdout 上，成为检查运行上的注解；`%` 与换行要转义，否则标题或分支名会破坏命令格式。
4. **通过的检查要撤掉旧评论**，否则一个已经全绿的 PR 上一直挂着「Must fix」。
5. **本机全绿不等于 CI 全绿**。新增测试里有一条断言「不在 Actions 下就没有 CI 提示」，而 Actions 运行器天生带着 `GITHUB_ACTIONS=true`，引擎 CI 因此连红四次（`a2b5757`、`7676caa`、`b7623e9`、`0f68214`）。断言环境变量的测试要双向钉死（`env -u` 与显式置值各一次）；推送前用 `GITHUB_ACTIONS=true ./test/run.sh` 复跑一遍。这是第二次带着红 CI 推送（第一次是 `4e5780c`）。
6. **`gh pr checks --watch` 会在新运行登记前拿着上一次的结果直接退出**。等待某一次运行要用 `gh run watch <run-id>`。
7. `actions/checkout@v4` 仍指向已弃用的 Node 20（运行时有注解警告）。模板与引擎 CI 升到 v7，它要求 runner ≥ 2.327.1。
8. **`gh api --paginate --jq` 每页执行一次过滤式**。在一个有 232 条评论的真实 issue 上，`--jq 'length'` 输出的是 `100` `100` `32` 三行，而 `--slurp` 又不能与 `--jq` 搭配。原先定位评论的写法 `[…][0].id` 在多页时输出多行，评论超过 100 条的 PR 上会每次运行都重复发新评论。v0.4.4 起跨页取值一律「每行一条、取第一行」（`check` 定位评论、`doctor` 核对标签），假 gh 也按页切开数组（`FAKE_GH_PAGE_SIZE` 可调页大小）。这是复查代码时发现的，没有在真机上触发。
9. **fork PR 上的安装令牌强制只读**。`pull_request` 事件来自 fork 时，工作流声明的 `permissions: pull-requests: write` 提不了权：列出评论（读）成功，发评论被拒，引擎降级为一条 warning。fork PR 的提示通道就是注解，这正是 §5.9 预写的行为，真机坐实。

## 外部（fork）PR 验证

把试验田 fork 到 MiracleSNeko（`MiracleSNeko/wgse-flow-pilot`），从 fork 以不合规的分支名 `patch-1` 和无类型标题向 develop 提了 PR #9（探针，已关闭，fork 里的探针分支已删）：

- 两处违规都降级为 **hint**，`check pr` 以 0 退出，必需检查 SUCCESS——引擎不挡外部贡献者；
- `::warning` 注解 ×2 出现在检查运行上（标题、分支名）；
- 评论按设计跳过（见教训 9）；
- PR 的 `mergeStateStatus` 为 BLOCKED：外部 PR 同样要过 develop 的审批规则。门禁在 GitHub——符合 ADR 0009 与 0010。
- 探针分支基于尚未合并的 PR #8 的头提交，所以运行的正是真工作流（v0.4.4）；这与合并后 develop 上的行为一致。

## 未验证项

- 安装令牌查询 Releaser 成员资格（`GET /orgs/{org}/teams/{slug}/memberships/{user}`）得到什么。引擎对 403 降级为提示，但若 GitHub 答的是 404，就会被误读成「不是 Releaser」而阻断发布 PR。这要等阶段 4 在真实的 Release PR 上验证。

# 阶段 4 真机验证：Release 与 Hotfix 的两段式收尾

2027-01-02 完成：发布 v1.1.0 Yae 与热修复 v1.1.1 Yae 在试验田上各完整走通一次，路线图阶段 4 的完成标志满足。四个人工合并全部由 MiracleSNeko 在网页上以 **Create a merge commit** 完成（master 与 develop 上都勾了 bypass——GitHub 对这类 PR 显示 "Merging is blocked"，与 P2 的观察一致）。执行引擎为本机安装的 0.5.1；发布 PR 上的检查用的是发布分支 pin 的 v0.5.1。

## 动手之前的只读试跑（2027-01-02）

装上引擎 0.5.0 后，在试验田里先用 `--dry-run` 试跑新命令（预检与计划，不改任何东西）：

| 试跑 | 结果 | 说明 |
|---|---|---|
| `doctor` | 0 错误，1 警告（`files.skill`，阶段 5 才有） | git ≥ 2.38 的检查通过 |
| `release start minor <名> --dry-run` | ❌ exit 4：`only Releasers (members of AwpMsnSoft/Releaser) can run 'release start'` | 见发现 1 |
| `release finish --dry-run`、`hotfix finish --dry-run` | ❌ 同样 exit 4 | 同一个原因，没走到后面的逻辑 |

**发现 1：团队的 slug 是小写的，配置里写的却是显示名。** 试验田的 `wgse-flow.conf` 写着 `releaser.team = AwpMsnSoft/Releaser`（团队显示名），GitHub 上真实的 slug 是 `releaser`。`doctor` 一直报 ok，因为它用 `GET /orgs/{org}/teams/{slug}` 解析团队，这个端点不区分大小写（传显示名也返回 `slug: releaser, name: Releaser`）；`wf_is_releaser` 却把 `user/teams[].slug` 与配置做精确比较，结果四个 Release / Hotfix 命令在真实 GitHub 上全部以 exit 4 拒绝。测试替身里的 slug 与配置一字不差，所以 100 项测试全绿也没暴露。修复：两侧各转小写再比较（jq 的 `ascii_downcase`，gh 内置的 gojq 支持，已对真实 API 验证），并补一条用显示名配置的回归测试。

修复后同样三条命令的 `--dry-run` 都过了 Releaser 校验：`release start minor <名>` 以 0 退出（计划从 develop 建立 `release/1.1.0_<名>`，Version 1.1.0）；`release finish` 与 `hotfix finish` 以 3 退出——「没有已合并、等待收尾的发布」，对真实数据的判断是对的（v1.0.0 的 PR 已合并、Tag 已在 develop、分支已删）。试跑之后试验田没有任何变化。

## 真实发布的第一步（2027-01-02）

`release start minor Yae` 与 `release publish` 在试验田上一次通过：`release/1.1.0_Yae` 从 develop 建立，开出 PR #10（`release: 1.1.0 Yae`，master ← release/1.1.0_Yae，label `release`，正文没有 Closes——发布没有 Issue）。

**发现 2：`check` 在 CI 里把真正的 Releaser 挡在了发布 PR 之外。** PR #10 的 `wgse-flow/check` 8 秒就失败：`releaser: MiracleSNeko is not a member of the Releaser team AwpMsnSoft/Releaser`——作者当然是 Releaser。阶段 3 留下的悬案就此有了答案，而且是最坏的那一种：`GITHUB_TOKEN` 是安装令牌，读不了组织的团队，GitHub 对 `GET /orgs/{org}/teams/{slug}/memberships/{user}` 回答的是 **404 Not Found**（不是设想中的 403），而「用户确实不是成员」也表现为 404——两种 404 无法区分，就被误读成了前者。用用户自己的 OAuth 令牌查同一个端点，显示名与小写 slug 都返回 `active`，端点本身没有大小写问题。

修复：先读团队本身（`GET /orgs/{org}/teams/{slug}`）——令牌看不见它，就降级为提示（真正的门禁在 master 的规则集上：只有 Releaser 团队可以更新 master，由 GitHub 服务端执行）；看得见团队，404 才意味着「不是成员」。假 gh 加了 `FAKE_GH_NO_TEAM_READ=1` 来建模这种令牌，配一条回归测试（变异验证过：去掉团队探测，测试立刻变红）。引擎升到 0.5.1。

## 验证结果

发布（Release 1.1.0 Yae）与热修复（Hotfix 1.1.1 Yae）的完整流程；「❌→✅」表示首跑失败、修复后通过：

| # | 验证项 | 结果 |
|---|---|---|
| 1 | `release start minor Yae` | ✅ 一次通过：`release/1.1.0_Yae` 从 develop 建立，Version 与 Release Name 写进分支名 |
| 2 | `release publish` | ✅ PR #10：`release: 1.1.0 Yae`，label `release`，正文无 Closes（发布没有 Issue） |
| 3 | 发布 PR 的 `check` | ❌→✅ 首跑 8 秒失败（发现 2），0.5.1 修复后通过：title/branch/target 三条 ok，Releaser 降级为提示并附真实错误（404） |
| 4 | 人工合并发布 PR（bypass + merge commit） | ✅ `ee580d3`，真 merge |
| 5 | `release finish` 第一段 | ✅ 一次通过，exit 5：附注 Tag `v1.1.0`（主题 `v1.1.0 Yae`）经标签规则集的 Releaser bypass 推送；草稿 Release「v1.1.0 Yae」，变更日志把 merge 落地的 PR #8 按其标题列入 Features、把升 pin 的提交列入 Other changes、略过 v1.0.0 的 back-merge，带 compare 链接；开出 back-merge PR #11 后切回发布分支 |
| 6 | back-merge PR #11 的 `check`（豁免路径在真机上首验） | ✅ 只查标题，6 秒通过 |
| 7 | 人工合并 back-merge PR #11（bypass + merge commit） | ✅ `f5abdd2` |
| 8 | `release finish` 第二段 | ✅ 一次通过，exit 0：校验 develop 包含 v1.1.0，删除分支（本地 + 远端），停在 develop |
| 9 | 建试验 Issue #12，`hotfix start 12` | ✅ 一次通过：分支从恰好是 v1.1.0 所在的 master 建立，Issue 认领给 MiracleSNeko |
| 10 | `hotfix publish` | ✅ PR #13：默认标题 `fix: file.txt does not list the current Version (#12)`，label `bug`，正文 `Closes #12`；`check` 六条规则全真跑（title、branch、target、Issue 开放、正文链接 Issue、Releaser 降级），12 秒通过 |
| 11 | 人工合并热修复 PR #13 | ✅ `fe40582` |
| 12 | `hotfix finish` 第一段 | ✅ 一次通过，exit 5：Tag `v1.1.1`（主题 `v1.1.1 Yae`——Version 为 1.1 版线的下一 patch，Release Name 从 master 的合并历史读回）；草稿 Release「v1.1.1 Yae」（`### Bug Fixes` + compare `v1.1.0...v1.1.1`）；back-merge PR #14 |
| 13 | back-merge PR #14 的 `check` | ✅ |
| 14 | 人工合并 back-merge PR #14 | ✅ `b1334ae` |
| 15 | `hotfix finish` 第二段 | ✅ 一次通过，exit 0：校验 develop 包含 v1.1.1，删除分支（本地 + 远端），**关闭 Issue #12**——`Closes` 合入的是 master 而非默认分支，GitHub 不会自动关单，由引擎以用户身份关闭并附 PR 链接 |

附带结论：草稿 Release 的 `target_commitish` 显示 develop（默认分支）属正常，发布后挂在 Tag 所指提交上；发布分支上可以用普通提交做收尾期的修正（本次是升 pin），它会进变更日志的 Other changes。

同一轮里 CI 红过两次，都是测试代码只在 Windows 上跑过的缘故：

- `94845c2`（ubuntu 与 macOS 失败）：一个测试在站在 work clone 里的时候又调了一次建仓夹具，夹具开头的 `rm -rf` 把 shell 当前所在的目录删了。Windows 对被删的当前目录宽容，Linux 与 macOS 的 `getcwd()` 直接失败。夹具现在先离开要删的目录。
- `c1b5db1`（仅 macOS 失败）：新写的回归测试用了 GNU 的 `sed -i 's#…#'`，BSD 的 sed 把脚本当成了备份后缀。改为写新文件再 `mv`。

`ddbd5f0` 起三平台全绿（100 项），标签 v0.5.0 打在这个提交上；发现 2 的修复 `cb9ae8c` 同样三平台全绿（101 项），标签 v0.5.1。

## 教训

- **写完就去真机上只读地跑一遍。** `--dry-run` 走完所有预检、不动任何东西，却在第一次运行时就暴露了一个会让整个阶段寸步难行的缺陷。
- **替身要照真实数据的形状造，大小写也算。** 团队名可以带大写，slug 永远是小写：真实 slug 与配置不同名是常态，不是个例。
- **夹具不要删 shell 正站在里面的目录；测试里不要用 `sed -i`。** 这台 Windows 开发机发现不了，本机也没有 WSL 或容器可用，只有 CI 能判。
- **安装令牌的能力边界要在真机上问一次。** 「读不了就降级」是设计好的姿态，但「读不了」长什么样（404 还是 403）只有真机会回答；两阶段修复都源于把 GitHub 的回答想当然。
- **拒绝路径不必在真机上演练。** squash 落地、squash 的 back-merge、冲突的 back-merge 都由集成测试覆盖；真机上走的是正路，故意合错只会污染试验田。

## 未验证项

- 拒绝路径（非 merge commit 落地、被 squash 的 back-merge、冲突的 back-merge）未在真机上演练——集成测试已覆盖，演练需要故意合错。
- 「minor cosmetic」：`check` 的分支规则对发布分支显示 `(issue #none)`，改成显示 Version 与 Release Name 更友好，留给下一版。
