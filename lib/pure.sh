#!/usr/bin/env bash
# pure.sh - pure functions: semantic versions, names, slugs, titles. No side effects.
# Regex matching runs under LC_ALL=C so that ASCII classes stay byte-wise and behave
# the same on every platform (bash 3.2 included).

[[ -n "${_WF_PURE_LOADED:-}" ]] && return 0
_WF_PURE_LOADED=1

# ---- semantic versions -------------------------------------------------------

# semver_valid X.Y.Z: sets SEM_MAJOR / SEM_MINOR / SEM_PATCH; returns 1 when invalid.
semver_valid() {
  local LC_ALL=C
  local re='^([0-9]+)\.([0-9]+)\.([0-9]+)$'
  [[ $1 =~ $re ]] || return 1
  SEM_MAJOR=${BASH_REMATCH[1]}
  SEM_MINOR=${BASH_REMATCH[2]}
  SEM_PATCH=${BASH_REMATCH[3]}
}

# semver_compare A B: prints -1, 0 or 1. Both must be valid X.Y.Z.
semver_compare() {
  semver_valid "$1" || return 2
  local a_major=$SEM_MAJOR a_minor=$SEM_MINOR a_patch=$SEM_PATCH
  semver_valid "$2" || return 2
  if (( 10#$a_major != 10#$SEM_MAJOR )); then
    if (( 10#$a_major > 10#$SEM_MAJOR )); then echo 1; else echo -1; fi
  elif (( 10#$a_minor != 10#$SEM_MINOR )); then
    if (( 10#$a_minor > 10#$SEM_MINOR )); then echo 1; else echo -1; fi
  elif (( 10#$a_patch != 10#$SEM_PATCH )); then
    if (( 10#$a_patch > 10#$SEM_PATCH )); then echo 1; else echo -1; fi
  else
    echo 0
  fi
}

# semver_bump X.Y.Z major|minor|patch: prints the bumped version.
semver_bump() {
  semver_valid "$1" || { wf_err "semver_bump: invalid version '$1'"; return 1; }
  case $2 in
    major) echo "$((10#$SEM_MAJOR + 1)).0.0" ;;
    minor) echo "$((10#$SEM_MAJOR)).$((10#$SEM_MINOR + 1)).0" ;;
    patch) echo "$((10#$SEM_MAJOR)).$((10#$SEM_MINOR)).$((10#$SEM_PATCH + 1))" ;;
    *) wf_err "semver_bump: unknown bump '$2'"; return 1 ;;
  esac
}

# version_from_tag TAG: X.Y.Z from a vX.Y.Z tag; returns 1 otherwise.
version_from_tag() {
  local LC_ALL=C
  local re='^v([0-9]+\.[0-9]+\.[0-9]+)$'
  [[ $1 =~ $re ]] || return 1
  printf '%s\n' "${BASH_REMATCH[1]}"
}

# latest_version (stdin: tag names): prints the X.Y.Z of the highest vX.Y.Z tag,
# ignoring anything that is not a plain vX.Y.Z. Returns 1 when there is none.
latest_version() {
  local tag v best=
  while IFS= read -r tag; do
    [[ -n "$tag" ]] || continue
    v=$(version_from_tag "$tag") || continue
    if [[ -z "$best" ]] || [[ "$(semver_compare "$v" "$best")" == 1 ]]; then best=$v; fi
  done
  [[ -n "$best" ]] && printf '%s\n' "$best"
}

# ---- releases ----------------------------------------------------------------

# release_name_ok NAME: a Release Name is letters and digits only, starting with a letter.
release_name_ok() {
  local LC_ALL=C
  local re='^[A-Za-z][A-Za-z0-9]*$'
  [[ $1 =~ $re ]]
}

# release_resolve SPEC [CURRENT_VERSION]: print the Version a Release starts with.
# SPEC is minor, major, or an explicit X.Y.0. A patch bump is refused: patches come
# only from Hotfix (ADR 0008). CURRENT_VERSION is empty when the repo has no tag yet,
# and then only an explicit X.Y.0 is accepted.
release_resolve() {
  local spec=$1 current=${2:-}
  if [[ "$spec" == minor || "$spec" == major ]]; then
    if [[ -z "$current" ]]; then
      wf_err "release_resolve: the first release needs an explicit 'X.Y.0 <Name>', not '$spec'"
      return 1
    fi
    semver_bump "$current" "$spec"
    return 0
  fi
  if ! semver_valid "$spec" || [[ "$SEM_PATCH" != 0 ]]; then
    wf_err "release_resolve: '$spec' is not an 'X.Y.0' Version (z must be 0; patches come from Hotfix)"
    return 1
  fi
  if [[ -z "$current" ]]; then
    printf '%s\n' "$spec"
    return 0
  fi
  local minor_next major_next
  minor_next=$(semver_bump "$current" minor) || return 1
  major_next=$(semver_bump "$current" major) || return 1
  if [[ "$spec" == "$minor_next" || "$spec" == "$major_next" ]]; then
    printf '%s\n' "$spec"
    return 0
  fi
  wf_err "release_resolve: '$spec' must be the minor or major bump of the current Version '$current' (i.e. '$minor_next' or '$major_next')"
  return 1
}

# ---- branch names ------------------------------------------------------------

# slug_ok SLUG: lowercase ASCII letters and digits, joined by single hyphens.
slug_ok() {
  local LC_ALL=C
  local re='^[a-z0-9]+(-[a-z0-9]+)*$'
  [[ $1 =~ $re ]]
}

# slug_from_title TITLE: derive the slug from the ASCII letters and digits of an Issue
# title. Other characters (including existing hyphens) act as separators and collapse;
# the slug is never truncated. Returns 1 when nothing ASCII-alphanumeric remains, in
# which case the caller asks for --slug.
slug_from_title() {
  local LC_ALL=C
  local s=$1 pat='+([^a-z0-9])' had_extglob=0
  shopt -q extglob && had_extglob=1
  shopt -s extglob
  s=$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]')
  s=${s//$pat/-}
  [[ $s == -* ]] && s=${s#-}
  [[ $s == *- ]] && s=${s%-}
  (( had_extglob )) || shopt -u extglob
  [[ -n "$s" ]] && slug_ok "$s" && printf '%s\n' "$s"
}

# branch_parse BRANCH PF PB PH PR: parse a work branch name. PF/PB/PH/PR are the four
# configured prefixes (which must not contain regex metacharacters; doctor checks that).
# On success sets BR_KIND (feature|bugfix|hotfix|release) and BR_ISSUE + BR_SLUG, or
# BR_VERSION + BR_NAME for a release branch; returns 1 otherwise.
branch_parse() {
  local LC_ALL=C
  local branch=$1 pf=$2 pb=$3 ph=$4 pr=$5 kind re
  for kind in feature bugfix hotfix release; do
    case $kind in
      feature) re="^${pf}([0-9]+)-(.+)$" ;;
      bugfix)  re="^${pb}([0-9]+)-(.+)$" ;;
      hotfix)  re="^${ph}([0-9]+)-(.+)$" ;;
      release) re="^${pr}([0-9]+\.[0-9]+\.[0-9]+)_([A-Za-z][A-Za-z0-9]*)$" ;;
    esac
    if [[ $branch =~ $re ]]; then
      BR_KIND=$kind
      if [[ $kind == release ]]; then
        BR_VERSION=${BASH_REMATCH[1]}; BR_NAME=${BASH_REMATCH[2]}; BR_ISSUE=""; BR_SLUG=""
      else
        BR_ISSUE=${BASH_REMATCH[1]}; BR_SLUG=${BASH_REMATCH[2]}; BR_VERSION=""; BR_NAME=""
      fi
      return 0
    fi
  done
  return 1
}

# ---- PR titles ---------------------------------------------------------------

WF_CC_TYPES_FEATURE="feat docs style refactor perf test build ci chore revert"
WF_CC_TYPES_FIX="fix revert"
WF_CC_TYPES_RELEASE="release"

# title_parse TITLE: set TITLE_TYPE, TITLE_SCOPE, TITLE_BREAKING (0|1) and TITLE_DESC.
# Returns 1 when TITLE is not a Conventional Commits subject.
title_parse() {
  local LC_ALL=C
  local re='^([A-Za-z]+)(\(([^()]*)\))?(!)?: ([^ ].*)$'
  [[ $1 =~ $re ]] || return 1
  TITLE_TYPE=${BASH_REMATCH[1]}
  TITLE_SCOPE=${BASH_REMATCH[3]}
  TITLE_BREAKING=0
  [[ -n "${BASH_REMATCH[4]}" ]] && TITLE_BREAKING=1
  TITLE_DESC=${BASH_REMATCH[5]}
}

# title_types_for KIND: print the allowed Conventional Commits types (ADR 0012).
title_types_for() {
  case $1 in
    feature) echo "$WF_CC_TYPES_FEATURE" ;;
    bugfix|hotfix) echo "$WF_CC_TYPES_FIX" ;;
    release) echo "$WF_CC_TYPES_RELEASE" ;;
    *) return 1 ;;
  esac
}

# title_type_ok KIND TYPE: is TYPE allowed on a PR of this kind?
title_type_ok() {
  local t
  for t in $(title_types_for "$1"); do [[ $t == "$2" ]] && return 0; done
  return 1
}

# title_check KIND TITLE: print nothing and return 0 when the title is valid for the
# kind; otherwise print a one-line English reason and return 1.
title_check() {
  local kind=$1 title=$2
  title_parse "$title" || { echo "title is not a Conventional Commits subject ('<type>[scope]: description')"; return 1; }
  if ! title_type_ok "$kind" "$TITLE_TYPE"; then
    echo "title type '$TITLE_TYPE' is not allowed on a $kind branch (allowed: $(title_types_for "$kind"))"
    return 1
  fi
  return 0
}

# title_default KIND ISSUE_TITLE [ISSUE_NUMBER]: the default PR title.
title_default() {
  local kind=$1 issue_title=$2 issue_number=${3:-} type
  case $kind in
    feature) type=feat ;;
    bugfix|hotfix) type=fix ;;
    release) type=release ;;
    *) return 1 ;;
  esac
  if [[ -n "$issue_number" ]]; then
    printf '%s: %s (#%s)\n' "$type" "$issue_title" "$issue_number"
  else
    printf '%s: %s\n' "$type" "$issue_title"
  fi
}

# kind_guess_from_type TYPE: infer the work kind of a fork PR from its title type.
# Fork PRs always target develop, so they are features; `fix` suggests a bugfix and
# `release` a release. `revert` stays a feature: it may belong to Feature or Fix, and
# only the branch name decides on a same-repo branch.
kind_guess_from_type() {
  case $1 in
    fix) echo bugfix ;;
    release) echo release ;;
    *) echo feature ;;
  esac
}
