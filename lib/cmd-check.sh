#!/usr/bin/env bash
# cmd-check.sh - `git wgse-flow check pr|branch|title|repo`: read-only validation of the
# workflow conventions. The same rules that govern people govern AI committers; the
# CI workflow calls `check pr` as the required status check. Blocking findings exit 1
# for same-repository pull requests; fork pull requests only get hints, because the
# real gate for them is GitHub itself (develop-only, squash-only, team merges).

WF_FINDINGS=()
WF_BLOCKING=0
WF_HINTS=0

wf_check_load() {
  # shellcheck source=gh.sh disable=SC1090
  . "$WF_HOME/lib/gh.sh"
  # shellcheck source=work.sh disable=SC1090
  . "$WF_HOME/lib/work.sh"
}

wf_cmd_check() {
  local sub=${1:-pr}
  [[ $# -gt 0 ]] && shift
  wf_check_load
  case $sub in
    pr)     wf_check_pr "$@" ;;
    branch) wf_check_branch "$@" ;;
    title)  wf_check_title "$@" ;;
    repo)
      WF_COMMAND="check repo"
      WF_YES=1
      # shellcheck source=cmd-doctor.sh disable=SC1090
      . "$WF_HOME/lib/cmd-doctor.sh"
      wf_cmd_doctor ;;
    -h|--help|help) WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow check pr [--number N] [--comment] | branch <name> | title <text> --kind <kind> | repo"; exit 0 ;;
    *) wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow check pr|branch|title|repo" ;;
  esac
}

wf_check_add() { # SEVERITY RULE MESSAGE   severity: ok | note | hint | block
  WF_FINDINGS+=("$1"$'\t'"$2"$'\t'"$3")
}

# wf_annotate LEVEL RULE MESSAGE: one GitHub Actions annotation. % and line breaks are
# encoded so a pull request title or branch name cannot break the command.
wf_annotate() {
  local msg=$3
  msg=${msg//%/%25}
  msg=${msg//$'\r'/ }
  msg=${msg//$'\n'/ }
  printf '::%s title=wgse-flow check::%s: %s\n' "$1" "$2" "$msg"
}

# wf_check_root: locate the repository and read its configuration. In CI the workflow
# must check out the pull request first: the configuration is read from its merge commit.
wf_check_root() {
  local rc=0 hint=""
  wf_find_root || rc=$?
  if [[ $rc -ne 0 ]]; then
    [[ "${GITHUB_ACTIONS:-}" == true ]] && hint=" (the workflow must check out the pull request before calling the engine: it reads wgse-flow.conf from the merge commit)"
    wf_fail "$WF_EXIT_PRECHECK" "not inside a git repository$hint"
  fi
  wf_config_load || rc=$?
  [[ $rc -eq 0 ]] || wf_fail "$WF_EXIT_PRECHECK" "$(wf_config_path) is missing or malformed; run 'git wgse-flow init'"
}

# wf_check_report: render every finding (plain, GitHub Actions annotations under
# GITHUB_ACTIONS) and fill the JSON keys. Returns the blocking count.
wf_check_report() {
  local f sev rule msg nblock=0 nhint=0 json="[" sep="" a b c
  for f in ${WF_FINDINGS[@]+"${WF_FINDINGS[@]}"}; do
    IFS=$'\t' read -r sev rule msg <<< "$f"
    case $sev in
      block) nblock=$((nblock + 1)) ;;
      hint)  nhint=$((nhint + 1)) ;;
    esac
    if [[ $WF_JSON -eq 1 ]]; then
      :
    else
      printf '%-6s %-10s %s\n' "$sev" "$rule" "$msg"
      if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
        case $sev in
          block) wf_annotate error "$rule" "$msg" ;;
          hint)  wf_annotate warning "$rule" "$msg" ;;
        esac
      fi
    fi
    wf_json_string a "$sev"
    wf_json_string b "$rule"
    wf_json_string c "$msg"
    json+="$sep{\"severity\":$a,\"rule\":$b,\"message\":$c}"
    sep=","
  done
  json+="]"
  WF_BLOCKING=$nblock
  WF_HINTS=$nhint
  wf_result_raw findings "$json"
  wf_result blocking "$nblock"
  wf_result hints "$nhint"
}

wf_check_finish() {
  if [[ $WF_BLOCKING -gt 0 ]]; then
    wf_fail "$WF_EXIT_FAIL" "check failed: $WF_BLOCKING blocking finding(s), $WF_HINTS hint(s)"
  fi
  wf_finish "check passed ($WF_HINTS hint(s))"
}

# ---- check pr -------------------------------------------------------------------

wf_check_pr() {
  local number="" comment=0 a
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      --number)   number=${2:-}; shift 2 ;;
      --number=*) number=${a#--number=}; shift ;;
      --comment)  comment=1; shift ;;
      -h|--help)  WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow check pr [--number N] [--comment]"; exit 0 ;;
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for check pr" ;;
      *) wf_fail "$WF_EXIT_USAGE" "check pr takes no positional arguments" ;;
    esac
  done
  [[ -n "$number" ]] || number=${WGSE_FLOW_PR_NUMBER:-}
  [[ "$number" =~ ^[0-9]+$ ]] || wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow check pr --number <N> [--comment] (CI: set WGSE_FLOW_PR_NUMBER)"

  wf_check_root
  wf_gh_require

  local row body
  row=$(wf_gh_scalar gh pr view "$number" --json title,baseRefName,headRefName,author,isCrossRepository \
    --jq '[.title, .baseRefName, .headRefName, .author.login, .isCrossRepository] | @tsv') \
    || wf_fail "$WF_EXIT_PRECHECK" "pull request #$number not found${WF_LAST_ERR:+: $WF_LAST_ERR}"
  IFS=$'\t' read -r P_TITLE P_BASE P_HEAD P_AUTHOR P_CROSS <<< "$row"
  body=$(wf_pr_body "$number") || body=""
  wf_result pr "$number"

  local fork=0 kind="" exempt=0
  [[ "$P_CROSS" == "true" ]] && fork=1
  if [[ $fork -eq 1 ]]; then
    if title_parse "$P_TITLE"; then kind=$(kind_guess_from_type "$TITLE_TYPE"); else kind=feature; fi
  elif [[ "$P_HEAD" == "$(wf_cfg branch.product)" && "$P_BASE" == "$(wf_cfg branch.develop)" ]]; then
    kind=release; exempt=1
  elif wf_branch_meta "$P_HEAD"; then
    kind=$WM_KIND
  fi
  [[ -n "$kind" ]] || kind=feature
  local sev=block
  [[ $fork -eq 1 ]] && sev=hint

  wf_result kind "$kind"
  wf_result fork "$([[ $fork -eq 1 ]] && echo true || echo false)"
  wf_result exempt "$([[ $exempt -eq 1 ]] && echo true || echo false)"

  local msg pf
  # rule: title (always checked; for a back-merge PR this is the only check)
  if msg=$(title_check "$kind" "$P_TITLE" 2>&1); then
    wf_check_add ok title "Conventional Commits title, type allowed on $kind branches"
  else
    wf_check_add "$sev" title "$msg"
  fi

  if [[ $exempt -eq 1 ]]; then
    wf_check_add note target "back-merge pull request (master into develop): only the title is checked"
    wf_check_report
    wf_check_comment "$number" "$comment"
    wf_check_finish
    return 0
  fi

  # rule: branch name (same-repository blocks, forks are only reminded)
  if wf_branch_meta "$P_HEAD"; then
    wf_check_add ok branch "$P_HEAD is a $WM_KIND branch name (issue #${WM_ISSUE:-none})"
  else
    pf=$(wf_cfg prefix.feature)
    if [[ $fork -eq 1 ]]; then
      msg="branch names are not renamed on forks; same-repository branches look like <prefix><issue>-<slug> (e.g. ${pf}12-add-login)"
    else
      msg="'$P_HEAD' is not a work branch name; expected <prefix><issue>-<slug> (e.g. ${pf}12-add-login)"
    fi
    wf_check_add "$sev" branch "$msg"
  fi

  # rule: target branch
  msg=$(wf_target_problem "$kind" "$P_BASE")
  if [[ -n "$msg" ]]; then
    wf_check_add "$sev" target "$msg"
  else
    wf_check_add ok target "$P_BASE is the target branch of a $kind pull request"
  fi

  # rule: issue alignment (never applies to forks; forks have no issue)
  if [[ $fork -eq 0 ]] && wf_branch_meta "$P_HEAD" && [[ -n "$WM_ISSUE" ]]; then
    if wf_issue "$WM_ISSUE"; then
      if [[ "$ISSUE_STATE" == "OPEN" ]]; then
        wf_check_add ok issue "issue #$WM_ISSUE is open"
      else
        wf_check_add block issue "issue #$WM_ISSUE is $ISSUE_STATE; a work branch needs an open issue"
      fi
    else
      wf_check_add block issue "issue #$WM_ISSUE does not exist in this repository"
    fi
    if wf_closes_present "$body" "$WM_ISSUE"; then
      wf_check_add ok issue "the PR body links issue #$WM_ISSUE"
    else
      wf_check_add block issue "the PR body must link the issue: add a line 'Closes #$WM_ISSUE'"
    fi
  fi

  # rule: release and hotfix PRs are authored by a Releaser
  case $kind in
    release|hotfix)
      wf_check_releaser_problem "$P_AUTHOR" "$sev"
      ;;
  esac

  wf_check_report
  wf_check_comment "$number" "$comment"
  wf_check_finish
}

# wf_check_releaser_problem AUTHOR SEVERITY: add a finding when the author of a
# release/hotfix pull request is not in the Releaser team. GitHub answers 404 for a user
# who is not a member and for a token that may not read the organisation's teams at all
# alike - and GITHUB_TOKEN, an installation token, belongs to the second class - so the
# team is read first. When the token cannot see it, the rule degrades to a note: GitHub's
# own rules enforce the real gate.
wf_check_releaser_problem() {
  local author=$1 sev=$2 team org slug out rc=0 err
  team=$(wf_cfg releaser.team)
  [[ "$team" == */* ]] || { wf_check_add note releaser "releaser.team is not configured; the author was not checked"; return 0; }
  org=${team%%/*}; slug=${team#*/}
  slug=$(printf '%s' "$slug" | tr 'A-Z' 'a-z')
  if ! wf_test gh api "orgs/$org/teams/$slug" --jq .id; then
    wf_check_add note releaser "could not verify that $author is a Releaser: this token cannot read the team $team${WF_LAST_ERR:+ ($WF_LAST_ERR)}. GitHub's rules enforce it: only the Releaser team may update $(wf_cfg branch.product)"
    return 0
  fi
  err=$(mktemp "$WF_TMPDIR/membership.XXXXXX")
  out=$(gh api "orgs/$org/teams/$slug/memberships/$author" --jq .state 2>"$err") || rc=$?
  err=$(<"$err")
  if [[ $rc -eq 0 && "$out" == "active" ]]; then
    wf_check_add ok releaser "$author is a Releaser (member of $team)"
  elif [[ "$err" == *"Not Found"* ]]; then
    wf_check_add "$sev" releaser "$author is not a member of the Releaser team $team"
  else
    wf_check_add note releaser "could not verify the Releaser membership of $author${err:+ ($err)}; GitHub's rules enforce this server-side"
  fi
  return 0
}

# wf_check_comment NUMBER ENABLED: keep one marked comment in step with the findings.
# It is posted or updated while there is something to fix and removed once a run finds
# nothing - a green pull request must not keep saying "must fix". Never fatal: a missing
# permission only skips the comment.
wf_check_comment() {
  local number=$1 enabled=$2 cid=""
  [[ $enabled -eq 1 ]] || return 0
  # gh runs a --jq filter once per page: the filter prints one id per marked comment and
  # must not reduce across pages. The first one is the comment to update or remove.
  cid=$(wf_gh_scalar gh api "repos/{owner}/{repo}/issues/$number/comments" --paginate \
    --jq '.[] | select(.body | contains("<!-- wgse-flow:check -->")) | .id' 2>/dev/null) || cid=""
  cid=${cid%%$'\n'*}
  if [[ $WF_BLOCKING -eq 0 && $WF_HINTS -eq 0 ]]; then
    [[ "$cid" =~ ^[0-9]+$ ]] || return 0
    gh api -X DELETE "repos/{owner}/{repo}/issues/comments/$cid" >/dev/null 2>&1 \
      || wf_warn "could not remove the check comment on PR #$number"
    return 0
  fi
  local f="$WF_TMPDIR/comment.md"
  {
    printf '<!-- wgse-flow:check -->\n## wgse-flow check\n\n'
    printf 'Pull request #%s (%s pull request).\n\n' "$number" "$([[ ${P_CROSS:-false} == true ]] && echo fork || echo same-repository)"
    if [[ $WF_BLOCKING -gt 0 ]]; then
      printf '**Must fix** (the required check fails until these pass):\n\n'
    fi
    local f2 sev rule msg
    for f2 in ${WF_FINDINGS[@]+"${WF_FINDINGS[@]}"}; do
      IFS=$'\t' read -r sev rule msg <<< "$f2"
      case $sev in
        block) printf -- '- **%s** — %s\n' "$rule" "$msg" ;;
        hint)  printf -- '- *hint* — %s: %s\n' "$rule" "$msg" ;;
      esac
    done
    printf '\nRun `git wgse-flow check pr --number %s` locally to re-check.\n' "$number"
  } > "$f"
  if [[ "$cid" =~ ^[0-9]+$ ]]; then
    gh api -X PATCH "repos/{owner}/{repo}/issues/comments/$cid" -F "body=@$f" >/dev/null 2>&1 \
      || wf_warn "could not update the check comment on PR #$number"
  elif ! gh pr comment "$number" --body-file "$f" >/dev/null 2>&1; then
    wf_warn "could not post the check comment on PR #$number (write permission?)"
  fi
  return 0
}

# ---- check branch / title --------------------------------------------------------

wf_check_branch() {
  local branch="" a
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for check branch" ;;
      *) [[ -z "$branch" ]] || wf_fail "$WF_EXIT_USAGE" "check branch takes one name"; branch=$a; shift ;;
    esac
  done
  [[ -n "$branch" ]] || wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow check branch <name>"
  wf_check_root
  if wf_branch_meta "$branch"; then
    wf_check_add ok branch "$branch is a $WM_KIND branch name (issue #${WM_ISSUE:-none})"
    wf_check_report
    wf_finish "check passed: $branch"
  fi
  wf_check_add block branch "'$branch' is not a work branch name; expected <prefix><issue>-<slug> (e.g. $(wf_cfg prefix.feature)12-add-login)"
  wf_check_report
  wf_fail "$WF_EXIT_FAIL" "check failed: $branch is not a work branch name"
}

wf_check_title() {
  local kind="" a
  local -a words=()
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      --kind)   kind=${2:-}; shift 2 ;;
      --kind=*) kind=${a#--kind=}; shift ;;
      -h|--help) WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow check title <text> --kind <feature|bugfix|hotfix|release>"; exit 0 ;;
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for check title" ;;
      *) words+=("$a"); shift ;;
    esac
  done
  local text="${words[*]}"
  [[ -n "$text" ]] || wf_fail "$WF_EXIT_USAGE" "check title needs the title text"
  [[ -n "$kind" ]] || wf_fail "$WF_EXIT_USAGE" "check title needs --kind <feature|bugfix|hotfix|release>"
  case $kind in feature|bugfix|hotfix|release) ;; *) wf_fail "$WF_EXIT_USAGE" "unknown kind '$kind'" ;; esac
  local msg
  if msg=$(title_check "$kind" "$text" 2>&1); then
    wf_check_add ok title "$text"
    wf_check_report
    wf_finish "check passed: the title is a valid $kind title"
  fi
  wf_check_add block title "$msg"
  wf_check_report
  wf_fail "$WF_EXIT_FAIL" "check failed: $msg"
}
