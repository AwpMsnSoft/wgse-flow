#!/usr/bin/env bash
# gh.sh - the GitHub layer. Every query goes through `gh --json` with a `--jq` filter
# that prints one scalar or tab-separated rows, so the engine itself needs no jq.
# Nothing here keeps state: each call reads GitHub as it is right now.

[[ -n "${_WF_GH_LOADED:-}" ]] && return 0
_WF_GH_LOADED=1

WF_GH_USER=""
WF_GH_REPO=""

# wf_gh_scalar ARGS...: print what a gh call returns (trailing newlines trimmed).
wf_gh_scalar() {
  local out=""
  wf_capture out "$@" || return $?
  printf '%s\n' "$out"
}

# wf_gh_require: gh is installed and authenticated, and the repository is resolvable
# through it. Deliberately does not read the login: in CI, GITHUB_TOKEN is an
# installation token with no user identity, and `GET /user` answers 403.
wf_gh_require() {
  wf_test gh --version || wf_fail "$WF_EXIT_PRECHECK" "gh is not installed (https://cli.github.com)"
  wf_test gh auth status || wf_fail "$WF_EXIT_PRECHECK" "gh is not authenticated: run 'gh auth login'"
  WF_GH_REPO=$(wf_gh_scalar gh repo view --json nameWithOwner --jq .nameWithOwner) || wf_fail "$WF_EXIT_PRECHECK" "cannot resolve the repository through gh${WF_LAST_ERR:+: $WF_LAST_ERR}"
}

# wf_user_require: who is calling, as GitHub sees them (WF_GH_USER). Only the commands
# that act as the user need it - claiming an issue (start) and releasing it (abandon).
# An installation token has no login, so this fails loudly instead of silently acting
# as github-actions[bot].
wf_user_require() {
  WF_GH_USER=$(wf_gh_scalar gh api user --jq .login) || wf_fail "$WF_EXIT_PRECHECK" "cannot read the GitHub login${WF_LAST_ERR:+: $WF_LAST_ERR}"
}

# ---- issues -------------------------------------------------------------------

# wf_issue N: load Issue N into ISSUE_STATE, ISSUE_TITLE and ISSUE_ASSIGNEES (logins,
# comma-separated). Returns 1 when GitHub has no such issue in this repository.
wf_issue() {
  local line
  line=$(wf_gh_scalar gh issue view "$1" --json state,title,assignees \
    --jq '[.state, .title, ([.assignees[].login] | join(","))] | @tsv') || return 1
  [[ -n "$line" ]] || return 1
  IFS=$'\t' read -r ISSUE_STATE ISSUE_TITLE ISSUE_ASSIGNEES <<< "$line"
}

# wf_issue_rows: print "number<TAB>title<TAB>assignees" for every open Issue.
wf_issue_rows() {
  wf_gh_scalar gh issue list --state open --limit 100 --json number,title,assignees \
    --jq '.[] | [.number, .title, ([.assignees[].login] | join(","))] | @tsv'
}

# wf_issue_claimed_elsewhere N: succeed when Issue N is FREE to claim (no open PR and
# no remote branch named "<any issue prefix>N-..." exists). Fails with a reason on
# stderr when it is already claimed.
wf_issue_claimed_elsewhere() {
  local n=$1 kind pfx out
  for kind in feature bugfix hotfix; do
    pfx=$(wf_cfg "prefix.$kind")
    out=$(git ls-remote --heads origin "refs/heads/${pfx}${n}-*" 2>/dev/null) || continue
    if [[ -n "$out" ]]; then
      echo "issue #$n is already claimed: remote branch(es) exist for it" >&2
      return 1
    fi
  done
  out=$(wf_gh_scalar gh pr list --state open --limit 100 --json number,headRefName \
    --jq '.[] | select(.headRefName | test("^[^/]+/[0-9]+-")) | .headRefName') || return 1
  [[ -n "$out" ]] || return 0
  if printf '%s\n' "$out" | grep -Eq "/${n}-"; then
    echo "issue #$n is already claimed: an open pull request exists for it" >&2
    return 1
  fi
  return 0
}

# ---- pull requests -------------------------------------------------------------

# wf_pr_for_branch BRANCH: load the pull request with this head into PR_NUMBER, PR_STATE
# (OPEN|CLOSED|MERGED), PR_DRAFT (true|false), PR_BASE, PR_TITLE, PR_URL and PR_AUTHOR.
# An open PR wins over an older closed one. Returns 1 when the branch never had a PR.
wf_pr_for_branch() {
  local rows line open="" other="" n st dr ba ti u au
  PR_NUMBER=""; PR_STATE=""; PR_DRAFT=""; PR_BASE=""; PR_TITLE=""; PR_URL=""; PR_AUTHOR=""
  rows=$(wf_gh_scalar gh pr list --state all --head "$1" --limit 30 --json number,state,isDraft,baseRefName,title,url,author \
    --jq '.[] | [.number, .state, .isDraft, .baseRefName, .title, .url, .author.login] | @tsv') || return 1
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    IFS=$'\t' read -r n st dr ba ti u au <<< "$line"
    if [[ "$st" == "OPEN" ]]; then open="$line"; else [[ -z "$other" ]] && other="$line"; fi
  done <<< "$rows"
  line=${open:-$other}
  [[ -n "$line" ]] || return 1
  IFS=$'\t' read -r PR_NUMBER PR_STATE PR_DRAFT PR_BASE PR_TITLE PR_URL PR_AUTHOR <<< "$line"
}

# wf_pr_open_heads_to BASE: print the head names of the open PRs targeting BASE.
wf_pr_open_heads_to() {
  wf_gh_scalar gh pr list --state open --base "$1" --limit 100 --json headRefName --jq '.[].headRefName'
}

# wf_pr_open_rows: print "number<TAB>head<TAB>isDraft<TAB>title<TAB>base<TAB>author"
# for every open PR in the repository.
wf_pr_open_rows() {
  wf_gh_scalar gh pr list --state open --limit 100 \
    --json number,headRefName,isDraft,title,baseRefName,author \
    --jq '.[] | [.number, .headRefName, .isDraft, .title, .baseRefName, .author.login] | @tsv'
}

# wf_pr_body N: print the PR body as it is on GitHub.
wf_pr_body() { wf_gh_scalar gh pr view "$1" --json body --jq .body; }

# wf_pr_create BASE HEAD TITLE BODY_FILE DRAFT: create a PR; sets WF_PR_URL and, when the
# URL ends in the number, WF_PR_NUMBER. DRAFT is 0 or 1.
wf_pr_create() {
  local url
  if [[ $5 -eq 1 ]]; then
    url=$(wf_gh_scalar gh pr create --base "$1" --head "$2" --title "$3" --body-file "$4" --draft) || return 1
  else
    url=$(wf_gh_scalar gh pr create --base "$1" --head "$2" --title "$3" --body-file "$4") || return 1
  fi
  WF_PR_URL=$url
  WF_PR_NUMBER=${url##*/}
  [[ "$WF_PR_NUMBER" =~ ^[0-9]+$ ]] || WF_PR_NUMBER=""
}

# ---- permissions ---------------------------------------------------------------

# wf_is_releaser: succeed when the logged-in user belongs to the configured team. A
# GitHub team's slug is lowercase while the configuration may carry the team's display
# name ("AwpMsnSoft/Releaser" for the slug "releaser"), so both sides are compared
# without regard to case, as the API's own team lookup does.
wf_is_releaser() {
  local team org slug org_lc slug_lc n
  team=$(wf_cfg releaser.team)
  [[ "$team" == */* ]] || return 1
  org=${team%%/*}; slug=${team#*/}
  [[ "$org" =~ ^[A-Za-z0-9._-]+$ && "$slug" =~ ^[A-Za-z0-9._-]+$ ]] || return 1
  org_lc=$(printf '%s' "$org" | tr 'A-Z' 'a-z')
  slug_lc=$(printf '%s' "$slug" | tr 'A-Z' 'a-z')
  n=$(wf_gh_scalar gh api "user/teams?per_page=100" \
    --jq "[.[] | select((.slug | ascii_downcase)==\"$slug_lc\" and (.organization.login | ascii_downcase)==\"$org_lc\")] | length") || return 1
  [[ "$n" =~ ^[0-9]+$ ]] && [ "$n" -ge 1 ]
}
