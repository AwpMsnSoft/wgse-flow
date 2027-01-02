# wgse-flow 架构设计

状态：已评审通过（2026-12-31）。评审时对 PR 标题的类型做了一处修订，见 2.3；评审记录见第 12 节。术语以仓库根目录的 `GLOSSARY.md` 为准；难以回头的决策及其取舍记录在 `docs/adr/`，本文引用它们，不再重述理由。

## 1. 目标与范围

`wgse-flow` 是 git 的一个子命令，把 GitFlow 式的分支工作流落到 GitHub 的 Pull Request 上。它有两类调用方：团队成员，和代表他们工作的 AI Committer。采用它的第一个项目是一个跨平台的视觉小说引擎，贡献者以 fork PR 的外部人员为主；团队目前两人，工具仓库与项目仓库都在同一个组织名下。

设计追求四件事。规则只实现一次：引擎是唯一执行生命周期转换的组件，人调用它，AI 也只是调用它（ADR 0003）。引擎不保存状态：Issue 编号写在分支名里，PR、合并状态与当前版本全部从 git 和 GitHub 现场推导，任何一个 clone 看到的都一样（ADR 0002）。合并与规则执行留在 GitHub：引擎没有合并命令，不复制评审规则，合并方式由规则集强制（ADR 0005）。对调用方可预期：每条命令先预检后执行，执行步骤幂等，非交互模式下不弹任何提示。

下面这些事明确不做。引擎不合并 PR，不创建 Issue，不提供项目钩子（清单文件里的版本号由项目自己的 CI 门限去核对），不维护 support 分支与更早的 Version Line，不支持预发布版本，不管理外部贡献的生命周期，不维护 CHANGELOG 文件。

## 2. 领域模型

### 2.1 分支与分支种

Product Branch 是仓库的主分支 `master`，不另行创建；Develop Branch 是 `develop`，同时是 GitHub 上的默认分支。四种 Work Kind 的差别只在四件事上：从哪里切出、合回哪里、分支怎么命名、以什么方式落地。

| Work Kind | Base Branch | Target Branch | 分支名 | Issue | 谁可以执行 | 落地方式 | PR 标题的类型 |
|---|---|---|---|---|---|---|---|
| Feature | develop | develop | `feature/<N>-<slug>` | 必需 | Member | squash | 标准类型中除 `fix`、`release` 外的全部，默认 `feat`（见 2.3） |
| Bugfix | develop，或处于稳定期的 Release Branch | 同 Base Branch | `bugfix/<N>-<slug>` | 必需 | Member | squash | `fix`、`revert` |
| Hotfix | master | master | `hotfix/<N>-<slug>` | 必需 | Releaser | merge commit | `fix`、`revert` |
| Release | develop | master | `release/<X.Y.0>_<Name>` | 无 | Releaser | merge commit | `release` |

稳定期的修复不是新的分支种，而是 Base Branch 为 Release Branch 的 Bugfix：从它切出，合回它，squash 落地，Issue 在合入时即关闭。

外部贡献不在这张表里。没有写权限的贡献者不经过引擎，直接向 develop 提 PR，可以没有 Issue，其约定由 `check` 提示而不阻断（ADR 0009）。

### 2.2 版本

每个 Release Name 标识一条 Version Line，即 x 与 y 相同的一组 Version（ADR 0004、ADR 0008）。当前 Version 是 master 上最新的 Tag，Tag 名固定为 `v` 加 Version，没有任何地方存着版本号。Release 只以 minor 或 major 起，开出的 Version 的 z 恒为 0，并带来一个新的 Release Name；`release start patch` 被直接拒绝。patch 递增只由 Hotfix 产生：Hotfix 总是从 master 的头部切出、针对最新的 Version Line，沿用那条线的 Release Name，所以 `v1.4.1 Ayaka` 是 `v1.4.0 Ayaka` 的热修复。仓库还没有任何 Tag 时，第一次 Release 只接受显式的 `X.Y.0 <Name>`。

Release Name 只允许字母和数字、以字母开头，在项目历史上不重复。已有的名字从 master 上的合并提交标题（`release/<X.Y.0>_<Name>`）推导，不需要任何记录。它出现在分支名、Tag 的说明和 GitHub Release 的标题里，但不进入 Tag 名。

### 2.3 分支名、标题与正文

Issue 起分支的三种 Work Kind 用「前缀 + Issue 编号 + `-` + slug」命名。slug 由 Issue 标题里的 ASCII 字母与数字得到：转小写，其余字符一律视作分隔符，不截断；标题里一个 ASCII 字母数字都没有时，必须用 `--slug` 显式给出。分支名一经创建不再改变，Issue 改标题不会触发重命名。

PR 标题遵循 Conventional Commits：标准的类型前缀、可选的作用域、冒号与空格、描述。类型按下面的表分配给各个分支种（ADR 0012）。

| 类型 | 分支种 | 含义 |
|---|---|---|
| `feat` | Feature | 新能力 |
| `docs` | Feature | 只改文档 |
| `style` | Feature | 不影响代码含义的格式调整 |
| `refactor` | Feature | 既不修缺陷也不加功能的改动 |
| `perf` | Feature | 性能改进 |
| `test` | Feature | 只改测试 |
| `build` | Feature | 构建系统或外部依赖 |
| `ci` | Feature | 持续集成配置 |
| `chore` | Feature | 其他杂务 |
| `revert` | Feature、Bugfix、Hotfix | 撤销一次已合入的改动；修复紧急缺陷时需要第一时间回退 |
| `fix` | Bugfix、Hotfix | 修复缺陷 |
| `release` | Release | 一次发布；back-merge 的 PR 也用它 |

没有提供标题时，引擎用「该分支种的默认类型 + 冒号 + 空格 + Issue 标题 + ` (#编号)`」作默认值，Feature 的默认类型是 `feat`，Bugfix 与 Hotfix 是 `fix`；Release 的默认标题是 `release: <X.Y.0> <Name>`。标题语言不限。因为 Feature 与 Bugfix 以 squash 落地，PR 标题就是 develop 上的提交主题，也是变更日志的来源；Hotfix 的提交会原样进入 master 的历史，所以 Hotfix 分支上的每一个提交说明都得合规。

PR 与 Issue 模板由项目放在 `.github/` 下。PR 正文由调用方负责：非交互模式下用 `--body-file` 传入；交互模式下引擎用 git 的编辑器打开一个临时文件，预填其中的 PR 模板。Issue 起分支的 Work Branch，其 PR 正文末尾必须有 `Closes #<编号>`，缺了引擎补一行。

### 2.4 生命周期

一条 Work Branch 在任意时刻处于且只处于一个阶段，全部可以从现场推导出来，不需要引擎记录。

| 阶段 | 判定 | 下一步 |
|---|---|---|
| 未开始 | 不存在 | `start` |
| 已开始 | 分支只在本地，或已推送但没有 PR | `publish` |
| 评审中 | 有开放的 PR，草稿也算 | 等人在 GitHub 上合并 |
| 已落地待收尾 | PR 已合并 | `finish` |
| 已交付 | 已落地且已收尾 | 无 |
| 已放弃 | PR 被关闭且未合并，分支已删除 | 无 |

Work Branch 只有两个终态，Shipped 与 Abandoned；`finish` 与 `abandon` 是通向它们的两个一等命令。

Issue 与它的 Work Branch 同生同灭，这套约定叫 Issue Alignment：Start 时把 Issue 认领给发起人，Publish 时 PR 链接到它，Finish 时它必须已经关闭，Abandon 时它保持开放并释放认领。develop 是默认分支，GitHub 的原生联动在此生效，引擎只核验并兜底（ADR 0007）。

## 3. 角色、权限与 GitHub 侧配置

### 3.1 三个角色

Contributor 是提交改动的任何人。其中对仓库有写权限的叫 Member，可以使用引擎，可以合并进入 develop 的 PR。Member 里属于组织指定 GitHub team 的叫 Releaser，只有 Releaser 能把改动送上 master、创建版本 Tag、执行 Release 与 Hotfix。没有写权限的 Contributor 走外部贡献那条路。

权限分层完全由 GitHub 提供，引擎不设计自己的权限模型（ADR 0010）。今天项目上的两个人都是 Releaser；将来如果出现只合并、不发版的成员，给他写权限但不拉进那个 team 即可，GitHub 的设置和引擎的检查都不需要改。

### 3.2 引擎执行的检查

引擎改状态的命令里，Release 与 Hotfix 的全部命令（start、publish、finish、abandon）要求当前 `gh` 登录的用户属于项目配置里指定的 team；只读的 `check` 还会核对 Release 与 Hotfix 的 PR 作者是否属于同一个 team（见 5.9）。其余命令不检查角色，因为推送本身已经要求写权限。

合并发生在 GitHub 页面上，由人完成。AI Committer 在任何模式下都不合并；严格模式是 `--agent` 调用的默认，越界命令由引擎直接拒绝（ADR 0006）。

### 3.3 GitHub 侧的配置

引擎不替人改仓库设置。下面这份清单由管理员在 GitHub 上手工完成，`doctor` 负责核对并指出差异：把默认分支设为 `develop`；建立 Releaser 的 GitHub team 并给它仓库写权限；在 `.github/` 下放置 PR 与 Issue 模板；按下面的表格配置仓库设置与规则集。

仓库设置里把 merge commit、squash、rebase 三种合并方式全部开启。这是规则集的一个已知坑：规则集只能在仓库已开启的方式里做限制，在仓库层面关掉某种方式，规则集的限制反而会失效——所以不在仓库层面关闭 rebase，限制交给规则集（这是第二轮 Q3 的裁定）。

| 规则集 | 目标 | 规则 | bypass |
|---|---|---|---|
| `develop-core` | develop | 要求 PR；要求状态检查 `wgse-flow/check`；合并方式限 squash 与 merge（禁 rebase）；禁止 force-push；禁止删除 | 无 |
| `develop-approvals` | develop | 要求 PR，以及 N 个批准；合并方式同样显式限 squash 与 merge | Releaser team，仅限 PR |
| `master-core` | master | 要求 PR，合并方式仅 merge commit；要求状态检查；禁止 force-push；禁止删除 | 无 |
| `master-releasers-only` | master | Restrict updates | Releaser team，仅限 PR |
| `version-tags` | 名为 `v*` 的 Tag | Restrict creations、Restrict updates、Restrict deletions | Releaser team，Always |

规则为什么这样拆：bypass 按规则集整体生效，想让 Releaser 越过某条规则，那条规则就得单独成集。「仅限 PR」是 bypass 的一种模式，处于其中的成员仍必须通过 PR 改动分支，只是可以越过该规则集里的规则——develop-approvals 需要它，Releaser 合并 back-merge 时不必再等一个批准（已验证）。

一个来自真机冒烟的重要事实（ADR 0005 修订）：**bypass 豁免不了「合并方式」规则**。网页的 bypass 按钮固定为规则允许的方法，API 同样拒绝其它方法。所以 develop 不设「仅 squash」：squash 用于工作分支是约定，由 `doctor` 与 `release finish` 的祖先校验兜底；back-merge 由人在网页合并框里选 **Create a merge commit**。master 的「仅 merge commit」没有 bypass，对 Releaser 也生效（均已验证）。

`master-releasers-only` 与 `version-tags` 是两层权限的来源：不在那个 team 里的 Member 即使有写权限，也动不了 master、建不了版本 Tag。规则集模板放在引擎仓库的 `templates/rulesets/` 下，采用方直接导入，team 的数字 id 需替换（`init` 会自动替换，并把替换好的文件写进项目的 `.github/wgse-flow/rulesets/`）。规则集只对组织名下的仓库可用：公共仓库在 GitHub Free 的组织下就有，私有仓库需要 Team 或 Enterprise 计划。

## 4. 引擎的结构

### 4.1 形态与约束

引擎是纯 Bash，一个入口加一组被 source 的模块。`git-wgse-flow` 负责解析全局选项并分发；`lib/core.sh` 放配置读取、日志、预检与步骤的骨架、git 与 gh 的封装、版本与命名的纯函数；`lib/cmd-*.sh` 每组命令一个文件；`templates/` 放配置文件、工作流和 SKILL.md 的模板。

几条硬约束。配置文件是数据不是代码，只按 `key=value` 解析，绝不 `source`，仓库里的配置不能变成任意命令的执行入口。保持 bash 3.2 兼容，macOS 自带的就是它，外部贡献者不必先装新版 bash。不依赖 jq，结构化输出一律用 `gh --json` 配合 `--jq`。命令行消息、文档与 skill 都用英文。

### 4.2 每条命令的骨架

每条命令都分三段。预检是只读的，把所有前提查完才允许做第一个改动：环境可用、工作区干净、在预期的分支上、GitHub 上的状态满足条件、权限满足。`--dry-run` 止步于预检，并打印接下来要做的每一步。执行段的每一步都是「确保某件事成立」，先看现场再做，已经成立的直接跳过。于是任何一步失败，重跑同一条命令就从失败的地方继续，不需要进度日志（ADR 0002）。

### 4.3 状态从哪里推导

| 要知道的事 | 怎么得到 |
|---|---|
| 一条分支的 PR | `gh pr list --head <分支> --state all --json number,state,isDraft,baseRefName` |
| 一条分支的 Issue | 分支名里的编号，再 `gh issue view <N> --json state,assignees,title` |
| 当前 Version | master 上名为 `v*` 的 Tag 里语义版本最大的一个，比较在 Bash 里自己实现 |
| 一条 Version Line 的 Release Name | 对应 Release 的合并提交标题，或 GitHub Release 的标题 |
| 有没有进行中的 Release 或 Hotfix | 远端带对应前缀的分支，以及开向 master 的 PR |
| 当前用户是不是 Releaser | `gh api user/teams` 里有没有配置指定的 team |
| 仓库与远端 | 唯一的远端 `origin`，`gh repo view --json nameWithOwner,defaultBranchRef` |

引擎只面对一个远端 `origin`，即宿主仓库；它的调用方都是有写权限的 Member。fork 与 `upstream` 的处理被收缩掉了（ADR 0011）。

## 5. 命令面

### 5.1 全局约定

`<kind>` 指 `feature`、`bugfix`、`hotfix`、`release` 之一。git 自己会拦截 `git wgse-flow --help` 并转去查手册页，所以帮助用 `-h` 或 `help` 子命令。

| 全局选项 | 含义 |
|---|---|
| `--agent` | 声明调用方是 AI Committer。隐含 `--yes`，永不弹编辑器；默认严格模式 |
| `--mode strict`、`--mode permissive` | `--agent` 下的边界，默认 strict |
| `--yes` | 非交互：不提问；缺必要输入时报用法错误 |
| `--dry-run` | 只跑预检并打印计划，不做任何改动 |
| `--json` | 标准输出只打印一个 JSON 对象，人类可读的进度全部走标准错误 |
| `--version`、`--help` | 版本与帮助 |

JSON 对象固定有 `ok`、`command`、`next` 三个键，`next` 是建议的下一步；命令专属的键按需出现，如 `branch`、`kind`、`issue`、`pr`、`url`、`version`、`tag`。

| 退出码 | 含义 |
|---|---|
| 0 | 成功 |
| 1 | 一般失败 |
| 2 | 用法错误：缺少必要的参数或输入 |
| 3 | 预检未通过：环境或状态不满足，没有做任何改动 |
| 4 | 权限拒绝：不是 Releaser，或严格模式下越界 |
| 5 | 等待 GitHub 上的动作（PR 尚未合并、back-merge 待合并）；此前完成的步骤保持不变，重跑同一命令从现场继续 |
| 6 | 外部命令失败，可能已有部分步骤完成；重跑同一条命令即续跑 |

### 5.2 命令一览

| 命令 | 作用 | 严格模式下的 AI |
|---|---|---|
| `init` | 在项目里生成配置文件、`check` 工作流与 skill，并打印 GitHub 侧的手工清单 | 可用 |
| `doctor` | 核对环境、远端、GitHub 设置与生成物 | 可用 |
| `<kind> start` | 从 Issue 或一次 Release 起分支并认领 | `feature`、`bugfix` 可用 |
| `<kind> publish` | 推送分支并开出 PR，幂等 | `feature`、`bugfix` 可用 |
| `<kind> finish` | 落地之后的收尾 | 禁止 |
| `<kind> abandon` | 关闭 PR、删除分支、释放认领 | 仅在带 `--reason` 时可用 |
| `<kind> track`、`<kind> list` | 接手远端分支；列出该种的分支 | 可用 |
| `status` | 当前分支处于哪个阶段、下一步做什么 | 可用 |
| `sync` | 用 Base Branch 更新当前分支，不 force-push | 可用 |
| `check` | 只读校验，供 CI 与人使用 | 可用 |

宽松模式下除权限限制外，全部命令可用。

### 5.3 `start`

`feature`、`bugfix`、`hotfix` 的形式是 `<kind> start [<Issue 编号>] [--slug <slug>]`；`bugfix` 另有 `--base <Release Branch>` 用于稳定期修复。`release` 的形式是 `start <minor|major|X.Y.0> <Name>`。

预检：在仓库内且有配置；工作区干净；引擎版本满足 `engine.min_version`；Base Branch 在远端存在且本地已同步；Issue 存在、开放、属于本仓库、未被别人认领（已有开放的 PR 或远端分支以「前缀 + 编号 + 连字符」开头即视为被占用）；目标分支名不冲突；`hotfix` 与 `release` 要求 Releaser；`release` 另要求没有进行中的 Release，且 Version 与 Release Name 合法——显式给出的 `X.Y.0` 必须恰好等于最新 Tag 的 minor 加一或 major 加一，首次发布除外。

步骤：`git fetch`；从 `origin/<Base Branch>` 切出新分支；认领 Issue（`gh issue edit <N> --add-assignee @me`，已指派给自己则跳过）。

Issue 编号缺省时，交互式列出未认领的开放 Issue 供选择；非交互模式下必须给出。

### 5.4 `publish`

形式：`<kind> publish [--title <标题>] [--body-file <文件>] [--draft]`。

预检：在目标 Work Branch 上；工作区干净；分支至少领先 Base Branch 一个提交；没有以同一分支为 head 的其他开放 PR；`release` 与 `hotfix` 要求 Releaser，且没有开向 master 的同种 PR。

步骤：推送并设上游；没有 PR 就创建，标题按 2.3 的规则取默认或调用方给的，正文按 2.3 的来源取得，`--draft` 生效；已有 PR 就再推一次，并在「是草稿但这次没带 `--draft`」时转为 ready；Issue 起分支的，确保正文含 `Closes #N`；按配置尽力打标签，无权限或标签不存在就跳过并提示。

### 5.5 `finish`（Feature 与 Bugfix）

预检：工作区干净；PR 存在，否则属预检未通过（退出码 3，先 `publish`）；PR 已合并，否则退出码 5 并打印 PR 链接。

步骤：取回远端；切到 Target Branch 并快进；用 `git branch -D` 删除本地分支（「已合并」的结论来自 GitHub，squash 之后 `-d` 一定会拒绝）；远端分支还在就删除；确保 Issue 已关闭，GitHub 没关就由引擎关闭并附上 PR 链接。

### 5.6 Release 与 Hotfix 的两段式收尾

`release finish` 与 `hotfix finish` 都只由 Releaser 执行，分两段，由现场状态判断当前在哪一段。

第一段的前置：Release（或 Hotfix）的 PR 已在 GitHub 上合并。步骤：取回并同步 master；验证这次合并是真 merge——Release 分支的头必须是 master 的祖先，否则拒绝并给出恢复指引（ADR 0001）；在 master 上打附注 Tag，Hotfix 在此计算 Version（最新 Tag 的 patch 位加一）并沿用 Release Name；推送 Tag；从 git 历史生成变更日志（上一个 Tag 之后、本次切点之前的 first-parent 历史：squash 落地就是提交主题「PR 标题 (#PR)」，merge 落地按该 PR 的标题列出，带自定义合并信息的合并提交列出被合入一侧的提交，上一次 Release 的 back-merge 不算条目；Hotfix 则是分支上自己的提交），逐条核对是否符合 Conventional Commits，不合的列为警告；创建草稿 GitHub Release，标题 `vX.Y.Z <Name>`；开出 back-merge 的 PR（head 为 master，base 为 develop，标题 `release: back-merge vX.Y.Z`），开出之前先用三方合并预演确认无冲突。然后停下，退出码 5，打印「在 GitHub 上用 Create a merge commit 合并 back-merge PR（不要选 squash），然后再次运行 finish」。

第二段的前置：back-merge 的 PR 已合并。步骤：验证 develop 现在包含 Tag 所指的提交作为祖先，squash 的 back-merge 过不了这一关；删除 Release（或 Hotfix）分支的本地与远端；Hotfix 确保 Issue 已关闭。完成。

实现备注（阶段 4）：两段都可以重跑——已有的 Tag、草稿 Release、back-merge PR 会被认出，不重复创建。第一段结束时引擎切回 Release（或 Hotfix）分支，而不是停在 master 上；`finish` 不带分支名时，除当前分支外还会到 GitHub 上找「已合并但尚未收尾」的同类工作（Version 还没进入 develop，或已进入但分支仍在远端），恰好一个就接着做，多于一个则要求给出分支名。back-merge 的 PR 已合并而 develop 仍不含 Tag，说明它被 squash 了：拒绝，并给出恢复指引（重新开出 PR，用 merge commit 合入）。Hotfix 第一次运行就把 Tag 打在合并提交上，重跑读到它，Version 不会重复递增。

### 5.7 `abandon`、`track`、`list`、`status`、`sync`

`abandon [--reason <文本>]`：PR 已合并则拒绝，该走 `finish`；否则关闭 PR 并附上原因、删除远端与本地分支、释放认领；Issue 保持开放。非交互模式必须给 `--reason`，严格模式的 AI 也必须带。

`track <分支>`：取回远端并创建跟踪分支，用于接手别人的 Work Branch。

`list`：把本地分支、远端分支与开放 PR 合成一张表，每行给出分支名、Issue、PR、状态、作者；支持 `--json`。

`status [<分支>]`：打印 2.4 的阶段、Issue、PR 和下一步建议。这是 AI 调用最频繁的命令。

`sync`：已发布的分支用 `gh pr update-branch`，即 GitHub 侧的 Update branch；未发布的分支在本地合并 `origin/<Base Branch>`。引擎从不 rebase、从不 force-push。

### 5.8 `init` 与 `doctor`

`init` 生成并刷新三类产物：仓库根目录的 `wgse-flow.conf`，已有配置只补缺省键；`.github/workflows/wgse-flow.yml`；`.agents/skills/wgse-flow/SKILL.md` 与 `.claude/skills/wgse-flow/SKILL.md`，内容相同，Windows 上用复制不用软链。它还在 AGENTS.md 里维护一行指引。`init` 不创建分支，不改仓库设置，结束时打印 3.3 的手工清单。

实现备注（阶段 5）：`init [--team <org>/<team-slug>]` 生成的产物比设计多一类——可直接导入的规则集，写进项目的 `.github/wgse-flow/rulesets/`，其中的 Releaser team 数字 id 与配置里的分支名由引擎替换。team 取自 `--team`（只给 slug 时补上仓库所属的组织）或配置里已有的 `releaser.team`，两者都没有就是用法错误。GitHub 读得到这个 team 时（`GET /orgs/{org}/teams/{slug}`，大小写不敏感），带 `--team` 的调用把配置里的写法改成 GitHub 自己的 slug；读不到时规则集先不生成，其余产物照写，清单里留一条「建好 team 后重跑 init」。两条护栏：凡是要被覆盖的文件，必须已提交且没有未提交改动，未跟踪或带脏改动的文件一律以 exit 3 拒绝——init 丢不掉任何东西；生成物里带着引擎版本标记，比本引擎新的标记或更新的 `WGSE_FLOW_REF` 一律以 exit 3 拒绝——产物只向前走。`WGSE_FLOW_REF` 固定为执行 `init` 的引擎版本。末尾的清单不是一段固定文本：它复用 `doctor` 的 GitHub 侧探测，逐项标出已完成与待办，`--json` 下待办项进 `todo` 数组。`doctor` 对生成物做内容比对——与本引擎渲染出的结果逐字节比较（忽略 CR），缺失、过旧、被手改各自给出指向 `init` 的警告；另新增 `config.team.access`，核对 Releaser team 是否真的有写权限。

`doctor` 核对并报告：bash、git、gh 的版本与登录状态；`origin` 指向的仓库，默认分支是否为 develop；配置文件与 `engine.min_version`；`.github/` 下的 PR 与 Issue 模板是否存在；3.3 的规则集是否齐备、bypass 的 team 是否一致；标签是否存在；生成物是否落后于当前引擎版本；本机残留的 v1 遗产（`.git/config` 里的 `amc-gitflow-rs.*` 键），交互模式下经确认后清除，`--yes` 与 `--agent` 下只报告不清理。

### 5.9 `check`

只读。子命令：`check pr`（从 CI 的事件环境或 `--number` 取 PR）、`check branch <名>`、`check title <文本> --kind <种>`、`check repo`（即 `doctor` 的 GitHub 侧部分，非交互）。

| 规则 | 同仓库分支 | fork PR |
|---|---|---|
| 目标分支是该分支种的 Target Branch | 阻断 | 提示 |
| 分支名符合 2.3 的语法 | 阻断 | 提示 |
| Issue 存在且开放，PR 正文含 `Closes #N` | 阻断 | 不适用 |
| 标题符合 Conventional Commits，类型与分支种相符 | 阻断 | 提示 |
| Release 与 Hotfix 的 PR 作者属于 Releaser team | 阻断 | 提示 |
| head 为 master、base 为 develop 的 back-merge PR 豁免，只核对标题 | 豁免 | 无 |

「阻断」以非零退出码结束，「提示」以零退出码结束，并可在 `--comment` 时把修改指引贴成 PR 评论。fork PR 的分支种按标题类型推断。

实现要点：PR 号取 `--number` 或环境变量 `WGSE_FLOW_PR_NUMBER`（工作流模板会设置）。在 GitHub Actions 下同时输出 `::error` / `::warning` 注解——fork PR 没有写权限，注释会被跳过，注解仍然可见；`--comment` 只维护一条带标记的评论（新建或更新）。Releaser 成员资格查询在令牌无权时降级为提示，真正的门禁是 GitHub 的规则集。规则配置从 PR 树里读取，而 fork PR 只会得到提示，所以改配置影响不到阻断。工作流模板在 `templates/workflows/wgse-flow.yml`，由 `WGSE_FLOW_REF` 固定引擎版本，权限只开「读内容」与「写 pull request」。工作流先检出 PR 的合并提交（引擎从合并后的树读取规则配置），再检出引擎到 `.wgse-flow/`；只检出引擎时引擎不在任何仓库里，会以退出码 3 报错——这一步不可省略。

## 6. 配置文件

`wgse-flow.conf` 放在仓库根目录并提交。每行「键 = 值」，`#` 开头是注释；未知键由 `doctor` 警告。

| 键 | 默认值 | 含义 |
|---|---|---|
| `branch.product` | `master` | Product Branch 的名字 |
| `branch.develop` | `develop` | Develop Branch 的名字 |
| `prefix.feature` | `feature/` | Feature 分支前缀 |
| `prefix.bugfix` | `bugfix/` | Bugfix 分支前缀 |
| `prefix.hotfix` | `hotfix/` | Hotfix 分支前缀 |
| `prefix.release` | `release/` | Release 分支前缀 |
| `releaser.team` | 必填 | 组织里的 GitHub team，写法「组织 / team 名」 |
| `label.feature` | `enhancement` | `publish` 时尽力给 PR 打的标签 |
| `label.bugfix` | `bug` | 同上 |
| `label.hotfix` | `bug` | 同上 |
| `label.release` | `release` | 同上 |
| `engine.min_version` | 无 | 本项目要求的最低引擎版本 |

## 7. AI Committer 契约与 skill 大纲

skill 是 `init` 生成进项目仓库的 SKILL.md，跨 Claude Code、Codex、Cursor、Gemini CLI 通用；`doctor` 在生成物落后于引擎版本时提醒重跑 `init`。

大纲如下，成文时用英文，控制在一百五十行以内。

| 小节 | 内容 |
|---|---|
| 何时使用 | 在本仓库里任何与分支、提交、PR 有关的操作 |
| 先判断自己是谁 | `gh repo view --json viewerPermission`；不是 WRITE 及以上就走外部贡献路径，不要运行引擎 |
| 外部贡献路径 | 不用引擎：从 develop 切分支，标题带类型前缀，PR 开向 develop。这是唯一允许直接用 git 与 gh 的情形 |
| 调用引擎的规矩 | 永远带 `--agent --yes`，要解析结果时加 `--json`；生命周期操作只走引擎 |
| 严格模式的边界 | 可用与禁用的命令同 5.2；`abandon` 必须带 `--reason`；`--mode permissive` 只有人当次明确要求时才允许带 |
| 永远不做 | 合并 PR；force-push；直接在 master 或 develop 上提交；改写已发布历史 |
| 写什么 | 分支内的提交说明；PR 标题，类型按 2.3 的表选；读 `.github/` 下的 PR 模板填好正文，以 `--body-file` 传入；Hotfix 分支上的每个提交说明都必须合规 |
| 怎么收尾 | `publish` 之后把 PR 链接交还给人；评审意见改完后重新 `publish`；合并与 `finish` 由人来做 |
| 出错怎么办 | 按退出码处理：3、4、5 不要盲目重试，把信息交还给人；6 重跑同一条命令 |

## 8. 安装、升级与迁移

安装：克隆工具仓库后运行 `install.sh`，默认装进用户目录 `~/.wgse-flow`，该目录需要在 PATH 上，安装脚本在它不在时打印各平台要加的那一行。这是探针 `probe-windows.ps1` 的结论：PATH 目录里的无扩展名 shebang 脚本在 PowerShell 下能被 `git wgse-flow` 直接调用，而 `$(git --exec-path)` 在 Windows 上默认不可写。`install.sh --system` 另往 exec-path 写一个转发器，通常需要管理员权限。skill 里写明缺失时的一条安装命令。

升级：重跑安装脚本。每条命令开始时核对 `engine.min_version`；`doctor` 指出过期的生成物，重跑 `init` 刷新。

从 v1 迁移：v1 把配置与私有状态存在本机 `.git/config` 的 `amc-gitflow-rs.*` 键下。`doctor` 发现它们时列出来，经确认后清除，只动本机。旧命名（没有 Issue 编号的 `feature/<名字>`）的存量分支引擎不接管，照旧用普通 git 收尾。

CI：`check` 工作流固定在执行 `init` 的那个引擎版本上运行，权限只开「读内容」与「写 pull request」。这里偏离了本节原先的写法（「按 `engine.min_version` 固定」）：`engine.min_version` 是成员本机引擎的下限，不是「这个版本适合在 CI 里跑」的判断——试验田就是反例，它的 `min_version` 写着 0.1.0，按它固定会让 `check` 跑在还没有这条命令的引擎上，必需检查永远不出现；0.5.0 虽有这个命令，却带着把真正的 Releaser 挡在发布 PR 之外的缺陷。执行 `init` 的引擎必然不低于 `min_version`，也必然带着当时的修复，所以用它。

## 9. 测试计划

纯函数用 bats-core 测：版本计算、Release Name 校验、slug 推导、标题正则、变更日志的取值范围。每条命令用「临时仓库 + 本地裸远端 + 可编排响应的 gh 替身」做集成测试，覆盖预检拒绝、每个阶段、以及中断后重跑。第一轮实测过的合并情形，加上一直没能补跑的三组（back-merge 被 squash、仅稳定期有改动、仅 develop 有前进），全部固化成回归测试。真实 GitHub 上留一份冒烟清单：规则集的合并方式限制与 bypass 的配合、各条 gh 命令的实际行为。引擎自己的 CI 在 ubuntu、macOS（系统自带 bash）与 windows（Git Bash）上跑同一套测试。

## 10. 风险与待核实

| 风险 | 影响 | 处理 |
|---|---|---|
| Windows 上 git.exe 能否执行带 shebang 的 `git-` 脚本 | PowerShell 里 `git wgse-flow` 调不起来 | 实现的第一步就在你的机器上验证；不行则补一个三行的转发器 |
| `$(git --exec-path)` 在 Windows 通常要管理员权限才能写 | 安装失败 | 默认退到用户目录的 PATH 位置，同上验证 |
| 规则集 bypass 与合并方式限制的配合 | back-merge 无法以 merge commit 合入 | **冒烟已证实此风险成真**：bypass 豁免不了合并方式规则。处置：develop 允许 squash 与 merge（禁 rebase），squash 靠约定加 `finish` 的祖先校验兜底（ADR 0005 修订） |
| gh 版本差异 | 个别选项不可用 | `doctor` 报告版本；实现只用长期稳定的选项 |
| 合并机制的补测未做 | ADR 0001 只声称已实测的部分 | 沙盒恢复后先跑，再固化成测试 |
| MSYS 路径转换 | 以斜杠开头的参数被改写 | 探针显示 PowerShell 到 git 到 bash 这一层不改写；引擎内部仍遵守「没有以斜杠开头的参数」，路径参数一律用相对路径，测试覆盖 |

## 11. 实施路线

| 阶段 | 产出 | 完成标志 |
|---|---|---|
| 1 | 骨架：入口、core、配置、预检与步骤骨架、`doctor` | 在你的机器上从 PowerShell 调通；bats 就位 |
| 2 | Feature 与 Bugfix 全套 | 集成测试全绿 |
| 3 | `check` 与工作流模板 | 在真实仓库上对内部与外部 PR 各验证一次 |
| 4 | Release 与 Hotfix：两段式收尾、变更日志 | 完整走通一次发布与一次热修复 |
| 5 | skill 与 `init` | 生成物与引擎版本一致；用一个 AI agent 走一遍严格模式 |
| 6 | 文档与迁移 | `doctor` 对 v1 残留的清理可用 |

每个阶段结束都交你评审，再进入下一阶段。

阶段 1 于 2026-12-31 完成：入口、core、pure、doctor、install.sh 与测试套件，完成标志（PowerShell 调通、测试就位）当日验证；测试套件随后在 GitHub CI 的三个平台全绿，其中 macOS 在自带 bash 3.2.57 上运行。阶段 2 前的 P2 真机冒烟同日完成，报告见 `docs/smoke.md`；它证伪了 bypass 对合并方式的效力，ADR 0005 据此修订，doctor 的规则集检查与 `templates/rulesets/` 导入模板随之更新。

阶段 2 于 2027-01-01 完成（引擎 0.3.0）：Feature 与 Bugfix 的 `start` / `publish` / `finish` / `abandon` / `track` / `list`、`status` 与 `sync`，集成测试全绿，并在试验田上对着真实的 Issue 与 PR 走通了开始、发布、同步、放弃与「等待合并」。

阶段 3 于同日完成（引擎 0.4.4，82 项测试）：`check` 与工作流模板。完成标志满足——内部 PR 的通过与阻断两条路径、外部（fork）PR 的提示路径，都在真实仓库上各验证了一次。过程中修正了三处只有真机才暴露的问题（工作流必须先检出 PR、安装令牌没有用户身份、通过的检查要撤掉旧评论），外加一处复查发现的分页缺陷；另有一次因测试依赖 `GITHUB_ACTIONS` 造成的 CI 连红。结果、教训与未验证项见 `docs/smoke.md`。

阶段 4 于 2027-01-02 实现（引擎 0.5.0，100 项测试）：Release 与 Hotfix 的全套命令与两段式收尾（新增 `lib/release.sh`）。集成测试对着本地裸仓库与可编排的 gh 替身，覆盖了开始、发布、第一段（打 Tag、变更日志、草稿 Release、back-merge PR、退出码 5）、第二段（校验与清理）、完整的热修复，以及必须拒绝的路径：非 merge commit 落地、被 squash 的 back-merge、冲突的 back-merge、patch 位升级、复用 Release Name、同时进行两个 Release。

这些测试在任何真机运行之前就抓出六处引擎缺陷：release 的 PR 开进了 develop；back-merge PR 的查找因 `sort` 的引号写错而永远落空，每次重跑都再开一个 PR；第二段不带分支名时找不到待收尾的工作；第一段结束时把人留在 master 上，而重跑正是在那里发生；重跑时把自己刚推的 Tag 当成「上一次 back-merge 缺失」；变更日志只取非合并提交，在 PR 以 merge commit 落地的仓库里（试验田正是如此）会得到一份空日志。每条回归测试都用变异验证过：还原缺陷，确认测试变红。装上新引擎后的第一次只读试跑（`--dry-run`）又抓出第七处：团队 slug 在 GitHub 上是小写，而配置里写的是显示名，Releaser 成员校验因此把真正的 Releaser 也拒之门外——替身里的 slug 与配置一字不差，测试发现不了。真机验证随即发现第八处：CI 的安装令牌读不了组织的团队（GitHub 答 404，与「不是成员」无法区分），`check` 把真正的 Releaser 挡在了发布 PR 之外，现先读团队、读不到就降级为提示（0.5.1）——真正的门禁本来就在 master 的规则集上。经过与教训见 `docs/smoke.md`；引擎的三平台 CI 自 `ddbd5f0`（0.5.0）起全绿。完成标志——在真实仓库上完整走通一次发布与一次热修复——已于同日在试验田上满足：发布 v1.1.0 Yae 与热修复 v1.1.1 Yae 各完整走通一次，四次人工合并全部以 Create a merge commit 落地，报告见 `docs/smoke.md`。

阶段 5 于 2027-01-02 实现（引擎 0.6.0）：`init`（`lib/cmd-init.sh`）与 AI Committer skill（`templates/skills/wgse-flow/SKILL.md`，147 行，英文，章节按 §7 的大纲）。实现时的两处取舍记在 5.8 的实现备注与 §8：工作流的 pin 改为「执行 `init` 的引擎版本」，末尾的清单改为复用 `doctor` 探测出的逐项状态。集成测试覆盖生成、幂等、配置补键、拒绝路径（未跟踪的差异文件、更新引擎生成的产物、读不到 team）以及 `doctor` 对生成物的比对。

## 12. 评审记录

2026-12-31 评审通过。五处由设计者拍板的事项里，四处照准：引擎只服务 Member、不处理 fork（4.3，ADR 0011）；命令行、文档与 skill 用英文；保持 bash 3.2 兼容；标签及其默认值。第五处做了修订：PR 标题的类型不另立规则，直接采用约定俗成的标准前缀，并逐一分配给各个分支种（2.3，ADR 0012）。
