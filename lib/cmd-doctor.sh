#!/usr/bin/env bash
# cmd-doctor.sh - `git wgse-flow doctor`: check the environment, the repository and the
# GitHub-side configuration the workflow depends on: the default branch, the merge
# methods, the rulesets and the Releaser team, plus the files `init` generates.

[[ -n "${_WF_DOCTOR_LOADED:-}" ]] && return 0
_WF_DOCTOR_LOADED=1

WF_CHECK_IDS=(); WF_CHECK_STATUS=(); WF_CHECK_DETAIL=()
WF_D_ERRORS=0
WF_D_WARNINGS=0
WF_D_STALE=0
WF_HAVE_GH=0
WF_HAVE_AUTH=0
WF_HAVE_REPO=0
WF_REPO_FULL=""
WF_REPO_OWNER=""
WF_REPO_NAME=""
WF_TEAM_ID=""

wf_d_check() { # ID STATUS DETAIL   (status: ok | warn | error)
  WF_CHECK_IDS+=("$1"); WF_CHECK_STATUS+=("$2"); WF_CHECK_DETAIL+=("$3")
  case $2 in
    error) WF_D_ERRORS=$((WF_D_ERRORS + 1)) ;;
    warn)  WF_D_WARNINGS=$((WF_D_WARNINGS + 1)) ;;
  esac
  # WF_D_QUIET records the finding without printing it (init reuses the probes)
  if [[ -n "${WF_D_QUIET:-}" ]]; then return 0; fi
  case $2 in
    error) wf_err "[$1] $3" ;;
    warn)  wf_warn "[$1] $3" ;;
    *)     wf_log "  ok [$1] $3" ;;
  esac
  return 0
}

wf_checks_json() {
  local out="[" i=0 id status detail sep=""
  while [[ $i -lt ${#WF_CHECK_IDS[@]} ]]; do
    wf_json_string id "${WF_CHECK_IDS[$i]}"
    wf_json_string detail "${WF_CHECK_DETAIL[$i]}"
    status=${WF_CHECK_STATUS[$i]}
    out+="$sep{\"id\":$id,\"status\":\"$status\",\"detail\":$detail}"
    sep=","
    i=$((i + 1))
  done
  printf '%s\n' "${out}]"
}

wf_cmd_doctor() {
  # shellcheck source=cmd-init.sh disable=SC1090
  . "$WF_HOME/lib/cmd-init.sh"
  wf_note "doctor: checking the environment, the repository and the GitHub-side configuration"
  wf_doctor_env
  wf_doctor_repo
  wf_doctor_config
  wf_doctor_github
  wf_doctor_files
  wf_doctor_v1
  wf_result_raw checks "$(wf_checks_json)"
  wf_result errors "$WF_D_ERRORS"
  wf_result warnings "$WF_D_WARNINGS"
  if [[ $WF_D_ERRORS -gt 0 ]]; then
    wf_fail "$WF_EXIT_FAIL" "doctor found $WF_D_ERRORS error(s) and $WF_D_WARNINGS warning(s)"
  fi
  if [[ $WF_D_WARNINGS -gt 0 ]]; then
    if [[ $WF_D_STALE -gt 0 ]]; then
      wf_next "run 'git wgse-flow init' to refresh the generated files, then run 'git wgse-flow doctor' again"
    else
      wf_next "fix the [warning] items above, then run 'git wgse-flow doctor' again"
    fi
  else
    wf_next "git wgse-flow init, when this repository is not set up yet"
  fi
  wf_finish "doctor: $WF_D_WARNINGS warning(s), no errors"
}

# ---- environment -------------------------------------------------------------

wf_doctor_env() {
  wf_d_check bash.version ok "bash $BASH_VERSION (bash 3.2 and newer are supported)"
  if wf_test git --version; then
    local gitver="" gv
    wf_capture gitver git --version
    gv=$(printf '%s' "$gitver" | sed -nE 's/^git version ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')
    if [[ -n "$gv" && "$(semver_compare "$gv" "$WF_GIT_MIN_VERSION" 2>/dev/null)" == -1 ]]; then
      wf_d_check git warn "git $gv is older than $WF_GIT_MIN_VERSION: release and hotfix finish need git merge-tree --write-tree for the back-merge dry run"
    else
      wf_d_check git ok "$gitver"
    fi
  else
    wf_d_check git error "git is not installed"
  fi
  if ! wf_test gh --version; then
    wf_d_check gh error "gh is not installed (https://cli.github.com)"; return 0
  fi
  WF_HAVE_GH=1
  local ghver=""
  wf_capture ghver gh --version
  ghver=${ghver%%$'\n'*}; ghver=${ghver#gh version }; ghver=${ghver%% *}
  if [[ "$(semver_compare "$ghver" "$WF_GH_MIN_VERSION" 2>/dev/null)" == -1 ]]; then
    wf_d_check gh warn "gh $ghver is older than the tested floor $WF_GH_MIN_VERSION"
  else
    wf_d_check gh ok "gh $ghver"
  fi
  if wf_test gh auth status; then
    WF_HAVE_AUTH=1
    wf_d_check gh.auth ok "gh is authenticated"
  else
    wf_d_check gh.auth error "gh is not authenticated: run 'gh auth login'"
  fi
}

# ---- repository --------------------------------------------------------------

wf_doctor_repo() {
  if wf_find_root; then
    wf_d_check repo.inside ok "inside work tree: $WF_ROOT"
  else
    wf_d_check repo.inside error "not inside a git repository"; return 0
  fi
  local remotes=""
  wf_capture remotes git remote
  if [[ -z "$remotes" ]]; then
    wf_d_check remote.origin error "no git remote is configured (this workflow needs one remote named origin)"; return 0
  fi
  [[ "$remotes" == *$'\n'* ]] && wf_warn "multiple remotes found; the engine only talks to 'origin'"
  if wf_test git remote get-url origin; then
    local url=""
    wf_capture url git remote get-url origin
    WF_HAVE_REPO=1
    wf_d_check remote.origin ok "origin -> $url"
  else
    wf_d_check remote.origin error "no remote named origin; this workflow expects exactly one remote named origin"
  fi
}

# ---- configuration file ------------------------------------------------------

wf_doctor_config() {
  [[ -n "$WF_ROOT" ]] || return 0
  local rc=0 i=0 unknown="" value
  wf_config_load || rc=$?
  if [[ $rc -eq 1 ]]; then
    wf_d_check config.file error "$(wf_config_path) is missing: run 'git wgse-flow init'"; return 0
  elif [[ $rc -eq 2 ]]; then
    wf_d_check config.file error "$(wf_config_path) is malformed: ${WF_LAST_ERR:-unknown error}"; return 0
  fi
  wf_d_check config.file ok "$(wf_config_path)"
  while [[ $i -lt ${#WF_CONF_KEYS[@]} ]]; do
    if wf_cfg_known "${WF_CONF_KEYS[$i]}"; then
      i=$((i + 1)); continue
    fi
    unknown="${unknown:+$unknown, }${WF_CONF_KEYS[$i]}"
    i=$((i + 1))
  done
  [[ -n "$unknown" ]] && wf_d_check config.keys warn "unknown configuration keys: $unknown"
  if [[ -z "$(wf_cfg releaser.team)" ]]; then
    wf_d_check config.team error "releaser.team is not set (expected '<org>/<team-slug>')"
  elif [[ "$(wf_cfg releaser.team)" != */* ]]; then
    wf_d_check config.team error "releaser.team must look like '<org>/<team-slug>', got '$(wf_cfg releaser.team)'"
  else
    wf_d_check config.team ok "releaser team: $(wf_cfg releaser.team)"
  fi
  local mv="$(wf_cfg engine.min_version)"
  if [[ -n "$mv" ]] && [[ "$(semver_compare "$WF_VERSION" "$mv" 2>/dev/null)" == -1 ]]; then
    wf_d_check engine.version error "this engine is $WF_VERSION but the project requires >= $mv"
  fi
  local kind pfx
  for kind in feature bugfix hotfix release; do
    pfx="$(wf_cfg "prefix.$kind")"
    if [[ "$pfx" =~ ^[A-Za-z][A-Za-z0-9_-]*/$ ]]; then
      wf_d_check "config.prefix.$kind" ok "$pfx"
    else
      wf_d_check "config.prefix.$kind" error "prefix '$pfx' must look like '<name>/' with plain letters, digits, '_' or '-' (no regex metacharacters)"
    fi
  done
}

# ---- GitHub-side configuration ----------------------------------------------

wf_doctor_github() {
  [[ $WF_HAVE_GH -eq 1 && $WF_HAVE_AUTH -eq 1 && $WF_HAVE_REPO -eq 1 ]] || return 0
  local repofull=""
  if ! wf_capture repofull gh repo view --json nameWithOwner --jq .nameWithOwner; then
    wf_d_check github.repo error "cannot resolve the repository through gh: ${WF_LAST_ERR:-unknown}"; return 0
  fi
  WF_REPO_FULL=$repofull
  WF_REPO_OWNER=${repofull%%/*}
  WF_REPO_NAME=${repofull#*/}
  wf_d_check github.repo ok "repository: $WF_REPO_FULL"

  local dev="$(wf_cfg branch.develop)" master="$(wf_cfg branch.product)"
  local default_branch=""
  wf_capture default_branch gh repo view --json defaultBranchRef --jq .defaultBranchRef.name || true
  if [[ "$default_branch" == "$dev" ]]; then
    wf_d_check github.default_branch ok "default branch is '$dev'"
  else
    wf_d_check github.default_branch error "the GitHub default branch is '${default_branch:-unknown}', not '$dev' (outside contributors branch from the default branch; issues auto-close only on it)"
  fi

  local viewer=""
  wf_capture viewer gh repo view --json viewerPermission --jq .viewerPermission || true
  case $viewer in
    ADMIN|MAINTAIN|WRITE) wf_d_check github.permission ok "your permission: $viewer" ;;
    *) wf_d_check github.permission error "your permission on this repository is '${viewer:-unknown}'; the engine is for Members with write access" ;;
  esac

  local owner_type="" allow_merge="" allow_squash="" allow_rebase=""
  wf_capture owner_type gh api "repos/{owner}/{repo}" --jq .owner.type || true
  wf_capture allow_merge gh api "repos/{owner}/{repo}" --jq .allow_merge_commit || true
  wf_capture allow_squash gh api "repos/{owner}/{repo}" --jq .allow_squash_merge || true
  wf_capture allow_rebase gh api "repos/{owner}/{repo}" --jq .allow_rebase_merge || true
  if [[ "$owner_type" != "Organization" ]]; then
    wf_d_check github.org error "the repository is not owned by an organization; the Releaser team mechanism needs one"
  fi
  local methods_missing=""
  [[ "$allow_merge" == true ]] || methods_missing="merge commits"
  [[ "$allow_squash" == true ]] || methods_missing="${methods_missing:+$methods_missing, }squash"
  [[ "$allow_rebase" == true ]] || methods_missing="${methods_missing:+$methods_missing, }rebase"
  if [[ -n "$methods_missing" ]]; then
    wf_d_check github.merge_methods warn "repository merge settings disable: $methods_missing. Enable all of them; the rulesets do the restricting (a disabled method breaks ruleset restrictions)"
  else
    wf_d_check github.merge_methods ok "all three merge methods are enabled; the rulesets restrict"
  fi

  local team="$(wf_cfg releaser.team)" team_ok=0 team_id=""
  if [[ "$team" == */* ]]; then
    local org=${team%%/*} slug=${team#*/}
    wf_capture team_id gh api "orgs/$org/teams/$slug" --jq .id && team_ok=1
    if [[ $team_ok -eq 1 ]]; then
      if [[ "$owner_type" == "Organization" ]]; then
        if [[ "$WF_REPO_OWNER" != "$org" ]]; then
          wf_d_check config.team warn "releaser.team '$team' belongs to a different organization than the repository owner '$WF_REPO_OWNER'"
        fi
      else
        wf_d_check config.team warn "the repository owner is not an organization; the team bypass cannot be verified against '$team'"
      fi
      # how much the team may do in this repository (the workflow needs write access);
      # one value per page, never an array: gh runs the filter once per page
      local slug_lc access="" arc=0
      slug_lc=$(printf '%s' "$slug" | tr 'A-Z' 'a-z')
      wf_capture access gh api "repos/{owner}/{repo}/teams" --paginate \
        --jq ".[] | select((.slug | ascii_downcase)==\"$slug_lc\") | .permission" || arc=$?
      access=${access%%$'\n'*}
      if [[ $arc -ne 0 ]]; then
        wf_d_check config.team.access warn "cannot read the Releaser team's access to this repository (${WF_LAST_ERR:-unknown})"
      else
        case $access in
          push|admin) wf_d_check config.team.access ok "the Releaser team has '$access' access to this repository" ;;
          "") wf_d_check config.team.access warn "the Releaser team has no access to this repository yet: gh api --method PUT orgs/$org/teams/$slug/repos/$WF_REPO_FULL -F permission=push" ;;
          *) wf_d_check config.team.access warn "the Releaser team has only '$access' access to this repository: gh api --method PUT orgs/$org/teams/$slug/repos/$WF_REPO_FULL -F permission=push" ;;
        esac
      fi
    else
      wf_d_check config.team warn "cannot read team '$team' through gh (${WF_LAST_ERR:-unknown}); is it an organization team you belong to?"
    fi
  fi
  WF_TEAM_ID=$team_id

  wf_doctor_labels
  wf_doctor_rulesets
}

wf_doctor_labels() {
  local names="" want kind
  # one name per line: gh runs a --jq filter once per page, and a list joined with
  # commas would come apart at every page boundary
  wf_capture names gh api "repos/{owner}/{repo}/labels" --paginate --jq '.[].name' || {
    wf_d_check labels warn "cannot list labels through gh (${WF_LAST_ERR:-unknown})"; return 0
  }
  for kind in feature bugfix hotfix release; do
    want="$(wf_cfg "label.$kind")"
    [[ -n "$want" ]] || continue
    if printf '%s\n' "$names" | grep -Fxq -- "$want"; then
      wf_d_check "labels.$kind" ok "'$want'"
    else
      wf_d_check "labels.$kind" warn "label '$want' does not exist in the repository yet (publish skips missing labels)"
    fi
  done
}

# wf_ref_matches REF PAT DEFAULT_BRANCH: does a ruleset include/exclude pattern match?
wf_ref_matches() {
  local ref=$1 pat=$2 default_branch=$3
  case $pat in
    "~ALL") return 0 ;;
    "~DEFAULT_BRANCH") [[ "$ref" == "refs/heads/$default_branch" ]] && return 0 ;;
  esac
  [[ "$ref" == "$pat" ]] && return 0
  [[ "$ref" == "refs/heads/$pat" ]] && return 0
  [[ "$pat" == refs/heads/* && "$ref" == $pat ]] && return 0
  [[ "$ref" == $pat ]] && return 0
  return 1
}

# wf_ruleset_covers RS_ID BRANCH DEFAULT_BRANCH: does this ruleset's include list match
# the branch (or the tag pattern)? RS_INCLUDE is its conditions.
wf_ruleset_covers() {
  local rs_id=$1 branch=$2 default_branch=$3 pat
  local pat_list=${RS_INCLUDE:-}
  [[ -n "$pat_list" ]] || return 1
  local IFS=','
  for pat in $pat_list; do
    wf_ref_matches "refs/heads/$branch" "$pat" "$default_branch" && return 0
    wf_ref_matches "$branch" "$pat" "$default_branch" && return 0
  done
  return 1
}

# wf_ruleset_has_releaser_bypass: RS_BYPASS holds "id:mode" pairs of Team actors.
# Sets WF_BYPASS_TEAM (the Releaser team is a bypass actor), WF_BYPASS_TEAM_MODE (that
# actor's bypass mode) and WF_BYPASS_TEAM_PR (the mode is pull_request).
wf_ruleset_has_releaser_bypass() {
  WF_BYPASS_TEAM=0
  WF_BYPASS_TEAM_PR=0
  WF_BYPASS_TEAM_MODE=""
  if [[ -z "$WF_TEAM_ID" ]]; then
    WF_BYPASS_UNVERIFIABLE=1
    return 0
  fi
  local pair id mode
  local IFS=','
  for pair in ${RS_BYPASS:-}; do
    id=${pair%%:*}; mode=${pair#*:}
    if [[ "$id" == "$WF_TEAM_ID" ]]; then
      WF_BYPASS_TEAM=1
      WF_BYPASS_TEAM_MODE=$mode
      [[ "$mode" == pull_request ]] && WF_BYPASS_TEAM_PR=1
    fi
  done
  return 0
}

# wf_scan_branch_rulesets BRANCH DEFAULT_BRANCH: walk the branch rulesets that cover
# BRANCH and collect what they enforce into SCAN_* variables. Rulesets that exist but
# are not active are remembered by name in SCAN_DISABLED so doctor can point at them.
wf_scan_branch_rulesets() {
  local branch=$1 default_branch=$2
  local list="" rs_id rs_target rs_enf rs_name line detail_json
  SCAN_PR=0; SCAN_MERGE=""; SCAN_APPROVALS=""
  SCAN_STATUS=0; SCAN_CONTEXTS=""; SCAN_NFF=0; SCAN_DEL=0; SCAN_UPDATE=0
  SCAN_UPDATE_BYPASS=0; SCAN_APPROVALS_BYPASS=0; SCAN_UNVERIFIABLE=0
  SCAN_DISABLED=""
  wf_capture list gh api "repos/{owner}/{repo}/rulesets?per_page=100" --paginate --jq '[.[] | ((.id|tostring) + "\t" + .target + "\t" + .enforcement + "\t" + .name)] | join("\n")' || {
    wf_d_check "rulesets.$branch" warn "cannot list rulesets through gh (${WF_LAST_ERR:-unknown})"; return 0
  }
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    rs_id=${line%%$'\t'*};      line=${line#*$'\t'}
    rs_target=${line%%$'\t'*};  line=${line#*$'\t'}
    rs_enf=${line%%$'\t'*};     rs_name=${line#*$'\t'}
    [[ "$rs_target" == branch ]] || continue
    detail_json=""
    if ! wf_capture detail_json gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '[.rules[].type] | join(",")'; then
      wf_d_check "rulesets.$branch" warn "cannot read ruleset $rs_id (${WF_LAST_ERR:-unknown})"; continue
    fi
    local rs_rules=$detail_json include="" bypass="" approvals=0
    wf_capture include gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '.conditions.ref_name.include // [] | join(",")' || true
    wf_capture bypass gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '[.bypass_actors[]? | select(.actor_type=="Team") | ((.actor_id|tostring) + ":" + (.bypass_mode // "always"))] | join(",")' || true
    wf_capture approvals gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '[.rules[] | select(.type=="pull_request") | (.parameters.required_approving_review_count // 0)] | join(",")' || true
    RS_INCLUDE=$include; RS_BYPASS=$bypass
    wf_ruleset_has_releaser_bypass
    wf_ruleset_covers "$rs_id" "$branch" "$default_branch" || continue
    if [[ "$rs_enf" != active && "$rs_enf" != enabled ]]; then
      [[ "$rs_rules" == *pull_request* ]] && SCAN_DISABLED="${SCAN_DISABLED:+$SCAN_DISABLED,}$rs_name"
      continue
    fi
    [[ "$rs_rules" == *pull_request* ]] && SCAN_PR=1
    [[ "$rs_rules" == *non_fast_forward* ]] && SCAN_NFF=1
    [[ "$rs_rules" == *deletion* ]] && SCAN_DEL=1
    [[ "$rs_rules" == *update* ]] && SCAN_UPDATE=1
    [[ "$rs_rules" == *required_status_checks* ]] && SCAN_STATUS=1
    local mm=""
    wf_capture mm gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '[.rules[] | select(.type=="pull_request") | (.parameters.allowed_merge_methods // []) | join("+")] | join(",")' || true
    mm=${mm//+/,}
    [[ -n "$mm" ]] && SCAN_MERGE="${SCAN_MERGE:+$SCAN_MERGE,}$mm"
    [[ -n "$approvals" && "$approvals" != 0 ]] && SCAN_APPROVALS="${SCAN_APPROVALS:+$SCAN_APPROVALS,}$approvals"
    # a bypass only matters on the rule it exempts: match it inside this ruleset
    if [[ $WF_BYPASS_TEAM_PR -eq 1 ]]; then
      [[ -n "$approvals" && "$approvals" != 0 ]] && SCAN_APPROVALS_BYPASS=1
      [[ "$rs_rules" == *update* ]] && SCAN_UPDATE_BYPASS=1
    fi
    local ctxs=""
    wf_capture ctxs gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '[.rules[] | select(.type=="required_status_checks") | ((.parameters.required_status_checks // [])[] | .context)] | join(",")' || true
    [[ -n "$ctxs" ]] && SCAN_CONTEXTS="${SCAN_CONTEXTS:+$SCAN_CONTEXTS,}$ctxs"
    [[ -n "$bypass" && -z "$WF_TEAM_ID" ]] && SCAN_UNVERIFIABLE=1
  done <<< "$list"
  return 0
}

wf_doctor_rulesets() {
  [[ $WF_HAVE_GH -eq 1 && $WF_HAVE_AUTH -eq 1 && $WF_HAVE_REPO -eq 1 ]] || return 0
  local dev="$(wf_cfg branch.develop)" master="$(wf_cfg branch.product)"

  wf_scan_branch_rulesets "$dev" "$default_branch"
  [[ -n "$SCAN_DISABLED" ]] && wf_d_check "rulesets.$dev.disabled" warn "disabled rulesets also cover $dev: $SCAN_DISABLED (their Enforcement status must be Active)"
  if [[ $SCAN_PR -eq 1 ]]; then
    wf_d_check "rulesets.$dev.pr" ok "a pull request rule applies to $dev"
  else
    wf_d_check "rulesets.$dev.pr" error "no active ruleset requires pull requests on $dev"
  fi
  local has_squash=0 has_merge=0 has_rebase=0
  case ",$SCAN_MERGE," in *",squash,"*) has_squash=1 ;; esac
  case ",$SCAN_MERGE," in *",merge,"*) has_merge=1 ;; esac
  case ",$SCAN_MERGE," in *rebase*) has_rebase=1 ;; esac
  if [[ $has_squash -eq 1 && $has_merge -eq 1 && $has_rebase -eq 0 ]]; then
    wf_d_check "rulesets.$dev.methods" ok "$dev allows squash and merge commits (work lands squashed by convention; the back-merge uses a merge commit)"
  else
    wf_d_check "rulesets.$dev.methods" error "$dev must allow squash and merge commits and forbid rebase: GitHub does not let a bypass actor escape the merge-type rule, so squash-only there would make the back-merge impossible"
  fi
  if [[ -n "$SCAN_APPROVALS" ]]; then
    if [[ $SCAN_APPROVALS_BYPASS -eq 1 ]]; then
      wf_d_check "rulesets.$dev.bypass" ok "the Releaser team can bypass the approvals on pull requests"
    elif [[ $SCAN_UNVERIFIABLE -eq 1 ]]; then
      wf_d_check "rulesets.$dev.bypass" warn "cannot verify the Releaser team bypass (no permission to read the ruleset's bypass list)"
    else
      wf_d_check "rulesets.$dev.bypass" error "approvals are required on $dev but the Releaser team cannot bypass them; the back-merge would wait for a review"
    fi
  else
    wf_d_check "rulesets.$dev.approvals" warn "no required approvals on $dev (fine for a small team; add them with a Releaser bypass when reviewers join)"
  fi
  if [[ "$SCAN_CONTEXTS" == *"$WF_CHECK_NAME"* ]]; then
    wf_d_check "rulesets.$dev.check" ok "required status check '$WF_CHECK_NAME' applies to $dev"
  else
    wf_d_check "rulesets.$dev.check" error "the required status check '$WF_CHECK_NAME' is missing on $dev"
  fi
  [[ $SCAN_NFF -eq 1 ]] && wf_d_check "rulesets.$dev.force_push" ok "force pushes are blocked on $dev" || wf_d_check "rulesets.$dev.force_push" error "force pushes are not blocked on $dev"
  [[ $SCAN_DEL -eq 1 ]] && wf_d_check "rulesets.$dev.deletion" ok "deletions are blocked on $dev" || wf_d_check "rulesets.$dev.deletion" warn "deletions are not blocked on $dev"

  wf_scan_branch_rulesets "$master" "$default_branch"
  if [[ $SCAN_UPDATE -eq 1 && $SCAN_UPDATE_BYPASS -eq 1 ]]; then
    wf_d_check "rulesets.$master.updates" ok "only the Releaser team can update $master, and only through pull requests"
  elif [[ $SCAN_UNVERIFIABLE -eq 1 ]]; then
    wf_d_check "rulesets.$master.updates" warn "cannot verify who may update $master (no permission to read the bypass list)"
  else
    wf_d_check "rulesets.$master.updates" error "$master has no 'Restrict updates' rule limited to the Releaser team"
  fi
  case ",$SCAN_MERGE," in
    *",merge,"*) wf_d_check "rulesets.$master.merge" ok "$master is merge-commit-only" ;;
    *) wf_d_check "rulesets.$master.merge" error "$master is not restricted to merge commits; squash or rebase there would break the back-merge" ;;
  esac
  [[ $SCAN_NFF -eq 1 ]] && wf_d_check "rulesets.$master.force_push" ok "force pushes are blocked on $master" || wf_d_check "rulesets.$master.force_push" error "force pushes are not blocked on $master"
  [[ "$SCAN_CONTEXTS" == *"$WF_CHECK_NAME"* ]] || wf_d_check "rulesets.$master.check" warn "the required status check '$WF_CHECK_NAME' is missing on $master"

  wf_doctor_tag_rules
}

wf_doctor_tag_rules() {
  local list="" line rs_id rs_target detail rules include bypass found=0
  wf_capture list gh api "repos/{owner}/{repo}/rulesets?per_page=100" --paginate --jq '[.[] | select(.enforcement=="active" or .enforcement=="enabled") | ((.id|tostring) + "\t" + .target)] | join("\n")' || return 0
  while IFS= read -r line; do
    [[ -n "$line" ]] || continue
    rs_id=${line%%$'\t'*}; rs_target=${line#*$'\t'}
    [[ "$rs_target" == tag ]] || continue
    wf_capture rules gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '[.rules[].type] | join(",")' || continue
    wf_capture include gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '.conditions.ref_name.include // [] | join(",")' || true
    wf_capture bypass gh api "repos/{owner}/{repo}/rulesets/$rs_id" --jq '[.bypass_actors[]? | select(.actor_type=="Team") | ((.actor_id|tostring) + ":" + (.bypass_mode // "always"))] | join(",")' || true
    RS_INCLUDE=$include; RS_BYPASS=$bypass
    WF_BYPASS_TEAM=0; WF_BYPASS_TEAM_PR=0; WF_BYPASS_TEAM_MODE=""
    wf_ruleset_has_releaser_bypass
    local pat covers=0
    local IFS=','
    for pat in ${RS_INCLUDE:+${RS_INCLUDE}}; do
      [[ "$pat" == v\* || "$pat" == "refs/tags/v*" || "$pat" == "~ALL" ]] && covers=1
    done
    unset IFS
    if [[ $covers -eq 1 && "$rules" == *creation* && "$rules" == *update* && "$rules" == *deletion* ]]; then
      found=1
      # The design gives the Releaser team a plain ("always") bypass on version tags:
      # a tag is not a pull request, so "for pull requests only" is the wrong mode.
      if [[ $WF_BYPASS_TEAM -eq 1 && -n "$WF_TEAM_ID" ]]; then
        if [[ "$WF_BYPASS_TEAM_MODE" == always ]]; then
          wf_d_check "rulesets.tags" ok "version tags are restricted to the Releaser team (ruleset $rs_id)"
        else
          wf_d_check "rulesets.tags" warn "the Releaser team's bypass on ruleset $rs_id has mode '$WF_BYPASS_TEAM_MODE'; the design uses 'always' for tags"
        fi
      elif [[ -n "$bypass" ]]; then
        wf_d_check "rulesets.tags" warn "version tags are restricted, but the Releaser team bypass could not be verified (ruleset $rs_id)"
      else
        wf_d_check "rulesets.tags" warn "version tags are restricted, but not to the Releaser team (ruleset $rs_id)"
      fi
      break
    fi
  done <<< "$list"
  [[ $found -eq 1 ]] || wf_d_check "rulesets.tags" error "no ruleset restricts the creation of 'v*' tags to the Releaser team"
}

# ---- generated files and v1 leftovers ---------------------------------------

wf_doctor_files() {
  [[ -n "$WF_ROOT" ]] || return 0
  local gh_dir="$WF_ROOT/.github"
  if [[ -f "$gh_dir/PULL_REQUEST_TEMPLATE.md" || -f "$gh_dir/pull_request_template.md" || -d "$gh_dir/PULL_REQUEST_TEMPLATE" || -d "$gh_dir/pull_request_template" ]]; then
    wf_d_check files.pr_template ok "pull request template found"
  else
    wf_d_check files.pr_template warn "no pull request template under .github/ (publish fills the body from it)"
  fi
  if [[ -f "$gh_dir/ISSUE_TEMPLATE.md" || -d "$gh_dir/ISSUE_TEMPLATE" ]]; then
    wf_d_check files.issue_templates ok "issue templates found"
  else
    wf_d_check files.issue_templates warn "no issue templates under .github/ (issues are the team's task and bug units)"
  fi
  wf_doctor_artifacts
}

wf_doctor_v1() {
  [[ -n "$WF_ROOT" ]] || return 0
  local keys=""
  wf_capture keys git config --local --name-only --get-regexp '^amc-gitflow-rs\.' || return 0
  wf_d_check v1.leftovers warn "v1 leftovers in .git/config: $(echo "$keys" | tr '\n' ' ')"
  if [[ $WF_YES -eq 1 ]]; then
    wf_warn "v1 leftovers were not removed (--yes/--agent never prompts); remove them with: git config --local --remove-section amc-gitflow-rs"
    return 0
  fi
  [[ -t 0 ]] || return 0
  local answer=""
  printf '%s' "wgse-flow: remove the v1 keys from this clone's .git/config? [y/N] " >&2
  IFS= read -r answer || answer=""
  [[ "$answer" == y || "$answer" == Y ]] || return 0
  local k
  while IFS= read -r k; do
    [[ -n "$k" ]] || continue
    git config --local --unset-all "$k" 2>/dev/null || true
  done <<< "$keys"
  wf_d_check v1.leftovers ok "v1 keys removed from this clone"
}
