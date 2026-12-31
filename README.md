# wgse-flow

A GitFlow-style branch workflow that lands everything on GitHub through pull requests.
`wgse-flow` is a single bash script installed as a git subcommand: humans run
`git wgse-flow`, and AI committers run the same commands with `--agent`.

**Status: stage 1 skeleton, done on 2026-12-31** (see `docs/architecture.md`, Chinese).
Working today: `git wgse-flow doctor`, `--version`, `-h`, global option parsing, exit
codes and the AI strict-mode boundary. The lifecycle commands
(`feature|bugfix|hotfix|release start|publish|finish|abandon`) and the `check`/`init`
commands arrive in the next stages of the roadmap.

Note: git intercepts `git wgse-flow --help` and looks for a manual page, so use `-h`
or the `help` command instead.

## Install

```bash
git clone <this repo>
cd <repo>
./install.sh
```

`install.sh` copies the tool to `~/.wgse-flow` and verifies `git wgse-flow --version`
runs. If that directory is not on your PATH yet, the installer prints the exact line to
add. `./install.sh --system` additionally writes a launcher into `$(git --exec-path)`
(mostly needs admin rights on Windows).

Requirements at runtime: bash 3.2+, git, and the GitHub CLI (`gh`) 2.53 or newer — no
jq. Pushing commits that add or change `.github/workflows/*` also requires a gh token
with the `workflow` scope (`gh auth refresh -h github.com -s workflow`).

## Usage (stage 1)

```bash
git wgse-flow doctor          # verify environment, repo and GitHub-side configuration
git wgse-flow doctor --json   # same, one JSON object on stdout for tools
git wgse-flow help
```

`doctor` checks, among other things, that `develop` is the GitHub default branch, that
all three merge methods are enabled (the rulesets do the restricting), that the six
rulesets from the design exist with the right rules and Releaser bypass, that `v*`
tags are restricted to the Releaser team, and that the `wgse-flow/check` status check
is required on `develop` and `master`. It reads a `wgse-flow.conf` from the repository
root; `templates/wgse-flow.conf` is the starting point.

## Development

```bash
./test/run.sh     # needs jq on PATH; clones bats-core into .bats-core on first run
```

The suite covers the pure functions (versions, slugs, titles), the CLI contract
(exit codes, `--json`, the AI strict-mode boundary), `doctor` against a scripted fake
`gh`, the six merge-mechanics regressions, and a lint pass that keeps the code
bash-3.2 compatible. CI runs the same suite on ubuntu, macOS and Windows.

Design and decisions: `docs/architecture.md` (Chinese) and `docs/adr/` (ADR 0001-0012).
