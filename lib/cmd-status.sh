#!/usr/bin/env bash
# cmd-status.sh - `git wgse-flow status [BRANCH]`: where a work branch is and what to do
# next. This is the command AI committers call most; everything it reports is derived
# from git and GitHub on the spot.

wf_cmd_status() {
  # shellcheck source=gh.sh disable=SC1090
  . "$WF_HOME/lib/gh.sh"
  # shellcheck source=work.sh disable=SC1090
  . "$WF_HOME/lib/work.sh"
  wf_find_root || wf_fail "$WF_EXIT_PRECHECK" "not inside a git repository"
  local rc=0
  wf_config_load || rc=$?
  [[ $rc -eq 0 ]] || wf_fail "$WF_EXIT_PRECHECK" "$(wf_config_path) is missing or malformed; run 'git wgse-flow init'"
  [[ "${2:-}" == "" ]] || wf_fail "$WF_EXIT_USAGE" "status takes at most one branch name"
  wf_gh_require

  local branch="${1:-}"
  if [[ -z "$branch" ]]; then
    branch=$(wf_current_branch) || wf_fail "$WF_EXIT_PRECHECK" "not on a branch (detached HEAD); pass a branch name"
  fi
  wf_branch_meta "$branch" || wf_fail "$WF_EXIT_PRECHECK" "$branch is not a work branch"
  local kind=$WM_KIND
  wf_step "fetch origin" git fetch --prune origin
  wf_stage "$kind" "$branch"
  wf_base_of "$kind" "$branch"
  local base=${PR_BASE:-$WF_BASE}
  local nxt
  nxt=$(wf_stage_next "$kind" "$branch")

  wf_result branch "$branch"
  wf_result kind "$kind"
  wf_result stage "$WF_STAGE"
  wf_result base "$base"
  wf_result issue "${WM_ISSUE:-}"
  wf_result pr "${PR_NUMBER:-}"
  wf_result next "$nxt"
  if wf_issue "${WM_ISSUE:-}" 2>/dev/null; then
    wf_result issueState "$ISSUE_STATE"
  fi

  if [[ $WF_JSON -eq 1 ]]; then
    wf_finish "status: $branch = $(wf_stage_label)"
  fi
  printf 'branch:   %s (%s)\n' "$branch" "$kind"
  printf 'base:     %s\n' "$base"
  if [[ -n "${WM_ISSUE:-}" ]]; then
    printf 'issue:    #%s %s (%s)\n' "$WM_ISSUE" "${ISSUE_TITLE:-}" "${ISSUE_STATE:-unknown}"
  else
    printf 'issue:    none\n'
  fi
  if [[ -n "${PR_NUMBER:-}" ]]; then
    printf 'pr:       #%s %s%s  %s\n' "$PR_NUMBER" "$PR_STATE" "$([[ $PR_DRAFT == true ]] && printf ' (draft)')" "$PR_URL"
  else
    printf 'pr:       none\n'
  fi
  printf 'stage:    %s\n' "$(wf_stage_label)"
  printf 'next:     %s\n' "$nxt"
  wf_finish "status: $branch = $(wf_stage_label)"
}
