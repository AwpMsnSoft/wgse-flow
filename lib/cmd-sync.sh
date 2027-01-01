#!/usr/bin/env bash
# cmd-sync.sh - `git wgse-flow sync`: bring the current work branch up to its base
# branch. Published branches go through GitHub (`gh pr update-branch`); unpublished
# branches merge origin's base locally. The engine never rebases and never force-pushes.

wf_cmd_sync() {
  # shellcheck source=gh.sh disable=SC1090
  . "$WF_HOME/lib/gh.sh"
  # shellcheck source=work.sh disable=SC1090
  . "$WF_HOME/lib/work.sh"
  wf_find_root || wf_fail "$WF_EXIT_PRECHECK" "not inside a git repository"
  local rc=0
  wf_config_load || rc=$?
  [[ $rc -eq 0 ]] || wf_fail "$WF_EXIT_PRECHECK" "$(wf_config_path) is missing or malformed; run 'git wgse-flow init'"
  [[ $# -eq 0 ]] || wf_fail "$WF_EXIT_USAGE" "sync takes no arguments"
  wf_precheck "working tree clean" wf_assert_clean
  wf_gh_require
  local branch
  branch=$(wf_current_branch) || wf_fail "$WF_EXIT_PRECHECK" "not on a branch (detached HEAD)"
  wf_branch_meta "$branch" || wf_fail "$WF_EXIT_PRECHECK" "$branch is not a work branch"
  wf_step "fetch origin" git fetch --prune origin

  wf_result branch "$branch"
  if wf_pr_for_branch "$branch" && [[ "$PR_STATE" == "OPEN" ]]; then
    wf_result pr "$PR_NUMBER"
    wf_step "update the PR branch from its base on GitHub" gh pr update-branch "$PR_NUMBER"
    wf_next "wait for CI, then merge the PR on GitHub"
    wf_finish "synced $branch through PR #$PR_NUMBER"
  fi
  wf_base_of "$WM_KIND" "$branch"
  wf_result base "$WF_BASE"
  wf_step "merge origin/$WF_BASE into $branch" wf_sync_merge_step "$WF_BASE"
  wf_next "git wgse-flow $WM_KIND publish"
  wf_finish "synced $branch with origin/$WF_BASE"
}

wf_sync_merge_step() { # BASE
  git merge "origin/$1" || {
    git merge --abort >/dev/null 2>&1 || true
    echo "merging origin/$1 into the branch conflicts; resolve the conflict in a merge commit" \
      "and run sync again" >&2
    return 1
  }
}
