# Git 工作流（`wgse-flow`）

一套以 GitHub Pull Request 为唯一落地通道、由单一 Engine 驱动的 GitFlow 式分支工作流。它存在于每个采用它的项目仓库里，供人类贡献者和 AI Committer 共同使用；合并只发生在 GitHub 上。

## Language

### 分支

**Product Branch**（产品分支）:
仓库的主分支 `master`，不另行创建。它是长活分支，最新提交始终是最近一次发布的已发布状态，只有 **Release** 和 **Hotfix** 的改动会落到它上面。
_Avoid_: product（当作分支名）， main, 主分支（泛指）

**Develop Branch**（开发分支）:
长活分支 `develop`，也是仓库在 GitHub 上的默认分支。已完成的 **Feature** 与 **Bugfix** 先合入这里，**Release** 也从这里切出。
_Avoid_: dev, staging, 集成分支

**Work Branch**（工作分支）:
从长活分支切出、承载一件工作直到 **Shipped** 或 **Abandoned** 的短命分支。
_Avoid_: topic branch, 特性分支（泛指）

**Work Kind**（分支种）:
**Work Branch** 的类别，决定它的 **Base Branch** 与 **Target Branch**。共四种：**Feature**、**Bugfix**、**Hotfix**、**Release**。
_Avoid_: type, category, command

**Feature**（特性）:
一种 **Work Kind**，承载除缺陷修复以外、要合入 **Develop Branch** 的任何一件工作，新能力、重构、文档、杂务都算。它从一个记录在案的 **Issue** 起分支，切出自 **Develop Branch** 并合回它。

**Bugfix**（缺陷修复）:
一种 **Work Kind**，修复某个已报告的缺陷。它从 **Develop Branch** 或处于稳定期的 **Release Branch** 切出，并合回同一条分支。
_Avoid_: fix, hotfix

**Hotfix**（热修复）:
一种 **Work Kind**，修复 **Product Branch** 上已发布的紧急缺陷，从 **Product Branch** 切出并合回它，在最新的 **Version Line** 上以 patch 递增的 **Version** 收尾，并沿用那条 **Version Line** 的 **Release Name**。
_Avoid_: patch branch, 紧急修复分支

**Release**（发布）:
把 **Develop Branch** 的内容稳定下来并送上 **Product Branch** 的一次完整发布，由一个 **Version** 和一个 **Release Name** 共同标识。每次 **Release** 开出一条新的 **Version Line**。
_Avoid_: 版本发布（动词与名词混用）

**Release Branch**（发布分支）:
**Work Kind** 为 **Release** 的 **Work Branch**，名字由 **Version** 与 **Release Name** 组成。

**Base Branch**（基分支）:
一条 **Work Branch** 切出时所在的长活分支。

**Target Branch**（目标分支）:
一条 **Work Branch** 的 **Pull Request** 要合入的长活分支。

### 工作件

**Pull Request**（PR）:
**Work Branch** 落到 **Target Branch** 的唯一通道。
_Avoid_: MR, 合并请求

**Issue**（议题）:
GitHub 上团队用来管理任务与缺陷的条目，接入 GitHub Projects 的看板，也用于缺陷报告。一个受 **Issue Alignment** 约束的 **Work Branch** 对应一个 **Issue**，其编号写进分支名。
_Avoid_: ticket, 工单

**Version**（版本号）:
`X.Y.Z` 形式的标识；**Product Branch** 上最新的 **Tag** 就是当前 **Version**。
_Avoid_: project version, 版本（泛指）

**Version Line**（版本线）:
x 与 y 相同的一组 **Version**：由一次 **Release** 开出（z 为 0），由 **Hotfix** 以 patch 递增延续，用它的 **Release Name** 标识。
_Avoid_: release line, series

**Release Name**（版本名）:
人为选定、用来标识一条 **Version Line** 的简短名字，在同一项目里不重复。它与 **Version** 一起构成 **Release Branch** 的名字，出现在 **GitHub Release** 的标题里（包括同一条 **Version Line** 上的 **Hotfix**），但不进入 **Tag**。
_Avoid_: codename, 代号

**Tag**（标签）:
**Product Branch** 上标记某个 **Version** 已发布的 git 引用，名字固定为 `v` 加 **Version**。
_Avoid_: 版本标签（泛指）， label（指 GitHub 标签时另说）

**GitHub Release**:
GitHub 上基于某个 **Tag** 发布的版本页面，承载该 **Version** 的变更说明。
_Avoid_: release（裸词）， 发布页

### 生命周期

**Start**（开始）:
为一个已存在的 **Issue** 或一次 **Release** 创建 **Work Branch**；从 **Issue** 起分支时同时 **Claim** 它。

**Claim**（认领）:
把一个 **Issue** 指派给某位 **Contributor**，表示这件工作已有人在做。

**Publish**（发布 PR）:
把 **Work Branch** 推到远端，并开出到 **Target Branch** 的 **Pull Request**。
_Avoid_: push, 开 PR

**Land**（落地）:
**Pull Request** 在 GitHub 上被合并进 **Target Branch**。合并只发生在 GitHub 上。

**Finish**（收尾）:
**Land** 之后清理 **Work Branch**，并让 GitHub 与本地恢复一致的动作。

**Abandon**（放弃）:
在尚未 **Land** 时终结一条 **Work Branch**：关闭 **Pull Request** 并删除分支。

**Shipped**（已交付）:
**Work Branch** 已 **Land** 并完成 **Finish** 的终态。

**Abandoned**（已放弃）:
**Work Branch** 被 **Abandon** 的终态。

**Back-merge**（回合）:
**Release** 或 **Hotfix** 落到 **Product Branch** 之后，把 **Product Branch** 合回 **Develop Branch**，使后者包含全部已发布的改动。

**Issue Alignment**（Issue 对齐）:
让 **Issue** 与它的 **Work Branch** 同生同灭的约定：**Start** 时认领，**Publish** 时把 **Pull Request** 链接到它，**Finish** 时它必须已经关闭，**Abandon** 时它保持开放并释放认领。

### 人与组件

**Contributor**（贡献者）:
在采用该工作流的项目里提交改动的人，无论是否对仓库有写权限。

**Member**（成员）:
对仓库有写权限的 **Contributor**，可以使用 **Engine**，可以合并进入 **Develop Branch** 的 **Pull Request**。
_Avoid_: collaborator, committer

**Releaser**（发布者）:
属于组织里指定 GitHub team 的 **Member**。只有 Releaser 能把改动送上 **Product Branch**、创建 **Version** 的 **Tag**、执行 **Release** 与 **Hotfix**；谁算 Releaser 只由 GitHub 一侧的事实认定，不在仓库文件里维护名单。

**Outside Contribution**（外部贡献）:
没有写权限的贡献者不经 **Engine**、直接开到 **Develop Branch** 的 **Pull Request**。它可以没有 **Issue**，不受 **Issue Alignment** 约束，其约定只被提示而不被阻断。
_Avoid_: external PR, 外部 PR（当它指代贡献这件事时）

**AI Committer**:
代表某个 **Contributor** 在 **Work Branch** 内工作的 AI 编程代理，只通过 **Engine** 执行工作流操作。
_Avoid_: bot, agent（泛指）

**Engine**（引擎）:
唯一实现全部生命周期转换的组件，命令为 `git wgse-flow`。人与 **AI Committer** 都只是它的调用方。
_Avoid_: tool, script, CLI, 插件

**Strict Mode**（严格模式）:
**AI Committer** 的默认边界：只在一条 **Work Branch** 内部行动。

**Permissive Mode**（宽松模式）:
**AI Committer** 的另一种边界：可以执行 Engine 的全部命令，但合并同样只发生在 GitHub 上，并且始终受其背后 **Contributor** 在 GitHub 上的权限限制。
