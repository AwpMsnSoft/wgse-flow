# wgse-flow

A GitFlow-style branch workflow that lands everything on GitHub through pull requests.
`wgse-flow` is a single bash script installed as a git subcommand: humans run
`git wgse-flow`, and AI committers run the same commands with `--agent`.

**Status: stages 1–2 of the roadmap complete; stage 3 (`check` and its workflow) verified
on GitHub for same-repository pull requests, fork pull requests still to verify** (see
`docs/architecture.md`, Chinese; the real-GitHub reports are in `docs/smoke.md`). Working
today: `doctor`, the Feature and Bugfix
lifecycle (`start`, `publish`, `finish`, `abandon`, `track`, `list`), `status`, `sync`,
`check` and `--version` / `-h`. Hotfix and Release commands and `init` arrive in the
next stages.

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

## Usage

```bash
git wgse-flow doctor                    # environment, repo and GitHub-side configuration
git wgse-flow feature start <issue>     # branch from develop, claim the issue
git wgse-flow feature publish           # push, open or update the pull request
git wgse-flow status                    # where the branch is and what to do next
git wgse-flow sync                      # update the branch from its base
git wgse-flow feature finish            # after the PR was merged on GitHub
git wgse-flow feature abandon --reason "…"
git wgse-flow feature list
git wgse-flow check pr --number <N> --comment
git wgse-flow help
```

Every command accepts `--yes` (non-interactive), `--dry-run` (prechecks and the plan
only), `--json` (one JSON object on stdout; progress on stderr) and `--agent` (the AI
committer boundary: strict by default). Exit codes: 0 ok, 1 failed, 2 usage, 3
precheck, 4 permission, 5 waiting on GitHub, 6 external command failed (rerun resumes).

`doctor` checks, among other things, that `develop` is the GitHub default branch, that
all three merge methods are enabled (the rulesets do the restricting), that the five
rulesets from the design exist with the right rules and Releaser bypass, that `v*`
tags are restricted to the Releaser team, and that the `wgse-flow/check` status check
is required on `develop` and `master`. It reads a `wgse-flow.conf` from the repository
root; `templates/wgse-flow.conf` is the starting point.

`check pr` is the required status check: same-repository pull requests are blocked on
the target branch, branch name, Issue alignment, title type and (for release/hotfix)
the author's Releaser membership; fork pull requests only get hints. Under GitHub
Actions it emits `::error`/`::warning` annotations, and `--comment` keeps one comment on
the pull request in step with the findings - and removes it once a run finds none.
`templates/workflows/wgse-flow.yml` is the workflow. It checks out the pull request (the
engine reads `wgse-flow.conf` from its merge commit), then the engine at the version
pinned in `WGSE_FLOW_REF`, and runs the check; `templates/rulesets/` holds importable
rulesets.

## Development

```bash
./test/run.sh     # needs jq on PATH; clones bats-core into .bats-core on first run
```

The suite covers the pure functions (versions, slugs, titles), the CLI contract
(exit codes, `--json`, the AI strict-mode boundary), `doctor` against a scripted fake
`gh`, the six merge-mechanics regressions, and a lint pass that keeps the code
bash-3.2 compatible. CI runs the same suite on ubuntu, macOS and Windows.

Design and decisions: `docs/architecture.md` (Chinese) and `docs/adr/` (ADR 0001-0012).
