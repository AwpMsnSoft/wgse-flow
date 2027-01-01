#!/usr/bin/env bash
# work.sh - helpers shared by the work-branch commands (feature, bugfix; hotfix and
# release arrive in stage 4). State is derived here, never stored.

[[ -n "${_WF_WORK_LOADED:-}" ]] && return 0
_WF_WORK_LOADED=1

WM_KIND=""; WM_ISSUE=""; WM_SLUG=""; WM_VERSION=""; WM_NAME=""
WF_BASE=""; WF_STAGE=""

# wf_current_branch: print the checked-out branch, or fail on a detached HEAD.
wf_current_branch() {
  git symbolic-ref --quiet --short HEAD
}

# wf_branch_meta BRANCH: parse a work branch name into WM_KIND, WM_ISSUE, WM_SLUG, and
# WM_VERSION/WM_NAME for a release branch. Returns 1 for anything else.
wf_branch_meta() {
  local f b h r
  f=$(wf_cfg prefix.feature); b=$(wf_cfg prefix.bugfix)
  h=$(wf_cfg prefix.hotfix);  r=$(wf_cfg prefix.release)
  branch_parse "$1" "$f" "$b" "$h" "$r" || return 1
  WM_KIND=$BR_KIND; WM_ISSUE=$BR_ISSUE; WM_SLUG=$BR_SLUG
  WM_VERSION=$BR_VERSION; WM_NAME=$BR_NAME
}

# wf_issue_prefixes: print the branch prefixes of the issue-bearing kinds.
wf_issue_prefixes() {
  wf_cfg prefix.feature
  wf_cfg prefix.bugfix
  wf_cfg prefix.hotfix
}

# wf_assert_clean: refuse to act on a dirty working tree.
wf_assert_clean() {
  [[ -z "$(git status --porcelain)" ]] || {
    echo "the working tree has uncommitted changes; commit or stash them first" >&2
    return 1
  }
}

# wf_assert_engine_version: the project may pin a minimum engine version.
wf_assert_engine_version() {
  local mv
  mv=$(wf_cfg engine.min_version)
  [[ -z "$mv" ]] && return 0
  [[ "$(semver_compare "$WF_VERSION" "$mv" 2>/dev/null)" == -1 ]] && {
    echo "this engine is $WF_VERSION but the project requires >= $mv (update wgse-flow)" >&2
    return 1
  }
  return 0
}

# wf_base_of KIND BRANCH: derive the base branch into WF_BASE. develop is the default, a
# Hotfix is cut from the Product Branch, and a bugfix cut from an active release branch is
# recognised by recency of the merge base (the release branch's tip at cut time is a newer
# common ancestor than develop's). Once a PR exists, callers prefer the PR's base instead.
wf_base_of() {
  local kind=$1 branch=$2 dev prd pfx cand mb best_mb
  dev=$(wf_cfg branch.develop); prd=$(wf_cfg branch.product)
  WF_BASE=$dev
  case $kind in
    hotfix|release) WF_BASE=$prd; return 0 ;;
    bugfix) ;;
    *) return 0 ;;
  esac
  best_mb=$(git merge-base "$dev" "$branch" 2>/dev/null) || return 0
  pfx=$(wf_cfg prefix.release)
  for cand in $(git for-each-ref --format='%(refname:short)' "refs/remotes/origin/${pfx}*"); do
    mb=$(git merge-base "$cand" "$branch" 2>/dev/null) || continue
    [[ -n "$mb" && "$mb" != "$best_mb" ]] || continue
    if git merge-base --is-ancestor "$best_mb" "$mb" 2>/dev/null; then
      WF_BASE=$cand
      best_mb=$mb
    fi
  done
}

# wf_remote_has BRANCH: succeed when origin carries the branch.
wf_remote_has() {
  git show-ref --verify --quiet "refs/remotes/origin/$1"
}

# wf_local_has BRANCH: succeed when the branch exists locally.
wf_local_has() {
  git show-ref --verify --quiet "refs/heads/$1"
}

# wf_pr_exists_open_to BASE HEAD: succeed when an open PR targets BASE from HEAD.
wf_pr_exists_open_to() {
  wf_gh_scalar gh pr list --state open --base "$1" --head "$2" --limit 1 --json number --jq '.[0].number' | grep -q .
}

# wf_stage KIND BRANCH: derive the lifecycle stage into WF_STAGE (absent, started,
# review, landed, shipped, abandoned) and fill PR_* when a PR exists. Fetch first:
# the caller decides whether the command may touch the network.
wf_stage() {
  local kind=$1 branch=$2
  WF_HAS_LOCAL=0; WF_HAS_REMOTE=0
  wf_local_has "$branch" && WF_HAS_LOCAL=1
  wf_remote_has "$branch" && WF_HAS_REMOTE=1
  if [[ $WF_HAS_LOCAL -eq 0 && $WF_HAS_REMOTE -eq 0 ]]; then
    if wf_pr_for_branch "$branch"; then
      case $PR_STATE in
        MERGED) WF_STAGE=shipped ;;
        OPEN)   WF_STAGE=review ;;
        *)      WF_STAGE=abandoned ;;
      esac
    else
      WF_STAGE=absent
    fi
    return 0
  fi
  if wf_pr_for_branch "$branch"; then
    case $PR_STATE in
      OPEN)   WF_STAGE=review ;;
      MERGED) WF_STAGE=landed ;;
      *)      WF_STAGE=abandoned ;;
    esac
  else
    WF_STAGE=started
  fi
  return 0
}

# wf_stage_next KIND BRANCH: the suggested next action for the current stage.
wf_stage_next() {
  local kind=$1 branch=$2
  case $WF_STAGE in
    absent)    printf 'git wgse-flow %s start\n' "$kind" ;;
    started)   printf 'git wgse-flow %s publish\n' "$kind" ;;
    review)    printf 'wait for the review on GitHub, then merge the PR there\n' ;;
    landed)    printf 'git wgse-flow %s finish\n' "$kind" ;;
    shipped)   printf 'nothing to do: this work branch is shipped\n' ;;
    abandoned)
      if [[ $WF_HAS_LOCAL -eq 1 || $WF_HAS_REMOTE -eq 1 ]]; then
        printf 'git wgse-flow %s abandon --reason <why> (or %s publish to reopen)\n' "$kind" "$kind"
      else
        printf 'nothing to do: this work branch was abandoned and cleaned up\n'
      fi ;;
  esac
}

# wf_stage_label: the human name of WF_STAGE.
wf_stage_label() {
  case $WF_STAGE in
    absent)    echo "not started" ;;
    started)   echo "started" ;;
    review)    echo "in review" ;;
    landed)    echo "landed (finish pending)" ;;
    shipped)   echo "shipped" ;;
    abandoned) echo "abandoned" ;;
  esac
}

# wf_closes_present BODY ISSUE: does a PR body link Issue N with a closing keyword?
wf_closes_present() {
  printf '%s' "$1" | grep -Eiq "(close[sd]?|fix(e[sd])?|resolve[sd]?) +#${2}\b"
}

# wf_target_problem KIND BASE: print why BASE is not a valid target branch for a PR of
# KIND, or nothing when it is valid.
wf_target_problem() {
  local dev prd pfx_rl
  dev=$(wf_cfg branch.develop); prd=$(wf_cfg branch.product); pfx_rl=$(wf_cfg prefix.release)
  case $1 in
    feature) [[ "$2" == "$dev" ]] || echo "a feature pull request targets $dev, not $2" ;;
    bugfix)  [[ "$2" == "$dev" || "$2" == "$pfx_rl"* ]] || echo "a bugfix pull request targets $dev or a release branch, not $2" ;;
    hotfix)  [[ "$2" == "$prd" ]] || echo "a hotfix pull request targets $prd, not $2" ;;
    release) [[ "$2" == "$prd" ]] || echo "a release pull request targets $prd, not $2" ;;
  esac
}

# wf_branch_names KIND: print the unique names of the work branches of KIND, taking the
# union of the local branches and origin's branches, sorted. The caller decides for each
# name whether it is local, remote or both (wf_local_has / wf_remote_has).
wf_branch_names() {
  local pfx
  pfx=$(wf_cfg "prefix.$1")
  {
    git for-each-ref --format='%(refname:short)' refs/heads | grep -E "^${pfx}" || true
    git for-each-ref --format='%(refname:short)' refs/remotes/origin | grep -E "^origin/${pfx}" | sed 's#^origin/##' || true
  } | sort -u
}
