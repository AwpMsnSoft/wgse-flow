# wgse-flow

A GitFlow-style branch workflow that lands everything on GitHub through pull requests.
`wgse-flow` is a single bash script installed as a git subcommand: humans run
`git wgse-flow`, and AI committers run the same commands with `--agent`.

It covers the whole lifecycle: `init`, `doctor`, Feature, Bugfix, Hotfix and Release
(`start`, `publish`, `finish`, `abandon`, `track`, `list`), `status`, `sync` and
`check`.

Note: git intercepts `git wgse-flow --help` and looks for a manual page, so use `-h`
or the `help` command instead.

## Install

```bash
git clone https://github.com/AwpMsnSoft/wgse-flow
cd wgse-flow
./install.sh
```

`install.sh` copies the tool to `~/.wgse-flow` and verifies `git wgse-flow --version`
runs. If that directory is not on your PATH yet, the installer prints the exact line to
add. `./install.sh --system` additionally writes a launcher into `$(git --exec-path)`
(mostly needs admin rights on Windows). Run `install.sh` again to upgrade.

Requirements at runtime: bash 3.2+, git 2.38 or newer (the back-merge dry run of
`release finish` and `hotfix finish` needs `git merge-tree --write-tree`), and the
GitHub CLI (`gh`) 2.53 or newer — no jq. Pushing commits that add or change
`.github/workflows/*` also requires a gh token with the `workflow` scope
(`gh auth refresh -h github.com -s workflow`).

## Usage

```bash
git wgse-flow init --team <org>/<team-slug>   # generate config, workflow, skill, rulesets
git wgse-flow doctor                    # environment, repo and GitHub-side configuration
git wgse-flow feature start <issue>     # branch from develop, claim the issue
git wgse-flow feature publish           # push, open or update the pull request
git wgse-flow status                    # where the branch is and what to do next
git wgse-flow sync                      # update the branch from its base
git wgse-flow feature finish            # after the PR was merged on GitHub
git wgse-flow feature abandon --reason "…"
git wgse-flow feature list
git wgse-flow release start minor <Name>   # next minor Version Line, from develop
git wgse-flow release finish              # after the release PR was merged (merge commit)
git wgse-flow release finish              # again, after the back-merge PR was merged
git wgse-flow hotfix start <issue>        # branch from master
git wgse-flow check pr --number <N> --comment
git wgse-flow help
```

Release and Hotfix are for Releasers only (members of the Releaser team).
`release start <minor|major|X.Y.0> <Name>` fixes the Version and the Release Name in
the branch name (`release/1.1.0_Sora`); the Release's pull request goes into `master`.
`hotfix start <issue>` cuts a branch from `master`, and its pull request closes the
Issue. Both finish in two stages. The first proves the pull request landed as a merge
commit, tags that commit (`v1.1.0`), drafts the GitHub Release with the changelog
grouped by Conventional Commits type, opens the back-merge pull request (`master` into
`develop`) and exits 5. The second runs once that pull request was merged with *Create
a merge commit*: it checks that `develop` contains the tag, deletes the branch and,
for a Hotfix, closes the Issue. A landing or a back-merge that was squashed is refused,
with the recovery steps.

Every command accepts `--yes` (non-interactive), `--dry-run` (prechecks and the plan
only), `--json` (one JSON object on stdout; progress on stderr) and `--agent` (the AI
committer boundary: strict by default). Exit codes: 0 ok, 1 failed, 2 usage, 3
precheck, 4 permission, 5 waiting on GitHub, 6 external command failed (rerun resumes).

`init` writes what a project needs to run the workflow, all from the engine's templates:
`wgse-flow.conf` (created, or completed with the keys it lacks), the check workflow
`.github/workflows/wgse-flow.yml` pinned at this engine version, the AI committer skill
as two identical copies at `.agents/skills/wgse-flow/SKILL.md` and
`.claude/skills/wgse-flow/SKILL.md`, one pointer line in `AGENTS.md`, and the five
importable rulesets under `.github/wgse-flow/rulesets/` with the Releaser team's numeric
id and the configured branch names substituted. It creates no branch and changes no
repository setting: it ends with the GitHub-side checklist and marks what is still open.
It never overwrites a file that git could not bring back (uncommitted or untracked
edits stop it with exit 3) and never moves a generated file back to an older engine
version. Rerun it after an upgrade: `doctor` compares every generated file with what the
engine renders and names `init` when one is missing, older or edited.

`doctor` checks, among other things, that `develop` is the GitHub default branch, that
all three merge methods are enabled (the rulesets do the restricting), that the five
rulesets from the design exist with the right rules and Releaser bypass, that `v*`
tags are restricted to the Releaser team, and that the `wgse-flow/check` status check
is required on `develop` and `master`. It reads a `wgse-flow.conf` from the repository
root; `templates/wgse-flow.conf` is the starting point.

`check pr` is the required status check: same-repository pull requests are blocked on
the target branch, branch name, Issue alignment, title type and (for release/hotfix)
the author's Releaser membership; fork pull requests only get hints, and their
read-only workflow token cannot post comments, so the hints travel as annotations.
Under GitHub Actions it emits `::error`/`::warning` annotations, and `--comment` keeps
one comment on the pull request in step with the findings - and removes it once a run
finds none. `templates/workflows/wgse-flow.yml` is the workflow. It checks out the
pull request (the engine reads `wgse-flow.conf` from its merge commit), then the engine
at the version pinned in `WGSE_FLOW_REF`, and runs the check; `templates/rulesets/`
holds importable rulesets.

## Development

```bash
./test/run.sh     # needs jq on PATH; clones bats-core into .bats-core on first run
```

The suite covers the pure functions (versions, slugs, titles), the CLI contract
(exit codes, `--json`, the AI strict-mode boundary), `doctor` against a scripted fake
`gh`, `init` (generation, idempotence, refusals), the six merge-mechanics regressions,
the whole Feature, Bugfix, Hotfix and Release lifecycle against a local bare "GitHub"
with a scripted fake `gh`, and a lint pass that keeps the code bash-3.2 compatible.
CI runs the same suite on ubuntu, macOS and Windows.

Design and decisions (Chinese): `docs/architecture.md`, `docs/adr/` (ADR 0001-0012) and
`GLOSSARY.md`.

## License

`wgse-flow` is dual-licensed: you may use it under either the
[MIT license](LICENSE-MIT) or the [Apache License, Version 2.0](LICENSE-APACHE),
whichever you prefer.

Unless you explicitly state otherwise, any contribution intentionally submitted for
inclusion in `wgse-flow` by you, as defined in the Apache-2.0 license, shall be dual
licensed as above, without any additional terms or conditions.
