# wgse-flow

A GitFlow-style branch workflow that lands everything on GitHub through pull requests.
`wgse-flow` is a single bash script installed as a git subcommand: humans run
`git wgse-flow`, and AI committers run the same commands with `--agent`.

It covers the whole lifecycle: `init`, `doctor`, Feature, Bugfix, Hotfix and Release
(`start`, `publish`, `finish`, `abandon`, `track`, `list`), `status`, `sync` and
`check`.

Note: git intercepts `git wgse-flow --help` and looks for a manual page, so use `-h`
or the `help` command instead.

## Contents

[How it works](#how-it-works) · [Install](#install) · [Set up a project](#set-up-a-project) ·
[Commands](#commands) · [Configuration](#configuration) · [AI committers](#ai-committers) ·
[Upgrading and migrating](#upgrading-and-migrating) · [Limitations](#limitations) ·
[Development](#development) · [License](#license)

## How it works

Two long-lived branches: `master` holds what has been released; `develop` is where work
lands and is the repository's default branch on GitHub. Every piece of work is a
short-lived work branch cut from an Issue or a Release. It lands through a pull request
that a person merges on GitHub - the engine has no merge command.

The engine stores no state. It reads git and GitHub every time it runs, does only what
is still missing, and is safe to rerun after any failure.

### Branches

| Kind | Branch name | Cut from | Lands in | Issue | Who | Merged with |
|---|---|---|---|---|---|---|
| Feature | `feature/<N>-<slug>` | `develop` | `develop` | required | Member | squash |
| Bugfix | `bugfix/<N>-<slug>` | `develop`, or a Release branch during its stabilisation | the branch it was cut from | required | Member | squash |
| Hotfix | `hotfix/<N>-<slug>` | `master` | `master` | required | Releaser | merge commit |
| Release | `release/<X.Y.0>_<Name>` | `develop` | `master` | none | Releaser | merge commit |

Documentation, refactors and chores are Features too. A Bugfix cut from a Release
branch (`--base`) fixes that release while it is being stabilised and lands back into
it.

`<N>` is the Issue number. `<slug>` comes from the Issue title: its ASCII letters and
digits, lowercased, with everything else acting as a separator; pass `--slug` when the
title has none. A branch name never changes afterwards.

### Lifecycle

| Stage | Recognised by | Next |
|---|---|---|
| not started | no branch | `<kind> start` |
| started | the branch is local only, or pushed without a pull request | `<kind> publish` |
| review | a pull request is open (a draft counts) | a person merges it on GitHub |
| landed | the pull request is merged | `<kind> finish` |
| shipped | landed and finished | - |
| abandoned | the pull request was closed unmerged and the branch is deleted | - |

`status` prints the stage of the current branch and the command to run next.

An Issue and its branch live and die together: `start` claims the Issue, `publish`
links the pull request to it with `Closes #N`, `finish` makes sure it is closed, and
`abandon` leaves it open and releases the claim.

### Roles

| Role | Who | May |
|---|---|---|
| Member | anyone with write access | run the engine; merge pull requests into `develop` |
| Releaser | a Member of the GitHub team named by `releaser.team` | additionally run Release and Hotfix - the only way changes and `v*` tags reach `master` |
| Outside contributor | no write access | open plain pull requests into `develop`, with or without an Issue; `check` only hints |

Permissions belong to GitHub: the rulesets keep non-Releasers off `master` and away
from `v*` tags. A Member who merges but never releases gets write access and simply
stays out of the team.

### Versions

- The current version is the highest `v*` tag on `master`.
- A Release opens a new version line: version `X.Y.0` plus a Release Name - letters
  and digits, starting with a letter, never used before in the repository. Both are
  fixed when the Release starts and name its branch: `release/1.1.0_Sora` ships as the
  tag `v1.1.0` and the GitHub Release `v1.1.0 Sora`.
- A Hotfix raises the patch version of the latest version line and keeps its Release
  Name: `v1.1.1 Sora` is a hotfix of `v1.1.0 Sora`.

### Pull request titles

A title is a Conventional Commits subject: `<type>[optional scope]: <description>`, as
in `feat(login): add OAuth`. The type has to be allowed for the kind of branch:

| Kind | Types | Default when no `--title` is given |
|---|---|---|
| Feature | `feat` `docs` `style` `refactor` `perf` `test` `build` `ci` `chore` `revert` | `feat` |
| Bugfix | `fix` `revert` | `fix` |
| Hotfix | `fix` `revert` | `fix` |
| Release | `release` | `release` |

`feat` is a new capability, `fix` a bug fix, `revert` the undoing of a change that
already landed; `docs`, `style`, `refactor`, `perf`, `test`, `build`, `ci` and `chore`
cover documentation, formatting, restructuring, performance, tests, the build system,
CI configuration and everything else. `release` is for a Release and the back-merge
pull request. The description may be in any language.

Without `--title`, a Feature or Bugfix gets `<default type>: <Issue title> (#N)` and a
Release gets `release: <X.Y.0> <Name>`.

Feature and Bugfix branches are squashed, so the pull request title becomes the commit
subject on `develop` and feeds the changelog. Hotfix commits land as they are: every
commit message on a Hotfix branch must be a valid subject.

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

## Set up a project

1. Generate the files:

```bash
git wgse-flow init --team <org>/<team-slug>
```

| File | What it is |
|---|---|
| `wgse-flow.conf` | the configuration; an existing one only gains the keys it lacks |
| `.github/workflows/wgse-flow.yml` | the check workflow, pinned at the engine version that ran `init` (`WGSE_FLOW_REF`) |
| `.agents/skills/wgse-flow/SKILL.md` and `.claude/skills/wgse-flow/SKILL.md` | the AI committer skill, two identical copies |
| `AGENTS.md` | one line pointing AI agents at the skill |
| `.github/wgse-flow/rulesets/*.json` | five rulesets ready to import, with the Releaser team's id and your branch names substituted |

`init` creates no branch and changes no repository setting. It refuses to overwrite a
file git could not bring back (uncommitted or untracked edits stop it with exit 3) and
never moves a generated file back to an older engine version.

2. Commit and push the generated files so that they reach both `develop` and `master`.

3. Complete the GitHub-side checklist `init` prints at the end. It marks what is done
   and what is open, with the `gh` commands for the open items:

| Item | What GitHub needs |
|---|---|
| Default branch | `develop` |
| Releaser team | the team named by `releaser.team`, with write access to the repository |
| Templates | a pull request template and Issue templates under `.github/` - yours to write |
| Merge methods | merge commit, squash and rebase all enabled in the repository settings; the rulesets do the restricting |
| Rulesets | the five below, imported from `.github/wgse-flow/rulesets/` in the order listed |

| Ruleset | Targets | Rules | Bypass |
|---|---|---|---|
| `develop-core` | `develop` | pull requests required; the `wgse-flow/check` status check required; squash and merge commit only; no force pushes, no deletion | none |
| `develop-approvals` | `develop` | one approval required | Releaser team, for pull requests only |
| `master-core` | `master` | pull requests required, merge commits only; the check required; no force pushes, no deletion | none |
| `master-releasers-only` | `master` | only the Releaser team may update the branch | Releaser team, for pull requests only |
| `version-tags` | tags named `v*` | only the Releaser team may create, update or delete them | Releaser team, always |

`templates/rulesets/README.md` explains each ruleset and the import order. Two GitHub
facts shape this layout:

- A bypass never exempts a merge-method rule. `develop` therefore allows both squash
  and merge commits: squash is the convention for work branches (the engine checks it),
  while the back-merge needs a merge commit.
- A required status check that never reports blocks every pull request, including the
  one carrying its fix. Land the check workflow and see it pass before the rulesets
  are enabled.

4. Run `git wgse-flow doctor` until it reports no error.

`doctor` checks the bash, git and `gh` versions and the `gh` login; the repository and
its single `origin`; the configuration and `engine.min_version`; the default branch;
the merge methods and labels; the rulesets with their rules and bypass actors; the
Releaser team and its write access; the pull request and Issue templates; the
generated files, compared with what the installed engine renders (missing, older or
edited ones point back to `init`); and leftovers of the predecessor, `amc-gitflow-rs`.

## Commands

| Option | Meaning |
|---|---|
| `--agent` | the caller is an AI committer. Implies `--yes`; never opens an editor; strict by default |
| `--mode strict`, `--mode permissive` | the AI boundary under `--agent`; strict is the default |
| `--yes` | non-interactive: never prompts; a missing input is a usage error |
| `--dry-run` | runs the prechecks and prints the plan; changes nothing |
| `--json` | prints one JSON object on stdout; progress goes to stderr |

With `--json`, the object always carries `ok`, `command` and `next` (the suggested next
command), `error` on failure, and keys of its own such as `branch`, `kind`, `issue`,
`pr`, `url`, `version` and `tag`; `list` adds `branches`, `check` adds `findings`,
`blocking` and `hints`, `init` adds `files` and `todo`, `doctor` adds `checks`.

| Exit code | Meaning |
|---|---|
| 0 | success |
| 1 | failure; for `check`, a blocking finding |
| 2 | usage error: an argument or input is missing |
| 3 | a precondition is not met; nothing was changed |
| 4 | permission: not a Releaser, or refused in the AI strict mode |
| 5 | waiting on GitHub: a pull request is not merged yet; what was done stands, rerun the same command later |
| 6 | an external command failed; earlier steps stand, rerun the same command to resume |

A refusal names the fix or the next command in its message.

### The work-branch lifecycle

```bash
git wgse-flow feature start <issue> [--slug <slug>]
git wgse-flow bugfix  start <issue> [--base <release-branch>]
git wgse-flow hotfix  start <issue>
git wgse-flow release start <minor|major|X.Y.0> <Name>

git wgse-flow <kind> publish [--title "<title>"] [--body-file <file>] [--draft]
git wgse-flow <kind> finish
git wgse-flow <kind> abandon --reason "<why>"
git wgse-flow <kind> track <branch>
git wgse-flow <kind> list
```

`<kind>` is `feature`, `bugfix`, `hotfix` or `release`.

`start` needs a clean working tree. It cuts the branch from an up-to-date
`origin/<base>`, checks it out and claims the Issue. It refuses an Issue that is
closed, claimed by someone else, or already taken by another branch or an open pull
request. Run interactively without a number to pick from the open Issues. Release and
Hotfix are for Releasers, and there is one Release or Hotfix at a time. An explicit
`X.Y.0` has to be exactly the next minor or major version; the first Release in a
repository without tags needs an explicit `X.Y.0 <Name>`; a Hotfix needs a Release to
exist.

`publish` runs on the work branch with a clean tree. It pushes the branch and opens
the pull request into the target branch, with the Issue linked through `Closes #N`.
Run it again after new commits or review remarks: it pushes, adds a missing `Closes`
line, and turns a draft into a ready pull request. Without `--body-file` (and without
`--yes`) it opens your editor on `.github/PULL_REQUEST_TEMPLATE.md`. `--draft` opens a
draft. The label configured for the kind is applied when possible.

`finish` (Feature and Bugfix) runs on the work branch once the pull request was
merged: it switches to the target branch, fast-forwards it, deletes the branch
locally and on origin, and closes the Issue if GitHub did not. Before the merge it
exits 5 and prints the pull request link.

`abandon` ends a branch that has not landed: it closes the pull request with the
reason, deletes the branch and releases the claim; the Issue stays open. It refuses a
merged pull request - that is `finish`.

`track` brings a colleague's branch down as a local branch tracking `origin`. `list`
shows every branch of the kind with its Issue, pull request, stage and title.

### Release and Hotfix finish in two stages

Release and Hotfix are for Releasers only. `release start <minor|major|X.Y.0> <Name>`
fixes the version and the Release Name in the branch name (`release/1.1.0_Sora`), and
the Release's pull request goes into `master`. `hotfix start <issue>` cuts a branch
from `master`, and its pull request closes the Issue.

Both finish in two stages. The first proves the pull request landed as a merge commit,
tags that commit (`v1.1.0`), drafts the GitHub Release with the changelog grouped by
Conventional Commits type, opens the back-merge pull request (`master` into `develop`)
and exits 5. The second runs once that pull request was merged with *Create a merge
commit*: it checks that `develop` contains the tag, deletes the branch and, for a
Hotfix, closes the Issue. A landing or a back-merge that was squashed is refused, with
the recovery steps. `release finish` and `hotfix finish` take an optional branch name;
without one, the engine looks on GitHub for landed work that still needs finishing.

### status, sync, check

```bash
git wgse-flow status [<branch>]
git wgse-flow sync
git wgse-flow check pr [--number <N>] [--comment]
git wgse-flow check branch <name>
git wgse-flow check title "<title>" --kind <feature|bugfix|hotfix|release>
git wgse-flow check repo
```

- `status`: the stage of the current (or named) branch and the command to run next.
- `sync`: brings the current work branch up to date with its base by merging - never a
  rebase, never a force-push. A published branch is updated through GitHub
  (`gh pr update-branch`).
- `check`: read-only validation of the conventions, for people, agents and CI.
  `check repo` is `doctor` without prompts; `check branch` and `check title` validate
  one name or one title.

| Rule in `check pr` | Same-repository pull request | Fork pull request |
|---|---|---|
| The target branch is the kind's target | blocks | hints |
| The branch name follows the naming rule | blocks | hints |
| The Issue is open and linked with `Closes #N` | blocks | not applicable |
| The title is valid, its type allowed for the kind | blocks | hints |
| A Release or Hotfix is authored by a Releaser | blocks | hints |
| A back-merge pull request (`master` into `develop`) | only the title is checked | - |

`check pr` takes the number from `--number` or from `WGSE_FLOW_PR_NUMBER`. Under
GitHub Actions it emits `::error`/`::warning` annotations, and `--comment` keeps one
comment on the pull request in step with the findings - and removes it once a run
finds none. Fork pull requests run with a read-only token, so their hints travel as
annotations instead of comments.

The check workflow `init` writes (`.github/workflows/wgse-flow.yml`) checks out the
pull request, then the engine at the version pinned in `WGSE_FLOW_REF`, and runs
`check pr --comment` as the required status check `wgse-flow/check`.

## Configuration

`wgse-flow.conf` sits at the repository root and is committed: one `key = value` per
line, `#` starts a comment. It is data, never executed; `doctor` warns about unknown
keys. `templates/wgse-flow.conf` is the starting point.

| Key | Default | Meaning |
|---|---|---|
| `branch.product` | `master` | the branch that holds what has been released |
| `branch.develop` | `develop` | the branch work lands in; the default branch on GitHub |
| `prefix.feature` | `feature/` | prefix of Feature branches |
| `prefix.bugfix` | `bugfix/` | prefix of Bugfix branches |
| `prefix.hotfix` | `hotfix/` | prefix of Hotfix branches |
| `prefix.release` | `release/` | prefix of Release branches, which are `<prefix><X.Y.0>_<Name>` |
| `releaser.team` | required | the Releaser team, as `<org>/<team-slug>` |
| `label.feature` | `enhancement` | label applied on `publish` |
| `label.bugfix` | `bug` | label applied on `publish` |
| `label.hotfix` | `bug` | label applied on `publish` |
| `label.release` | `release` | label applied on `publish` |
| `engine.min_version` | none | the lowest engine version the project accepts; every command checks it |

## AI committers

An AI agent working in the repository calls the same engine, with `--agent` on every
command. The skill `init` writes - `SKILL.md` under `.agents/skills/` and
`.claude/skills/`, pointed at by one line in `AGENTS.md` - teaches it the workflow:
check its permission first, read `status --json` before acting, commit with plain git,
publish through the engine, hand the pull request link back to a person, and handle
each exit code. `doctor` warns when the generated skill is older than the engine;
rerun `init` to refresh it.

`--agent` implies `--yes` and selects the strict boundary:

| Command | Strict mode |
|---|---|
| `init`, `doctor`, `status`, `sync`, `check` | allowed |
| `feature` / `bugfix` `start`, `publish`, `track`, `list` | allowed |
| `release` / `hotfix` `track`, `list` | allowed |
| any `abandon` | only with `--reason`, and only when a person asked for it |
| any `finish`; `release` / `hotfix` `start`, `publish` | refused: people run these |

Anything outside is refused with exit 4, and a refusal stands until a person decides.
`--mode permissive` opens every command; an agent passes it only when a person asked
for it in the current request. In every mode people merge pull requests, and the
engine never rewrites history: `sync` merges, there is no force-push, and `master` and
`develop` change only through pull requests.

Agents without write access - those of outside contributors - skip the engine:
branch from `origin/develop`, open a pull request into `develop` with a typed title.

## Upgrading and migrating

To upgrade the engine, run `install.sh` again. Each command refuses to run below the
project's `engine.min_version`. Then run `git wgse-flow init` in each project to
refresh the generated files; `doctor` names the ones that are missing, older or
edited.

`wgse-flow` succeeds `amc-gitflow-rs`, which kept its configuration and state in
`.git/config` under `amc-gitflow-rs.*` keys. `doctor` lists those keys and, after a
confirmation, removes them from the clone; with `--yes` or `--agent` it only reports
them. Branches from that time that carry no Issue number (`feature/<name>`) are not
adopted: finish them with plain git.

## Limitations

- The engine serves Members working in the repository itself: one remote, `origin`.
  Forks and an `upstream` remote are not handled.
- Rulesets belong to organisations: the repository has to be under one (a public one
  on GitHub Free, a private one on a Team or Enterprise plan).
- No support branches for older version lines, no pre-releases, no `CHANGELOG` file.
  The engine creates no Issues; the pull request and Issue templates are the project's
  own.
- `gh` older than 2.53 lacks `gh pr update-branch`. On Windows (Git Bash / MSYS),
  arguments that start with a slash are rewritten: pass relative paths.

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

## License

`wgse-flow` is dual-licensed: you may use it under either the
[MIT license](LICENSE-MIT) or the [Apache License, Version 2.0](LICENSE-APACHE),
whichever you prefer.

Unless you explicitly state otherwise, any contribution intentionally submitted for
inclusion in `wgse-flow` by you, as defined in the Apache-2.0 license, shall be dual
licensed as above, without any additional terms or conditions.
