# AI Committer 靠自报的 `--agent` 被识别，越界由 Engine 拒绝执行

AI 调用 Engine 时必须带全局 `--agent`。严格模式是默认，越界命令由 Engine 直接拒绝；`--mode permissive` 逐次放开全流程，但放开的只是 Engine 的命令——合并只发生在 GitHub 上，且 AI 始终受其背后账号的 GitHub 权限约束。任何模式下 Engine 都没有直接推 product/develop、force-push 或改写已发布历史的命令。

## Considered Options

- 只靠 skill 文档约束：文档会被遗忘或被绕过，而硬拒绝不会。

## Consequences

- `--agent` 是自报的，诚实性无法保证；真正的兜底是 GitHub 的权限与规则集，Engine 的拒绝只是第一道闸。
- skill 里要写明：只有人当次明确要求时，才允许带 `--mode permissive`。
