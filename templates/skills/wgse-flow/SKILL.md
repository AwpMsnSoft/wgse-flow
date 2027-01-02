---
name: wgse-flow
description: Git workflow of this repository. Use before any branch, commit, pull request or release - starting, syncing or abandoning work, publishing a pull request, writing a commit message or a pull request title and body, and whenever a `git wgse-flow` command fails.
metadata:
  wgse-flow-version: "WGSE_FLOW_VERSION_PLACEHOLDER"
---

# wgse-flow for an AI Committer

`git wgse-flow` is the Engine. It owns every lifecycle step of a piece of work - start,
publish, finish, abandon - and keeps no state: each command reads git and GitHub, does
only what is still missing, and is safe to rerun. You produce the content (code, commit
messages, the pull request title and body) and call the Engine for everything else.
People merge pull requests on GitHub.

## 1. Who you are

Before the first git command of a task, run:

```bash
gh repo view --json viewerPermission --jq .viewerPermission
```

- `ADMIN`, `MAINTAIN` or `WRITE`: you are a Member. Follow sections 2 to 6.
- Anything else: you are an outside contributor. Read section 7 and skip the Engine.

## 2. Start from the state, never from an assumption

Run `git wgse-flow --agent --yes status --json`. It prints the stage of the current
branch and the suggested move in `next`:

| `stage` | Meaning | Your move |
|---|---|---|
| `started` | the branch exists, no pull request yet | keep working, then publish (section 4) |
| `review` | a pull request is open | address the review remarks, then publish again |
| `landed` | the pull request is merged | stop: the human runs `finish` |

Anything else is not a branch to work on; report and ask. To pick up a branch that
exists on origin only: `git wgse-flow --agent --yes feature track <branch>`.

When `status` answers "not a work branch" (exit 3), start one from an Issue:

```bash
git wgse-flow --agent --yes feature start <issue>
git wgse-flow --agent --yes bugfix start <issue>
```

The Engine cuts `<prefix><issue>-<slug>` from `develop` and claims the Issue. The Issue
must exist and be open; the Engine never creates one, so ask for its number. For a
release in its stabilisation period: `bugfix start <issue> --base <release-branch>`.
Done when the command exits 0 with the branch checked out.

## 3. Work and commit

Commit on the work branch with plain `git commit`: a commit is content, not a lifecycle
step. Leave the working tree clean before the next Engine call - every command refuses
a dirty tree (exit 3).

Write commit messages as `<type>: <subject>`. On a Feature or Bugfix branch only the
pull request title lands in history (the branch is squashed), so commit messages there
are for your reviewers. On a Hotfix branch every commit message must be a valid
Conventional Commits subject, because those commits land as they are.

## 4. Publish

The pull request title is `<type>: <description>` with an optional scope, as in
`feat(login): add OAuth`. Pick the type for the branch's kind:

| Kind | Types | Default |
|---|---|---|
| Feature | `feat` `docs` `style` `refactor` `perf` `test` `build` `ci` `chore` `revert` | `feat` |
| Bugfix | `fix` `revert` | `fix` |

Pass `--title` when the type is not the default; without it the Engine uses the default
type and the Issue title. Check a title before publishing:
`git wgse-flow --agent --yes check title "<title>" --kind <feature|bugfix>`.

Fill in the pull request body from `.github/PULL_REQUEST_TEMPLATE.md` and write it to a
file outside the work tree (an untracked file makes the tree dirty):

```bash
git wgse-flow --agent --yes feature publish --title "<type>: <description>" --body-file <file>
git wgse-flow --agent --yes bugfix publish --body-file <file>
```

The Engine pushes the branch, opens the pull request into the Target Branch and adds
`Closes #<issue>`. Done when the command exits 0: its JSON carries `url`. Hand the URL
to the human and stop there - merging and `finish` are theirs. After review remarks:
commit, then publish again.

## 5. Boundaries

Strict mode is the default under `--agent`; the Engine refuses anything outside it with
exit 4. A refusal is an answer: report it to the human. `--agent` goes on every call,
including the one after a refusal - the refusal stands until the human decides.

| Command | Strict mode |
|---|---|
| `init`, `doctor`, `status`, `sync`, `check` | allowed |
| `feature` / `bugfix` `start`, `publish`, `track`, `list` | allowed |
| `release` / `hotfix` `track`, `list` | allowed |
| any `abandon` | only with `--reason "<why>"`, and only when the human asked for it in this request |
| any `finish`; `release` / `hotfix` `start`, `publish` | human only (Releasers only) |

`--mode permissive` opens every command, and you pass it only when the human asked for
it in the current request.

In every mode:

- People merge pull requests. Hand over the link.
- `sync` brings a branch up to date by merging its base. History stays as it is: no
  rewriting, no force-push.
- Commits belong on work branches. `master` and `develop` change only through pull
  requests.

## 6. When a command fails

| Exit code | Meaning | What you do |
|---|---|---|
| 0 | done | carry on |
| 1 | failed; for `check`, a blocking finding | fix what the message names |
| 2 | usage error | correct the command line |
| 3 | a precondition is missing; nothing was changed | fix what the message names, or report it when the fix is not yours |
| 4 | refused (section 5) | stop and report |
| 5 | waiting on GitHub: a pull request is not merged | report the link; there is nothing to retry |
| 6 | an external command failed; earlier steps stand | rerun the same command: it resumes |

Nothing gets retried blindly: on 4 and 5 report to the human; on 3 only once the named
precondition holds. `--dry-run` runs the prechecks and prints the plan without changing
anything.

## 7. Outside contributors

With less than write access, leave the Engine alone: this is the one case where plain
git and `gh` are the workflow. Branch from `origin/develop`, open the pull request into
`develop`, and give it a `<type>: <description>` title. The repository's
`wgse-flow/check` answers with hints and never blocks outside contributors.

## 8. When the Engine is missing

`git wgse-flow --version` failing means it is not installed:

```bash
git clone --depth 1 https://github.com/AwpMsnSoft/wgse-flow "$HOME/.wgse-flow-src" && "$HOME/.wgse-flow-src/install.sh"
```

`install.sh` copies it to `~/.wgse-flow` and prints the PATH line; it takes effect in a new shell.
