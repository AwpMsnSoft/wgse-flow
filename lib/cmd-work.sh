#!/usr/bin/env bash
# cmd-work.sh - the lifecycle of work branches. Feature and Bugfix run here; Release and
# Hotfix share start/publish/abandon/track/list with them and get their own start and the
# two-stage finish from lib/release.sh. Every command derives its state from git and
# GitHub (gh.sh, work.sh, release.sh); nothing is stored.

wf_work_load() {
  # shellcheck source=gh.sh disable=SC1090
  . "$WF_HOME/lib/gh.sh"
  # shellcheck source=work.sh disable=SC1090
  . "$WF_HOME/lib/work.sh"
  # shellcheck source=release.sh disable=SC1090
  . "$WF_HOME/lib/release.sh"
}

wf_cmd_work() {
  local kind=$1 sub=$2; shift 2
  case $kind in feature|bugfix|hotfix|release) ;; *)
    wf_fail "$WF_EXIT_USAGE" "unknown work kind '$kind' (feature, bugfix, hotfix, release)" ;;
  esac
  wf_work_load
  wf_find_root || wf_fail "$WF_EXIT_PRECHECK" "not inside a git repository"
  local rc=0
  wf_config_load || rc=$?
  [[ $rc -eq 0 ]] || wf_fail "$WF_EXIT_PRECHECK" "$(wf_config_path) is missing or malformed; run 'git wgse-flow init'${WF_LAST_ERR:+ ($WF_LAST_ERR)}"
  case $sub in
    start)
      if [[ "$kind" == release ]]; then wf_release_start "$@"; else wf_work_start "$kind" "$@"; fi ;;
    publish) wf_work_publish "$kind" "$@" ;;
    finish)
      if [[ "$kind" == feature || "$kind" == bugfix ]]; then wf_work_finish "$kind" "$@"; else wf_ship_finish "$kind" "$@"; fi ;;
    abandon) wf_work_abandon "$kind" "$@" ;;
    track)   wf_work_track   "$@" ;;
    list)    wf_work_list    "$kind" "$@" ;;
    *) wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow $kind start|publish|finish|abandon|track|list" ;;
  esac
}

# ---- shared steps (idempotent; wf_step prints the plan under --dry-run) --------

wf_branch_create_step() { # BRANCH BASE
  wf_local_has "$1" && return 0
  wf_remote_has "$1" && return 0
  git branch "$1" "origin/$2"
}

wf_checkout_step() { # BRANCH
  [[ "$(wf_current_branch)" == "$1" ]] && return 0
  git checkout -q "$1"
}

wf_ff_step() { # BRANCH: fast-forward the local branch to origin's tip.
  git merge -q --ff-only "origin/$1"
}

wf_delete_local_step() { # BRANCH
  wf_local_has "$1" || return 0
  git branch -D "$1"
}

wf_delete_remote_step() { # BRANCH
  wf_remote_has "$1" || return 0
  git push -q origin --delete "$1"
}

wf_claim_step() { # ISSUE ASSIGNEES
  case ",$2," in *",$WF_GH_USER,"*) return 0 ;; esac
  if ! gh issue edit "$1" --add-assignee @me >/dev/null 2>&1; then
    wf_warn "could not claim issue #$1 (assignment refused); continuing without the claim"
  fi
}

# ---- start ---------------------------------------------------------------------

wf_work_start() {
  local kind=$1; shift
  local issue="" slug="" base="" a
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      --slug)   slug=${2:-}; shift 2 ;;
      --slug=*) slug=${a#--slug=}; shift ;;
      --base)   base=${2:-}; shift 2 ;;
      --base=*) base=${a#--base=}; shift ;;
      -h|--help) WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow $kind start [<issue>] [--slug <slug>]${kind:+ }"; exit 0 ;;
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for $kind start" ;;
      *) [[ -z "$issue" ]] || wf_fail "$WF_EXIT_USAGE" "start takes one issue number"; issue=$a; shift ;;
    esac
  done
  [[ "$kind" == bugfix || -z "$base" ]] || wf_fail "$WF_EXIT_USAGE" "--base applies to bugfix only"
  [[ "$issue" =~ ^[0-9]+$ ]] || issue=""

  wf_precheck "working tree clean" wf_assert_clean
  wf_precheck "engine version" wf_assert_engine_version
  wf_gh_require
  wf_user_require
  if [[ "$kind" == hotfix ]]; then
    wf_require_releaser "$kind start"
    wf_fetch_all   # the Version a hotfix closes comes from the tags on the Product Branch
    wf_precheck "a Release exists to hotfix (a vX.Y.Z tag on $(wf_cfg branch.product))" wf_product_has_tag
  fi

  if [[ -z "$issue" ]]; then
    if [[ $WF_YES -eq 1 || ! -t 0 ]]; then
      wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow $kind start <issue-number> [--slug <slug>]$( [[ $kind == bugfix ]] && printf ' [--base <release-branch>]' )"
    fi
    wf_log "open issues:"
    wf_issue_rows | while IFS=$'\t' read -r n t as; do wf_log "  #${n}  ${t}  [${as:-unassigned}]"; done
    local choice=""
    printf 'issue number: ' >&2
    IFS= read -r choice || wf_fail "$WF_EXIT_USAGE" "no issue given"
    [[ "$choice" =~ ^[0-9]+$ ]] || wf_fail "$WF_EXIT_USAGE" "'$choice' is not an issue number"
    issue=$choice
  fi

  wf_issue "$issue" || wf_fail "$WF_EXIT_PRECHECK" "issue #$issue does not exist in this repository"
  [[ "$ISSUE_STATE" == "OPEN" ]] || wf_fail "$WF_EXIT_PRECHECK" "issue #$issue is $ISSUE_STATE, not open"
  if [[ -n "$ISSUE_ASSIGNEES" ]]; then
    case ",$ISSUE_ASSIGNEES," in
      *",$WF_GH_USER,"*) ;;
      *) wf_fail "$WF_EXIT_PRECHECK" "issue #$issue is already claimed by $ISSUE_ASSIGNEES" ;;
    esac
  fi
  wf_precheck "issue #$issue is not claimed elsewhere" wf_issue_claimed_elsewhere "$issue"

  [[ -n "$slug" ]] || slug=$(slug_from_title "$ISSUE_TITLE" 2>/dev/null) || slug=""
  [[ -n "$slug" ]] || wf_fail "$WF_EXIT_USAGE" "the issue title has no ASCII letters or digits; pass --slug <slug>"
  slug_ok "$slug" || wf_fail "$WF_EXIT_USAGE" "invalid slug '$slug' (lowercase letters and digits, single hyphens)"
  local branch="$(wf_cfg "prefix.$kind")${issue}-${slug}"

  if wf_local_has "$branch" || wf_remote_has "$branch"; then
    wf_fail "$WF_EXIT_PRECHECK" "branch $branch already exists"
  fi
  if [[ -n "$base" ]]; then
    [[ "$base" == "$(wf_cfg prefix.release)"* ]] || wf_fail "$WF_EXIT_USAGE" "--base must be a release branch (starts with $(wf_cfg prefix.release))"
    wf_remote_has "$base" || wf_fail "$WF_EXIT_PRECHECK" "base branch $base does not exist on origin"
    WF_BASE=$base
  else
    WF_BASE=$(wf_cfg branch.develop)
    [[ "$kind" != hotfix ]] || WF_BASE=$(wf_cfg branch.product)
  fi

  wf_next "git wgse-flow $kind publish"
  wf_result branch "$branch"
  wf_result kind "$kind"
  wf_result issue "$issue"
  wf_result base "$WF_BASE"
  wf_step "fetch origin" git fetch --prune origin
  wf_step "create $branch from origin/$WF_BASE" wf_branch_create_step "$branch" "$WF_BASE"
  wf_step "check out $branch" git checkout -q "$branch"
  wf_step "claim issue #$issue for $WF_GH_USER" wf_claim_step "$issue" "$ISSUE_ASSIGNEES"
  wf_finish "started $branch from $WF_BASE (issue #$issue)"
}

# ---- publish --------------------------------------------------------------------

wf_work_publish() {
  local kind=$1; shift
  local title="" body_file="" draft=0 a
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      --title)    title=${2:-}; shift 2 ;;
      --title=*)  title=${a#--title=}; shift ;;
      --body-file) body_file=${2:-}; shift 2 ;;
      --body-file=*) body_file=${a#--body-file=}; shift ;;
      --draft)    draft=1; shift ;;
      -h|--help)  WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow $kind publish [--title <t>] [--body-file <f>] [--draft]"; exit 0 ;;
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for $kind publish" ;;
      *) wf_fail "$WF_EXIT_USAGE" "publish takes no positional arguments" ;;
    esac
  done

  wf_precheck "working tree clean" wf_assert_clean
  wf_precheck "engine version" wf_assert_engine_version
  wf_gh_require
  case $kind in release|hotfix) wf_require_releaser "$kind publish" ;; esac
  local branch
  branch=$(wf_current_branch) || wf_fail "$WF_EXIT_PRECHECK" "not on a branch (detached HEAD)"
  wf_branch_meta "$branch" || wf_fail "$WF_EXIT_PRECHECK" "$branch is not a work branch"
  [[ "$WM_KIND" == "$kind" ]] || wf_fail "$WF_EXIT_PRECHECK" "$branch is a $WM_KIND branch; run '$WM_KIND publish' instead"
  if [[ "$kind" != release ]]; then
    [[ -n "$WM_ISSUE" ]] || wf_fail "$WF_EXIT_PRECHECK" "$branch carries no issue number (use start)"
  fi
  wf_step "fetch origin" git fetch --prune origin

  wf_base_of "$kind" "$branch"
  local have_pr=0
  if wf_pr_for_branch "$branch"; then
    case $PR_STATE in
      MERGED) wf_fail "$WF_EXIT_PRECHECK" "the PR for $branch is already merged; run '$kind finish'" ;;
      OPEN)   have_pr=1; WF_BASE=$PR_BASE ;;
      *)      wf_warn "the previous PR #$PR_NUMBER was closed; a new one will be opened" ;;
    esac
  fi
  # keep the local branch level with origin (sync may have moved it through GitHub)
  if wf_remote_has "$branch"; then
    if git merge-base --is-ancestor "$branch" "origin/$branch" 2>/dev/null; then
      wf_step "fast-forward $branch to origin" wf_ff_step "$branch"
    elif ! git merge-base --is-ancestor "origin/$branch" "$branch" 2>/dev/null; then
      wf_fail "$WF_EXIT_PRECHECK" "$branch and origin/$branch have diverged; merge origin/$branch in by hand and publish again"
    fi
  fi
  local ahead
  ahead=$(git rev-list --count "origin/$WF_BASE..$branch" 2>/dev/null) || wf_fail "$WF_EXIT_PRECHECK" "origin/$WF_BASE does not exist"
  [[ "$ahead" -ge 1 ]] || wf_fail "$WF_EXIT_PRECHECK" "$branch has no commits ahead of $WF_BASE; nothing to publish"
  if [[ "$kind" == release || "$kind" == hotfix ]]; then
    # master takes one Release or Hotfix at a time (architecture 5.4)
    local other other_n other_b
    other=$(wf_other_open_pr_to_product "$kind" "$branch") || other=""
    if [[ -n "$other" ]]; then
      other_n=${other%%$'\t'*}; other_b=${other#*$'\t'}
      wf_fail "$WF_EXIT_PRECHECK" "PR #$other_n from $other_b is already open into $(wf_cfg branch.product): there can be only one $kind at a time"
    fi
  fi

  wf_result branch "$branch"
  wf_result base "$WF_BASE"

  wf_step "push $branch to origin" git push -u origin "$branch"

  local body="" body_out="" need_close=0
  if [[ $have_pr -eq 0 ]]; then
    if [[ "$kind" == release ]]; then
      [[ -n "$title" ]] || title=$(title_default release "$WM_VERSION $WM_NAME")
    else
      wf_issue "$WM_ISSUE" || ISSUE_TITLE=""
      [[ -n "$title" ]] || title=$(title_default "$kind" "${ISSUE_TITLE:-$WM_SLUG}" "$WM_ISSUE")
    fi
    if [[ -n "$body_file" ]]; then
      [[ -f "$body_file" ]] || wf_fail "$WF_EXIT_USAGE" "--body-file $body_file does not exist"
    elif [[ $WF_YES -eq 1 || ! -t 0 ]]; then
      body_file=""
    else
      body_file=$(wf_edit_body)
    fi
    body_out="$WF_TMPDIR/pr-body.md"
    if [[ -n "$body_file" ]]; then cp "$body_file" "$body_out"; else printf '' > "$body_out"; fi
    if [[ -n "$WM_ISSUE" ]]; then
      wf_closes_present "$(cat "$body_out")" "$WM_ISSUE" || need_close=1
      [[ $need_close -eq 1 ]] && printf '\nCloses #%s\n' "$WM_ISSUE" >> "$body_out"
    fi
    wf_step "open the PR ($WF_BASE <- $branch)" wf_pr_create "$WF_BASE" "$branch" "$title" "$body_out" "$draft"
    wf_result pr "${WF_PR_NUMBER:-unknown}"
    wf_result url "$WF_PR_URL"
    wf_next "wait for the review on GitHub: $WF_PR_URL"
    local lbl
    lbl=$(wf_cfg "label.$kind")
    [[ -n "$lbl" && -n "${WF_PR_NUMBER:-}" ]] || return 0
    if ! gh pr edit "$WF_PR_NUMBER" --add-label "$lbl" >/dev/null 2>&1; then
      wf_warn "label '$lbl' skipped (missing label or no permission)"
    fi
    wf_finish "published $branch as PR #${WF_PR_NUMBER:-?} ($WF_BASE <- $branch)"
  fi

  # updating an existing PR
  body=$(wf_pr_body "$PR_NUMBER")
  if [[ -n "$WM_ISSUE" ]] && ! wf_closes_present "$body" "$WM_ISSUE"; then
    body_out="$WF_TMPDIR/pr-body.md"
    printf '%s\n\nCloses #%s\n' "$body" "$WM_ISSUE" > "$body_out"
    wf_step "add Closes #$WM_ISSUE to the PR body" gh pr edit "$PR_NUMBER" --body-file "$body_out"
  fi
  if [[ "$PR_DRAFT" == "true" && $draft -eq 0 ]]; then
    wf_step "mark PR #$PR_NUMBER ready for review" gh pr ready "$PR_NUMBER"
  fi
  wf_result pr "$PR_NUMBER"
  wf_result url "$PR_URL"
  wf_next "wait for the review on GitHub: $PR_URL"
  wf_finish "updated PR #$PR_NUMBER for $branch"
}

wf_edit_body() {
  local tpl="$WF_ROOT/.github/PULL_REQUEST_TEMPLATE.md"
  local f="$WF_TMPDIR/pr-body.md"
  if [[ -f "$tpl" ]]; then cat "$tpl" > "$f"; else printf '\n' > "$f"; fi
  local editor
  editor=$(git var GIT_EDITOR 2>/dev/null) || editor="vi"
  wf_log "opening the editor for the PR body..."
  sh -c "$editor \"\$@\"" "$editor" "$f" || wf_fail "$WF_EXIT_EXTFAIL" "the editor exited with an error"
  printf '%s\n' "$f"
}

# ---- finish ---------------------------------------------------------------------

wf_work_finish() {
  local kind=$1; shift
  [[ $# -eq 0 ]] || wf_fail "$WF_EXIT_USAGE" "finish takes no arguments"
  wf_precheck "working tree clean" wf_assert_clean
  wf_gh_require
  local branch
  branch=$(wf_current_branch) || wf_fail "$WF_EXIT_PRECHECK" "not on a branch (detached HEAD)"
  wf_branch_meta "$branch" || wf_fail "$WF_EXIT_PRECHECK" "$branch is not a work branch"
  [[ "$WM_KIND" == "$kind" ]] || wf_fail "$WF_EXIT_PRECHECK" "$branch is a $WM_KIND branch; run '$WM_KIND finish' instead"
  [[ -n "$WM_ISSUE" ]] || wf_fail "$WF_EXIT_PRECHECK" "$branch carries no issue number"
  wf_step "fetch origin" git fetch --prune origin

  wf_pr_for_branch "$branch" || wf_fail "$WF_EXIT_PRECHECK" "no pull request for $branch; run '$kind publish' first"
  local target=$PR_BASE
  if [[ "$PR_STATE" != "MERGED" ]]; then
    wf_next "merge $PR_URL on GitHub, then run 'git wgse-flow $kind finish' again"
    wf_result pr "$PR_NUMBER"
    wf_result url "$PR_URL"
    wf_fail "$WF_EXIT_WAIT" "the PR for $branch is not merged yet (state: $PR_STATE): $PR_URL"
  fi

  wf_result branch "$branch"
  wf_result pr "$PR_NUMBER"
  wf_result target "$target"
  wf_step "switch to $target" wf_checkout_step "$target"
  wf_step "fast-forward $target to origin" wf_ff_step "$target"
  wf_step "delete the local $branch" wf_delete_local_step "$branch"
  wf_step "delete origin/$branch" wf_delete_remote_step "$branch"

  if wf_issue "$WM_ISSUE" && [[ "$ISSUE_STATE" != "CLOSED" ]]; then
    wf_step "close issue #$WM_ISSUE" gh issue close "$WM_ISSUE" --comment "Closed by $PR_URL."
  fi
  wf_next "nothing to do: $branch is shipped"
  wf_finish "shipped: $branch (issue #$WM_ISSUE closed, PR #$PR_NUMBER merged into $target)"
}

# ---- abandon --------------------------------------------------------------------

wf_work_abandon() {
  local kind=$1; shift
  local reason="" a
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      --reason) reason=${2:-}; shift 2 ;;
      --reason=*) reason=${a#--reason=}; shift ;;
      -h|--help) WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow $kind abandon --reason <why>"; exit 0 ;;
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for $kind abandon" ;;
      *) wf_fail "$WF_EXIT_USAGE" "abandon takes no positional arguments" ;;
    esac
  done
  if [[ -z "$reason" ]]; then
    if [[ $WF_YES -eq 1 || ! -t 0 ]]; then
      wf_fail "$WF_EXIT_USAGE" "abandon needs a --reason (non-interactive mode)"
    fi
    printf 'reason for abandoning: ' >&2
    IFS= read -r reason || wf_fail "$WF_EXIT_USAGE" "no reason given"
    [[ -n "$reason" ]] || wf_fail "$WF_EXIT_USAGE" "abandon needs a reason"
  fi

  wf_precheck "working tree clean" wf_assert_clean
  wf_gh_require
  wf_user_require
  case $kind in release|hotfix) wf_require_releaser "$kind abandon" ;; esac
  local branch
  branch=$(wf_current_branch) || wf_fail "$WF_EXIT_PRECHECK" "not on a branch (detached HEAD)"
  wf_branch_meta "$branch" || wf_fail "$WF_EXIT_PRECHECK" "$branch is not a work branch"
  [[ "$WM_KIND" == "$kind" ]] || wf_fail "$WF_EXIT_PRECHECK" "$branch is a $WM_KIND branch; run '$WM_KIND abandon' instead"
  wf_step "fetch origin" git fetch --prune origin

  wf_base_of "$kind" "$branch"
  if wf_pr_for_branch "$branch"; then
    [[ "$PR_STATE" == "MERGED" ]] && wf_fail "$WF_EXIT_PRECHECK" "the PR for $branch is already merged; run '$kind finish' instead"
    [[ "$PR_STATE" == "OPEN" ]] && WF_BASE=$PR_BASE
  fi

  wf_result branch "$branch"
  wf_result issue "$WM_ISSUE"
  wf_step "switch to $WF_BASE" wf_checkout_step "$WF_BASE"
  if wf_pr_for_branch "$branch" && [[ "$PR_STATE" == "OPEN" ]]; then
    wf_step "close PR #$PR_NUMBER with the reason" gh pr close "$PR_NUMBER" --comment "$reason"
    wf_result pr "$PR_NUMBER"
  fi
  wf_step "delete the local $branch" wf_delete_local_step "$branch"
  wf_step "delete origin/$branch" wf_delete_remote_step "$branch"
  if [[ -n "$WM_ISSUE" ]] && wf_issue "$WM_ISSUE" && [[ ",$ISSUE_ASSIGNEES," == *",$WF_GH_USER,"* ]]; then
    wf_step "release the claim on issue #$WM_ISSUE" gh issue edit "$WM_ISSUE" --remove-assignee @me
  fi
  wf_next "nothing to do: $branch is abandoned"
  wf_finish "abandoned: $branch ($reason)"
}

# ---- track ----------------------------------------------------------------------

wf_work_track() {
  local branch="" a
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      -h|--help) WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow track <branch>"; exit 0 ;;
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for track" ;;
      *) [[ -z "$branch" ]] || wf_fail "$WF_EXIT_USAGE" "track takes one branch name"; branch=$a; shift ;;
    esac
  done
  [[ -n "$branch" ]] || wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow track <branch>"
  wf_gh_require
  wf_step "fetch origin" git fetch --prune origin
  wf_remote_has "$branch" || wf_fail "$WF_EXIT_PRECHECK" "origin has no branch named $branch"
  wf_local_has "$branch" && wf_fail "$WF_EXIT_PRECHECK" "$branch already exists locally"
  wf_result branch "$branch"
  wf_step "create $branch tracking origin/$branch" git branch "$branch" --track "origin/$branch"
  wf_next "git wgse-flow status $branch"
  wf_finish "tracking $branch"
}

# ---- list -----------------------------------------------------------------------

wf_work_list() {
  local kind=$1; shift
  [[ $# -eq 0 ]] || wf_fail "$WF_EXIT_USAGE" "list takes no arguments"
  wf_gh_require
  wf_step "fetch origin" git fetch --prune origin
  local names="" rows="" out="[" name sep="" issue label seen="" prs_open
  names=$(wf_branch_names "$kind")
  prs_open=$(wf_pr_open_rows)

  emit_row() { # BRANCH ISSUE PR STAGE PRSTATE TITLE AUTHOR
    local b=$1 i=$2 p=$3 st=$4 ps=$5 ti=$6 au=$7 lbl
    WF_STAGE=$st
    lbl=$(wf_stage_label)
    rows+="$(printf '%-40s %-6s %-5s %-22s %s\n' "$b" "${i:--}" "${p:--}" "$lbl" "$ti")"
    local jb ji jp js jps jt ja jk
    wf_json_string jb "$b"
    wf_json_string ji "${i:-}"
    wf_json_string jp "${p:-}"
    wf_json_string js "$st"
    wf_json_string jps "$ps"
    wf_json_string jt "$ti"
    wf_json_string ja "$au"
    wf_json_string jk "${WM_KIND:-}"
    out+="$sep{\"branch\":$jb,\"kind\":$jk,\"issue\":$ji,\"pr\":$jp,\"stage\":$js,\"prState\":$jps,\"title\":$jt,\"author\":$ja}"
    sep=","
  }

  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    wf_stage "$kind" "$name"
    wf_branch_meta "$name" || true
    seen+="$name"$'\n'
    emit_row "$name" "${WM_ISSUE:-}" "${PR_NUMBER:-}" "$WF_STAGE" "${PR_STATE:-}" "${PR_TITLE:-}" "${PR_AUTHOR:-}"
  done <<< "$names"

  # open PRs whose head is not a branch anywhere (e.g. a PR opened from a fork-like
  # ref or a deleted branch) still belong in the table
  local pn ph pd pt pb pa
  while IFS=$'\t' read -r pn ph pd pt pb pa; do
    [[ -n "$ph" ]] || continue
    [[ "$seen" != *"$ph"$'\n'* ]] || continue
    wf_branch_meta "$ph" || continue
    [[ "$WM_KIND" == "$kind" ]] || continue
    emit_row "$ph" "${WM_ISSUE:-}" "$pn" "review" "OPEN" "$pt" "$pa"
  done <<< "$prs_open"

  [[ $WF_JSON -eq 1 ]] || printf '%s\n' "$rows"
  wf_result_raw branches "$out]"
  wf_next "git wgse-flow status <branch>"
  wf_finish "$kind branches listed"
}
