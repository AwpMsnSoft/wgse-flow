# 只有一个 Engine 实现工作流，AI Committer 是它的调用方

所有生命周期转换只由 Engine 实现。AI Committer 只产出内容（代码、提交说明、PR 描述）并调用 Engine，不用裸 git/gh 手搓流程步骤。

## Considered Options

- 只给 AI 一份 md 指南，让它直接用 git/gh：零安装，但规则会在文字里存在第二份实现，和人的路径分叉，而且多步命令正是 LLM 最容易出错的地方。

## Consequences

- Engine 的命令面必须对 AI 友好：非交互、可预期的输出、幂等。
- AI 的 skill 文档很薄，只讲何时调哪条命令、写什么内容。
