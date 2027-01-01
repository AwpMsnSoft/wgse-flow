#!/usr/bin/env bash
# release.sh - what Release and Hotfix add to the work-branch lifecycle: versions and
# tags, Release Names, the changelog and the two-stage finish (ADR 0001, 0004, 0005,
# 0008). Nothing is stored: the current Version is the highest vX.Y.Z tag on the Product
# Branch, and Release Names are read back from merge commits and tag messages.

[[ -n "${_WF_RELEASE_LOADED:-}" ]] && return 0
_WF_RELEASE_LOADED=1

TAG_VERSION=""; TAG_NAME=""; TAG_SHA=""   # set by wf_highest_tag / wf_tag_at

# ---- fetch ----------------------------------------------------------------------

# wf_fetch_all: refresh every remote-tracking ref and tag. The release and hotfix
# commands run it before their prechecks so that those read origin as it is right now;
# only the local view of origin changes, so it also runs under --dry-run.
wf_fetch_all() {
  wf_log "  fetch origin (branches and tags)"
  git fetch --prune --tags origin || wf_fail "$WF_EXIT_EXTFAIL" "cannot fetch origin"
}

# ---- tags -------------------------------------------------------------------------

# wf_tag_rows: "version<TAB>tag<TAB>commit" for every vX.Y.Z tag (annotated ones peeled).
wf_tag_rows() {
  local tag sha v
  while IFS=$'\t' read -r tag sha; do
    [[ -n "$tag" ]] || continue
    v=$(version_from_tag "$tag") || continue
    printf '%s\t%s\t%s\n' "$v" "$tag" "$sha"
  done < <(git for-each-ref --format='%(refname:short)%09%(if)%(*objectname)%(then)%(*objectname)%(else)%(objectname)%(end)' 'refs/tags/v*')
}

# wf_highest_tag ANCHOR: the highest vX.Y.Z tag whose commit is ANCHOR or one of its
# ancestors. Sets TAG_VERSION, TAG_NAME, TAG_SHA; returns 1 when there is none.
wf_highest_tag() {
  local anchor=$1 best="" v tag sha
  TAG_VERSION=""; TAG_NAME=""; TAG_SHA=""
  while IFS=$'\t' read -r v tag sha; do
    [[ -n "$v" ]] || continue
    git merge-base --is-ancestor "$sha" "$anchor" 2>/dev/null || continue
    if [[ -z "$best" ]] || [[ "$(semver_compare "$v" "$best")" == 1 ]]; then
      best=$v; TAG_VERSION=$v; TAG_NAME=$tag; TAG_SHA=$sha
    fi
  done < <(wf_tag_rows)
  [[ -n "$best" ]]
}

# wf_tag_at COMMIT: the vX.Y.Z tag that points at COMMIT. Sets TAG_*; returns 1 otherwise.
wf_tag_at() {
  local want=$1 v tag sha
  TAG_VERSION=""; TAG_NAME=""; TAG_SHA=""
  while IFS=$'\t' read -r v tag sha; do
    [[ "$sha" == "$want" ]] || continue
    TAG_VERSION=$v; TAG_NAME=$tag; TAG_SHA=$sha
    return 0
  done < <(wf_tag_rows)
  return 1
}

# wf_product_has_tag: succeed when the Product Branch carries at least one Version tag.
wf_product_has_tag() { wf_highest_tag "origin/$(wf_cfg branch.product)"; }

# wf_tag_on_origin TAG: succeed when origin carries TAG.
wf_tag_on_origin() {
  [[ -n "$(git ls-remote --tags origin "refs/tags/$1" 2>/dev/null)" ]]
}

# ---- Release Names ----------------------------------------------------------------

# wf_release_name_pairs: "x.y<TAB>Name" for every Version Line history knows: from the
# merge commits that landed a Release Branch ("Merge pull request #3 from org/release/
# X.Y.0_Name") and from the subject of annotated tags ("vX.Y.Z <Name>").
wf_release_name_pairs() {
  local pfx
  pfx=$(wf_cfg prefix.release)
  git log --first-parent --merges --format=%s "origin/$(wf_cfg branch.product)" 2>/dev/null \
    | grep -oE "${pfx}[0-9]+\.[0-9]+\.[0-9]+_[A-Za-z][A-Za-z0-9]*" \
    | sed -E "s#^${pfx}([0-9]+)\.([0-9]+)\.[0-9]+_#\1.\2"$'\t'"#" || true
  git for-each-ref --format='%(contents:subject)' 'refs/tags/v*' 2>/dev/null \
    | sed -nE "s/^v([0-9]+)\.([0-9]+)\.[0-9]+ ([A-Za-z][A-Za-z0-9]*)\$/\1.\2"$'\t'"\3/p" || true
}

# wf_release_name_of X.Y: print the Release Name of Version Line X.Y; returns 1 when
# history does not record one.
wf_release_name_of() {
  local line name
  while IFS=$'\t' read -r line name; do
    [[ "$line" == "$1" ]] || continue
    printf '%s\n' "$name"
    return 0
  done < <(wf_release_name_pairs)
  return 1
}

# wf_release_name_used NAME: print "x.y<TAB>Name" when NAME already identifies a Version
# Line; returns 1 when it is free.
wf_release_name_used() {
  local line name
  while IFS=$'\t' read -r line name; do
    [[ "$name" == "$1" ]] || continue
    printf '%s\t%s\n' "$line" "$name"
    return 0
  done < <(wf_release_name_pairs)
  return 1
}

# ---- role ---------------------------------------------------------------------------

# wf_require_releaser COMMAND: Release and Hotfix are Releaser work (ADR 0010). Exit 4
# when the logged-in user is not in the configured team, or when that cannot be verified.
wf_require_releaser() {
  wf_is_releaser && return 0
  local team
  team=$(wf_cfg releaser.team)
  if [[ -n "$WF_LAST_ERR" ]]; then
    wf_fail "$WF_EXIT_PERMISSION" "cannot verify that you belong to the Releaser team $team${WF_LAST_ERR:+ ($WF_LAST_ERR)}"
  fi
  wf_fail "$WF_EXIT_PERMISSION" "only Releasers (members of $team) can run '$1'"
}

# ---- what is in flight ----------------------------------------------------------------

# wf_release_in_progress: succeed when a Release Branch exists on origin or a Release PR
# is open into the Product Branch; WF_IN_PROGRESS says which.
wf_release_in_progress() {
  local pfx name prd rows n head
  WF_IN_PROGRESS=""
  pfx=$(wf_cfg prefix.release)
  name=$(git for-each-ref --format='%(refname:short)' "refs/remotes/origin/${pfx}*" | head -n 1)
  if [[ -n "$name" ]]; then
    WF_IN_PROGRESS="branch ${name#origin/}"
    return 0
  fi
  prd=$(wf_cfg branch.product)
  rows=$(wf_gh_scalar gh pr list --state open --base "$prd" --limit 50 --json number,headRefName \
    --jq '.[] | [.number, .headRefName] | @tsv') || return 1
  while IFS=$'\t' read -r n head; do
    [[ -n "$head" ]] || continue
    wf_branch_meta "$head" || continue
    if [[ "$WM_KIND" == release ]]; then
      WF_IN_PROGRESS="PR #$n from $head"
      return 0
    fi
  done <<< "$rows"
  return 1
}

# wf_other_open_pr_to_product KIND BRANCH: print "number<TAB>head" of an open pull
# request into the Product Branch from ANOTHER branch of the same kind; returns 1 when
# there is none. Runs in a subshell: it must not disturb the caller's WM_* values.
wf_other_open_pr_to_product() {
  (
    local prd rows n head
    prd=$(wf_cfg branch.product)
    rows=$(wf_gh_scalar gh pr list --state open --base "$prd" --limit 50 --json number,headRefName \
      --jq '.[] | [.number, .headRefName] | @tsv') || exit 1
    while IFS=$'\t' read -r n head; do
      [[ -n "$head" && "$head" != "$2" ]] || continue
      wf_branch_meta "$head" || continue
      [[ "$WM_KIND" == "$1" ]] || continue
      printf '%s\t%s\n' "$n" "$head"
      exit 0
    done <<< "$rows"
    exit 1
  )
}

# wf_pending_landings KIND: print the heads of merged pull requests of KIND into the
# Product Branch whose finish is not complete: either the Version has not reached the
# Develop Branch yet (the first stage still to do or to repeat), or it has but the
# branch still exists on origin (the second stage still to do). This is the work that
# `finish` without a branch name can complete.
wf_pending_landings() {
  (
    local kind=$1 prd dev rows n head ms version
    prd=$(wf_cfg branch.product); dev=$(wf_cfg branch.develop)
    rows=$(wf_gh_scalar gh pr list --state merged --base "$prd" --limit 30 \
      --json number,headRefName,mergeCommit --jq '.[] | [.number, .headRefName, (.mergeCommit.oid // "")] | @tsv') || exit 0
    while IFS=$'\t' read -r n head ms; do
      [[ -n "$head" && -n "$ms" ]] || continue
      wf_branch_meta "$head" || continue
      [[ "$WM_KIND" == "$kind" ]] || continue
      if [[ "$kind" == release ]]; then version=$WM_VERSION
      else wf_tag_at "$ms" || continue; version=$TAG_VERSION; fi
      # shipped: the Version is in develop and the branch is gone - the second stage's work
      if git merge-base --is-ancestor "v$version^{}" "origin/$dev" 2>/dev/null && ! wf_remote_has "$head"; then
        continue
      fi
      printf '%s\n' "$head"
    done <<< "$rows"
    exit 0
  )
}

# wf_backmerge_pr TAG: the newest pull request titled "release: back-merge TAG", in any
# state. Prints "number<TAB>state<TAB>url"; returns 1 when there is none.
wf_backmerge_pr() {
  local title="release: back-merge $1" rows tab=$'\t'
  rows=$(wf_gh_scalar gh pr list --state all --base "$(wf_cfg branch.develop)" --head "$(wf_cfg branch.product)" \
    --limit 50 --json number,state,title,url \
    --jq '.[] | select(.title == "'"$title"'") | [.number, .state, .url] | @tsv') || return 1
  [[ -n "$rows" ]] || return 1
  printf '%s\n' "$rows" | sort -t "$tab" -k1,1nr | head -n 1
}

# wf_merge_clean BASE_BRANCH OTHER_BRANCH: succeed when merging origin's OTHER_BRANCH
# into origin's BASE_BRANCH is conflict-free. It is a three-way dry run (git 2.38+); the
# working tree and the index are not touched. Returns 1 with the files in WF_CONFLICTS,
# or 2 when the git is too old for the dry run.
wf_merge_clean() {
  local out rc=0
  git merge-tree -h 2>&1 | grep -q -- --write-tree || return 2
  out=$(git merge-tree --write-tree "origin/$1" "origin/$2" 2>&1) || rc=$?
  [[ $rc -eq 0 ]] && return 0
  WF_CONFLICTS=$(printf '%s\n' "$out" | sed -nE 's/^CONFLICT \([^)]*\): Merge conflict in (.*)$/\1/p' | sort -u | tr '\n' ' ')
  return 1
}

# ---- changelog ------------------------------------------------------------------------

# wf_changelog FROM_TAG TO_COMMIT TO_TAG [REPO_URL]: print the release notes for everything
# after FROM_TAG (empty: from the first commit) up to TO_COMMIT. A Release lists develop's
# first-parent history plus what landed on the Release Branch; a Hotfix lists the commits
# of its own branch. One entry per landing: a squash landing is its own subject ("PR
# title (#PR)"), a merge commit stands for a pull request and is listed under that PR's
# title, and a merge with a message of its own lists the commits of the merged side. The
# back-merge of an earlier Release is not a change and is left out. Entries are grouped
# by Conventional Commits type; subjects that do not follow it are listed unsorted and
# reported as a warning.
wf_changelog() {
  local from=$1 to=$2 to_tag=$3 repo_url=${4:-}
  local range=$to meta subj s t g_feat="" g_fix="" g_perf="" g_revert="" g_other="" g_unsorted="" nbad=0
  local merge_re='^Merge pull request #([0-9]+) from '
  [[ -n "$from" ]] && range="${from}..${to}"
  while IFS=$'\t' read -r meta subj; do
    [[ -n "$subj" ]] || continue
    set -- $meta
    if [[ $# -gt 2 ]]; then
      # a merge commit: what landed is a pull request, so its title is the entry
      if [[ "$subj" =~ $merge_re ]]; then
        t=$(wf_gh_scalar gh pr view "${BASH_REMATCH[1]}" --json title --jq .title </dev/null) && subj=$t
      else
        while IFS= read -r s; do
          [[ "$s" != "release: back-merge "* ]] || continue
          wf_changelog_entry "$s"
        done < <(git log --first-parent --no-merges --format=%s "$1^1..$1^2" 2>/dev/null)
        continue
      fi
    fi
    [[ "$subj" != "release: back-merge "* ]] || continue
    wf_changelog_entry "$subj"
  done < <(git log --reverse --first-parent --format='%H %P%x09%s' "$range" 2>/dev/null)
  local sections=0
  wf_changelog_section "Features" "$g_feat" && sections=$((sections + 1))
  wf_changelog_section "Bug Fixes" "$g_fix" && sections=$((sections + 1))
  wf_changelog_section "Performance Improvements" "$g_perf" && sections=$((sections + 1))
  wf_changelog_section "Reverts" "$g_revert" && sections=$((sections + 1))
  wf_changelog_section "Other changes" "$g_other" && sections=$((sections + 1))
  if [[ -n "$g_unsorted" ]]; then
    wf_changelog_section "Unsorted" "$g_unsorted" && sections=$((sections + 1))
    wf_warn "changelog: $nbad commit subject(s) are not Conventional Commits; they are listed unsorted"
  fi
  [[ $sections -gt 0 ]] || printf '%s\n' "No first-parent commits since ${from:-the first commit}."
  [[ -n "$repo_url" && -n "$from" ]] && printf '**Full Changelog**: %s/compare/%s...%s\n' "${repo_url%/}" "$from" "$to_tag"
  return 0
}

# wf_changelog_section TITLE BODY: print "### TITLE" over BODY's lines; an empty BODY
# prints nothing and returns 1.
wf_changelog_section() {
  local body=$2
  [[ -n "$body" ]] || return 1
  body=${body%$'\n'}
  printf '### %s\n%s\n\n' "$1" "$body"
  return 0
}

# wf_changelog_entry SUBJECT: file one entry under its Conventional Commits type (called
# from wf_changelog, whose g_* counters it updates).
wf_changelog_entry() {
  local subj=$1 line
  if title_parse "$subj"; then
    line="- "
    [[ $TITLE_BREAKING -eq 1 ]] && line="- **BREAKING** "
    [[ -n "$TITLE_SCOPE" ]] && line+="**$TITLE_SCOPE**: "
    line+="$TITLE_DESC"
    case $TITLE_TYPE in
      feat)   g_feat+="$line"$'\n' ;;
      fix)    g_fix+="$line"$'\n' ;;
      perf)   g_perf+="$line"$'\n' ;;
      revert) g_revert+="$line"$'\n' ;;
      *)      g_other+="$line"$'\n' ;;
    esac
  else
    g_unsorted+="- $subj"$'\n'
    nbad=$((nbad + 1))
  fi
}

# ---- release start ----------------------------------------------------------------------

# wf_release_start <minor|major|X.Y.0> <Name>: open the next Version Line from the Develop
# Branch. The Version is fixed here and becomes part of the branch name (ADR 0004).
wf_release_start() {
  local spec="" name="" a
  while [[ $# -gt 0 ]]; do
    a=$1
    case $a in
      -h|--help) WF_PLAIN_OUT=1; wf_log "usage: git wgse-flow release start <minor|major|X.Y.0> <Name>"; exit 0 ;;
      --*) wf_fail "$WF_EXIT_USAGE" "unknown option '$a' for release start" ;;
      *) if [[ -z "$spec" ]]; then spec=$a
         elif [[ -z "$name" ]]; then name=$a
         else wf_fail "$WF_EXIT_USAGE" "release start takes a Version bump and a Release Name"; fi; shift ;;
    esac
  done

  wf_precheck "working tree clean" wf_assert_clean
  wf_precheck "engine version" wf_assert_engine_version
  wf_gh_require
  wf_require_releaser "release start"
  wf_fetch_all

  local prd dev
  prd=$(wf_cfg branch.product); dev=$(wf_cfg branch.develop)
  if [[ -z "$spec" || -z "$name" ]]; then
    [[ $WF_YES -eq 0 && -t 0 ]] || wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow release start <minor|major|X.Y.0> <Name>"
    if wf_product_has_tag; then wf_log "current Version: $TAG_VERSION"; else wf_log "current Version: none (the first Release takes an explicit 'X.Y.0 <Name>')"; fi
    [[ -n "$spec" ]] || { printf 'Version (minor, major or X.Y.0): ' >&2; IFS= read -r spec || spec=""; }
    [[ -n "$name" ]] || { printf 'Release Name: ' >&2; IFS= read -r name || name=""; }
  fi

  release_name_ok "$name" || wf_fail "$WF_EXIT_USAGE" "invalid Release Name '$name' (letters and digits only, starting with a letter)"
  local current="" version
  wf_product_has_tag && current=$TAG_VERSION
  version=$(release_resolve "$spec" "$current" 2>&1) || wf_fail "$WF_EXIT_USAGE" "$version"
  wf_release_in_progress && wf_fail "$WF_EXIT_PRECHECK" "a Release is already in progress ($WF_IN_PROGRESS); finish or abandon it before starting another"
  local used
  used=$(wf_release_name_used "$name") || used=""
  if [[ -n "$used" ]]; then
    used=${used%%$'\t'*}
    wf_fail "$WF_EXIT_PRECHECK" "Release Name '$name' already names Version Line $used; Release Names are never reused (pick another)"
  fi
  wf_remote_has "$dev" || wf_fail "$WF_EXIT_PRECHECK" "base branch $dev does not exist on origin"

  local branch="$(wf_cfg prefix.release)${version}_${name}"
  if wf_local_has "$branch" || wf_remote_has "$branch"; then
    wf_fail "$WF_EXIT_PRECHECK" "branch $branch already exists"
  fi

  wf_next "git wgse-flow release publish"
  wf_result branch "$branch"
  wf_result kind release
  wf_result version "$version"
  wf_result releaseName "$name"
  wf_result base "$dev"
  wf_step "create $branch from origin/$dev" wf_branch_create_step "$branch" "$dev"
  wf_step "check out $branch" git checkout -q "$branch"
  wf_finish "started $branch from $dev (Version $version, Release Name $name)"
}

# ---- the two-stage finish ----------------------------------------------------------------

# wf_ship_finish KIND [BRANCH]: finish a Release or a Hotfix (architecture 5.6). The
# state on GitHub decides the stage. First stage: prove the merge was a true merge, tag
# the merge commit, write the release notes, create the draft GitHub Release, open the
# back-merge PR and stop with exit 5. Second stage, once that PR is merged: prove the
# Develop Branch contains the tagged commit, delete the branch, close a Hotfix's Issue.
wf_ship_finish() {
  local kind=$1 want=${2:-}
  wf_precheck "working tree clean" wf_assert_clean
  wf_precheck "engine version" wf_assert_engine_version
  wf_gh_require
  wf_require_releaser "$kind finish"
  wf_fetch_all

  local prd dev branch="" found
  prd=$(wf_cfg branch.product); dev=$(wf_cfg branch.develop)
  if [[ -n "$want" ]]; then
    wf_branch_meta "$want" && [[ "$WM_KIND" == "$kind" ]] || wf_fail "$WF_EXIT_PRECHECK" "$want is not a $kind branch"
    branch=$want
  else
    branch=$(wf_current_branch 2>/dev/null) || branch=""
    if ! wf_branch_meta "$branch" || [[ "$WM_KIND" != "$kind" ]]; then
      # not on the branch: the landed work of this kind that is not shipped yet is the
      # one to finish
      found=$(wf_pending_landings "$kind")
      [[ -n "$found" ]] || wf_fail "$WF_EXIT_PRECHECK" "not on a $kind branch, and no landed $kind is waiting for its finish; check one out or pass its name"
      [[ "$found" != *$'\n'* ]] || wf_fail "$WF_EXIT_USAGE" "several landed $kind branches wait for their finish; pass the branch name:"$'\n'"$found"
      branch=$found
      wf_branch_meta "$branch"
    fi
  fi

  local version=$WM_VERSION name=$WM_NAME
  wf_pr_for_branch "$branch" || wf_fail "$WF_EXIT_PRECHECK" "no pull request for $branch; run '$kind publish' first"
  wf_result branch "$branch"
  wf_result pr "$PR_NUMBER"
  if [[ "$PR_STATE" != "MERGED" ]]; then
    wf_next "merge $PR_URL on GitHub with 'Create a merge commit', then run 'git wgse-flow $kind finish' again"
    wf_result url "$PR_URL"
    wf_fail "$WF_EXIT_WAIT" "the PR for $branch is not merged yet (state: $PR_STATE): $PR_URL"
  fi

  local row merge_sha pr_head
  row=$(wf_gh_scalar gh pr view "$PR_NUMBER" --json mergeCommit,headRefOid --jq '[.mergeCommit.oid, .headRefOid] | @tsv') \
    || wf_fail "$WF_EXIT_PRECHECK" "cannot read the merge commit of PR #$PR_NUMBER${WF_LAST_ERR:+: $WF_LAST_ERR}"
  IFS=$'\t' read -r merge_sha pr_head <<< "$row"
  [[ "$merge_sha" =~ ^[0-9a-f]+$ && -n "$pr_head" ]] || wf_fail "$WF_EXIT_PRECHECK" "GitHub reports no merge commit for PR #$PR_NUMBER"
  git cat-file -e "$merge_sha^{commit}" 2>/dev/null || wf_fail "$WF_EXIT_PRECHECK" "the merge commit $merge_sha of PR #$PR_NUMBER is not on origin/$prd"

  # the Version: fixed at start for a Release, the next patch of the current Version
  # Line for a Hotfix (computed once: a rerun finds the tag already on the merge commit)
  local tag
  if [[ "$kind" == release ]]; then
    tag="v$version"
  elif wf_tag_at "$merge_sha"; then
    version=$TAG_VERSION; tag=$TAG_NAME
  else
    wf_product_has_tag || wf_fail "$WF_EXIT_PRECHECK" "no vX.Y.Z tag on $prd: there is no Release to hotfix"
    version=$(semver_bump "$TAG_VERSION" patch)
    tag="v$version"
  fi
  if [[ "$kind" == hotfix ]]; then
    name=$(wf_release_name_of "${version%.*}") || wf_fail "$WF_EXIT_PRECHECK" "cannot tell the Release Name of Version Line ${version%.*}: $prd has no merge commit for 'release/${version%.*}.0_<Name>' and no tag subject 'v${version%.*}.0 <Name>'. Annotate that tag as a Releaser ('git tag -a -f v${version%.*}.0 -m \"v${version%.*}.0 <Name>\"', push it) and run finish again"
  fi

  local tag_local=0 tag_remote=0 peeled=""
  git show-ref --verify --quiet "refs/tags/$tag" && tag_local=1
  wf_tag_on_origin "$tag" && tag_remote=1
  if [[ $tag_local -eq 1 ]]; then
    peeled=$(git rev-parse -q --verify "$tag^{}") || peeled=""
    [[ "$peeled" == "$merge_sha" ]] || wf_fail "$WF_EXIT_PRECHECK" "tag $tag already exists on another commit; a Version is never reused"
  fi

  wf_result version "$version"
  wf_result tag "$tag"
  wf_result releaseName "$name"

  if git merge-base --is-ancestor "$tag^{}" "origin/$dev" 2>/dev/null; then
    # ---- second stage: the back-merge has landed as a merge commit ----
    wf_step "switch to $dev" wf_checkout_step "$dev"
    wf_step "fast-forward $dev to origin" wf_ff_step "$dev"
    wf_step "delete the local $branch" wf_delete_local_step "$branch"
    wf_step "delete origin/$branch" wf_delete_remote_step "$branch"
    if [[ "$kind" == hotfix ]] && wf_issue "$WM_ISSUE" && [[ "$ISSUE_STATE" != "CLOSED" ]]; then
      wf_step "close issue #$WM_ISSUE" gh issue close "$WM_ISSUE" --comment "Closed by $PR_URL."
    fi
    wf_next "nothing to do: $tag ($name) is shipped"
    wf_finish "shipped: $tag $name (PR #$PR_NUMBER merged into $prd, back-merged into $dev)"
  fi

  # ---- first stage ----
  if [[ $tag_local -eq 0 ]]; then
    # a true merge: the head of the branch must be in the Product Branch's history (ADR 0001)
    git cat-file -e "$pr_head^{commit}" 2>/dev/null || git fetch -q origin "$pr_head" 2>/dev/null || true
    if ! git merge-base --is-ancestor "$pr_head" "$merge_sha" 2>/dev/null; then
      wf_fail "$WF_EXIT_FAIL" "refusing to tag $version: $prd does not contain the head of $branch, so PR #$PR_NUMBER did not land as a merge commit (ADR 0001). Nothing was changed. Recovery: revert that commit on $prd through a pull request, merge $branch again with 'Create a merge commit', then run 'git wgse-flow $kind finish' again"
    fi
  fi
  wf_step "switch to $prd" wf_checkout_step "$prd"
  wf_step "fast-forward $prd to origin" wf_ff_step "$prd"
  if [[ $tag_local -eq 0 ]]; then
    wf_step "create the annotated tag $tag on the merge of PR #$PR_NUMBER" git tag -a "$tag" -m "$tag $name" "$merge_sha"
  fi
  if [[ $tag_remote -eq 0 ]]; then
    wf_step "push $tag to origin" git push origin "$tag"
  fi

  local from="" current="" notes="$WF_TMPDIR/release-notes.md" repo_url="" rc=0
  git cat-file -e "$pr_head^{commit}" 2>/dev/null || wf_fail "$WF_EXIT_PRECHECK" "cannot read the head of PR #$PR_NUMBER ($pr_head); fetch it and run finish again"
  wf_highest_tag "$pr_head" && from=$TAG_NAME
  if [[ "$kind" == release ]]; then
    wf_product_has_tag && current=$TAG_NAME
    [[ "$current" != "$tag" ]] || current=$from   # a rerun meets the tag this finish pushed
    [[ "$current" == "$from" ]] || wf_warn "the notes go back to ${from:-the first commit} although the current Version is ${current:-none}: $dev does not contain $current, so an earlier back-merge is missing"
  fi
  repo_url=$(wf_gh_scalar gh repo view --json url --jq .url) || repo_url=""
  wf_changelog "$from" "$pr_head" "$tag" "$repo_url" > "$notes" || wf_fail "$WF_EXIT_FAIL" "cannot write the release notes"
  if ! gh release view "$tag" --json tagName --jq .tagName >/dev/null 2>&1; then
    wf_step "create the draft GitHub Release '$tag $name'" gh release create "$tag" --draft --title "$tag $name" --notes-file "$notes" --verify-tag
  fi

  # ---- the back-merge PR: head is the Product Branch, base the Develop Branch ----
  # the first stage ends back on the branch, where the second stage picks the work up
  local bm_number="" bm_state="" bm_url="" bmrow
  bmrow=$(wf_backmerge_pr "$tag") && IFS=$'\t' read -r bm_number bm_state bm_url <<< "$bmrow"
  local how="merge the back-merge pull request on GitHub with 'Create a merge commit' (not squash), then run 'git wgse-flow $kind finish' again"
  if [[ "$bm_state" == "OPEN" ]]; then
    wf_step "switch back to $branch" wf_checkout_step "$branch"
    wf_next "$how"
    wf_result backmergePr "$bm_number"
    wf_result url "$bm_url"
    wf_fail "$WF_EXIT_WAIT" "$tag ($name) is tagged and its draft Release exists; the back-merge PR $bm_url is open. $how"
  fi
  if [[ "$bm_state" == "MERGED" ]]; then
    wf_fail "$WF_EXIT_FAIL" "the back-merge PR #$bm_number was merged, but $dev does not contain $tag: it was squashed. Nothing was changed. Recovery: open a pull request from $prd into $dev again and merge it with 'Create a merge commit', then run 'git wgse-flow $kind finish' again"
  fi
  wf_merge_clean "$dev" "$prd" || rc=$?
  case $rc in
    2) wf_fail "$WF_EXIT_PRECHECK" "git 2.38 or newer is needed for the back-merge dry run (git merge-tree --write-tree)" ;;
    1) wf_fail "$WF_EXIT_FAIL" "merging $prd into $dev conflicts (in: ${WF_CONFLICTS% }); the back-merge PR was not opened. Open it by hand, resolve the conflicts inside its merge commit, merge it with 'Create a merge commit', then run 'git wgse-flow $kind finish' again" ;;
  esac
  local body="$WF_TMPDIR/backmerge-body.md"
  printf '%s\n' \
    "Back-merge of $tag $name into $dev: this $kind landed on $prd as a merge commit." "" \
    "Merge this pull request with **Create a merge commit** - not squash, not rebase." \
    "\`git wgse-flow $kind finish\` verifies that $dev contains $tag before it cleans up the branch." > "$body"
  wf_step "open the back-merge PR ($dev <- $prd)" wf_pr_create "$dev" "$prd" "release: back-merge $tag" "$body" 0
  wf_step "switch back to $branch" wf_checkout_step "$branch"
  [[ $WF_DRY_RUN -eq 0 ]] || WF_PR_URL="(not opened in a dry run)"
  wf_result backmergePr "${WF_PR_NUMBER:-}"
  wf_result url "$WF_PR_URL"
  wf_next "$how"
  wf_fail "$WF_EXIT_WAIT" "tagged $tag ($name); the back-merge PR is open: $WF_PR_URL. $how"
}
