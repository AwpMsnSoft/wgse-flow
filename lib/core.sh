#!/usr/bin/env bash
# core.sh - shared machinery for wgse-flow. Sourced by git-wgse-flow; never run directly.
#
# Invariants (see docs/architecture.md):
#   - stdout carries exactly one thing: the JSON object when --json is given, the final
#     summary otherwise. Everything child processes print goes to stderr.
#   - the engine keeps no state. Everything is derived from git and GitHub.
#   - configuration is data, never code: wgse-flow.conf is parsed, never sourced.
#   - bash 3.2 compatible (macOS ships it). No jq: structured output goes through gh --jq.
#     Empty-array expansions always use the "${arr[@]+${arr[@]}}" idiom (set -u on bash 3.2).

WF_VERSION="0.6.0"
WF_CONFIG_NAME="wgse-flow.conf"
WF_CHECK_NAME="wgse-flow/check"
WF_GH_MIN_VERSION="2.53.0"   # `gh pr update-branch` (used by sync) first shipped in 2.53.0 (2024-07-17); the other gh calls the engine makes are older
WF_GIT_MIN_VERSION="2.38.0"  # `git merge-tree --write-tree`, the back-merge dry run in release/hotfix finish (2022-10)
WF_CR=$'\r'                 # templates and generated files are compared without CR bytes

WF_EXIT_OK=0
WF_EXIT_FAIL=1
WF_EXIT_USAGE=2
WF_EXIT_PRECHECK=3
WF_EXIT_PERMISSION=4
WF_EXIT_WAIT=5
WF_EXIT_EXTFAIL=6

# ---- runtime state ----------------------------------------------------------

WF_AGENT=0          # caller declared itself an AI committer
WF_MODE=strict      # AI boundary: strict | permissive
WF_YES=0            # non-interactive
WF_DRY_RUN=0
WF_JSON=0
WF_PLAIN_OUT=0      # set for --help, which is always plain text
WF_COMMAND=""       # canonical command, e.g. "feature start"
WF_NEXT=""          # suggested next action
WF_ERROR=""         # failure message
WF_SUMMARY=""       # human summary printed on exit
WF_RESULT=()        # key value key value ... for the JSON object
WF_RAW=()           # key raw-json ... for the JSON object
WF_ROOT=""          # work tree root of the current repository
WF_TMPDIR=""
WF_LAST_ERR=""      # stderr of the last captured child process
WF_CONF_KEYS=()
WF_CONF_VALUES=()

# ---- logging (always to stderr) ---------------------------------------------

wf_log()  { printf '%s\n' "$*" >&2; }
wf_note() { printf 'wgse-flow: %s\n' "$*" >&2; }
wf_warn() { printf 'wgse-flow: warning: %s\n' "$*" >&2; }
wf_err()  { printf 'wgse-flow: error: %s\n' "$*" >&2; }

# ---- finishing ---------------------------------------------------------------

# wf_fail CODE MESSAGE [NEXT]: report a failure and exit with CODE.
wf_fail() {
  WF_OK=0
  WF_ERROR=$2
  WF_NEXT=${3:-}
  WF_SUMMARY="wgse-flow: error: $2"
  exit "$1"
}

# wf_next TEXT: record the suggested next action (emitted by wf_on_exit).
wf_next() { WF_NEXT=$1; }

# wf_finish [MESSAGE]: successful end of a command.
wf_finish() {
  WF_SUMMARY=${1:-}
  [[ -n "$WF_SUMMARY" ]] || WF_SUMMARY="wgse-flow: ok. next: ${WF_NEXT:-none}"
  exit 0
}

wf_on_err() {
  local rc=$? cmd=$BASH_COMMAND
  wf_fail "$WF_EXIT_EXTFAIL" "unexpected failure (exit $rc): $cmd"
}

wf_json_string() {
  # wf_json_string VAR STRING: VAR := STRING as a quoted JSON string.
  local s=$2 ctrl
  ctrl=$'[\001-\010\013\014\016-\037]'
  s=${s//\\/\\\\}
  s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}
  s=${s//$'\r'/\\r}
  s=${s//$'\t'/\\t}
  s=${s//$ctrl/?}
  printf -v "$1" '"%s"' "$s"
}

wf_print_json() {
  local out="{" k v next i=0 kv
  if [[ -n "$WF_NEXT" ]]; then wf_json_string next "$WF_NEXT"; else next=null; fi
  out+='"ok":'$([[ $WF_OK -eq 1 ]] && echo true || echo false)
  wf_json_string v "$WF_COMMAND"; out+=',"command":'"$v"
  out+=',"next":'"$next"
  if [[ -n "$WF_ERROR" ]]; then wf_json_string v "$WF_ERROR"; out+=',"error":'"$v"; fi
  while [[ $i -lt ${#WF_RESULT[@]} ]]; do
    wf_json_string v "${WF_RESULT[$((i + 1))]}"
    printf -v kv ',"%s":%s' "${WF_RESULT[$i]}" "$v"
    out+="$kv"; i=$((i + 2))
  done
  i=0
  while [[ $i -lt ${#WF_RAW[@]} ]]; do
    printf -v kv ',"%s":%s' "${WF_RAW[$i]}" "${WF_RAW[$((i + 1))]}"
    out+="$kv"; i=$((i + 2))
  done
  printf '%s\n' "${out}}"
}

wf_on_exit() {
  local rc=$?
  [[ -n "$WF_TMPDIR" && -d "$WF_TMPDIR" ]] && rm -rf "$WF_TMPDIR"
  if [[ $WF_PLAIN_OUT -eq 0 ]]; then
    if [[ $WF_JSON -eq 1 ]]; then wf_print_json; else [[ -n "$WF_SUMMARY" ]] && printf '%s\n' "$WF_SUMMARY"; fi
  fi
  exit "$rc"
}

# ---- result keys -------------------------------------------------------------

wf_result() {
  local i=0
  while [[ $i -lt ${#WF_RESULT[@]} ]]; do
    if [[ "${WF_RESULT[$i]}" == "$1" ]]; then WF_RESULT[$((i+1))]=$2; return 0; fi
    i=$((i+2))
  done
  WF_RESULT+=("$1" "$2")
}

wf_result_raw() {
  local i=0
  while [[ $i -lt ${#WF_RAW[@]} ]]; do
    if [[ "${WF_RAW[$i]}" == "$1" ]]; then WF_RAW[$((i+1))]=$2; return 0; fi
    i=$((i+2))
  done
  WF_RAW+=("$1" "$2")
}

# wf_json_list VALUES...: a JSON array of strings.
wf_json_list() {
  local out="[" sep="" v j
  for v in "$@"; do
    wf_json_string j "$v"
    out+="$sep$j"
    sep=","
  done
  printf '%s]' "$out"
}

# ---- child processes ---------------------------------------------------------

wf_tmp_init() {
  WF_TMPDIR="$(mktemp -d "${TMPDIR:-/tmp}/wgse-flow.XXXXXX")" || wf_fail "$WF_EXIT_FAIL" "cannot create a temporary directory"
}

wf_describe() { printf '%s %s' "$1" "${2:-}"; }

# wf_run CMD...: run a child process with its stdout sent to stderr; failure is exit 6.
wf_run() {
  local rc=0
  "$@" 1>&2 || rc=$?
  [[ $rc -eq 0 ]] && return 0
  wf_fail "$WF_EXIT_EXTFAIL" "$(wf_describe "$@") failed with exit code $rc"
}

# wf_capture VAR CMD...: capture a child's stdout (trailing newlines trimmed) into VAR,
# pass its stderr through, remember it in WF_LAST_ERR and return the child's exit code.
wf_capture() {
  local __var=$1; shift
  local __out= __rc=0 __err="$WF_TMPDIR/stderr"
  __out="$("$@" 2>"$__err")" || __rc=$?
  if [[ -s "$__err" ]]; then
    cat "$__err" >&2
    WF_LAST_ERR="$(<"$__err")"
  else
    WF_LAST_ERR=""
  fi
  printf -v "$__var" '%s' "$__out"
  return "$__rc"
}

# wf_test CMD...: run a child silently; returns its exit code, stderr in WF_LAST_ERR.
wf_test() {
  local rc=0 __err="$WF_TMPDIR/stderr"
  "$@" >/dev/null 2>"$__err" || rc=$?
  WF_LAST_ERR="$(<"$__err")"
  return "$rc"
}

# ---- preflight and steps -----------------------------------------------------

# wf_precheck DESCRIPTION CHECK...: read-only check; any failure stops with exit 3 before
# the first mutation. The check's stderr becomes part of the error message.
wf_precheck() {
  local desc=$1; shift
  local rc=0 err
  err="$("$@" 2>&1 >/dev/null)" || rc=$?
  if [[ $rc -ne 0 ]]; then
    [[ -n "$err" ]] || err="check failed"
    wf_fail "$WF_EXIT_PRECHECK" "$desc: $err"
  fi
  wf_log "  precheck ok: $desc"
}

# wf_step DESCRIPTION STEP...: run one ensure-style step. A step looks at the world
# first and returns 0 without doing anything when the step is already done. A step's
# stdout goes to stderr: stdout carries only the command's final output.
wf_step() {
  local desc=$1; shift
  if [[ $WF_DRY_RUN -eq 1 ]]; then wf_log "  dry-run: would $desc"; return 0; fi
  wf_log "  $desc"
  "$@" 1>&2 || wf_fail "$WF_EXIT_EXTFAIL" "step failed: $desc"
}

# ---- configuration ----------------------------------------------------------

wf_find_root() {
  WF_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { WF_ROOT=""; return 1; }
}

wf_config_path() { printf '%s/%s' "$WF_ROOT" "$WF_CONFIG_NAME"; }

# wf_config_parse FILE: read a configuration file into WF_CONF_KEYS / WF_CONF_VALUES.
# Returns 1 when the file is missing and 2 when a line is malformed (message in WF_LAST_ERR).
wf_config_parse() {
  local path=$1 line key value n=0
  WF_CONF_KEYS=(); WF_CONF_VALUES=()
  [[ -n "$path" ]] || return 1
  [[ -f "$path" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    n=$((n+1))
    line=${line%$'\r'}
    line=${line#"${line%%[![:space:]]*}"}
    line=${line%%#*}
    line=${line%"${line##*[![:space:]]}"}
    [[ -z "$line" ]] && continue
    key=${line%%=*}
    [[ "$key" != "$line" ]] || { WF_LAST_ERR="line $n has no '='"; return 2; }
    rest=${line#*=}
    key=${key%"${key##*[![:space:]]}"}
    value=${rest#"${rest%%[![:space:]]*}"}
    value=${value%"${value##*[![:space:]]}"}
    [[ "$key" =~ ^[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)*$ ]] || { WF_LAST_ERR="line $n: malformed key '$key'"; return 2; }
    WF_CONF_KEYS+=("$key"); WF_CONF_VALUES+=("$value")
  done < "$path"
  return 0
}

# wf_config_load: read wgse-flow.conf from the work tree root. Returns 1 when the file
# is missing and 2 when a line is malformed (message in WF_LAST_ERR).
wf_config_load() {
  [[ -n "$WF_ROOT" ]] || return 1
  wf_config_parse "$(wf_config_path)"
}

# wf_default KEY: print the built-in default, or return 1 when the key has none.
wf_default() {
  case $1 in
    branch.product) echo master ;;
    branch.develop) echo develop ;;
    prefix.feature) echo feature/ ;;
    prefix.bugfix) echo bugfix/ ;;
    prefix.hotfix) echo hotfix/ ;;
    prefix.release) echo release/ ;;
    label.feature) echo enhancement ;;
    label.bugfix|label.hotfix) echo bug ;;
    label.release) echo release ;;
    *) return 1 ;;
  esac
}

# wf_cfg KEY [DEFAULT]: print the configured value, else the default, else nothing.
wf_cfg() {
  local i=0
  while [[ $i -lt ${#WF_CONF_KEYS[@]} ]]; do
    if [[ "${WF_CONF_KEYS[$i]}" == "$1" ]]; then printf '%s\n' "${WF_CONF_VALUES[$i]}"; return 0; fi
    i=$((i+1))
  done
  if [[ $# -ge 2 ]]; then printf '%s\n' "$2"; else wf_default "$1" || true; fi
}

# wf_cfg_known KEY: succeed when KEY belongs to the schema.
wf_cfg_known() { wf_default "$1" >/dev/null 2>&1 || [[ "$1" == releaser.team || "$1" == engine.min_version ]]; }

# ---- AI boundary -------------------------------------------------------------

# wf_gate COMMAND ARGS...: refuse commands outside the AI boundary (exit 4).
wf_gate() {
  [[ $WF_AGENT -eq 1 && $WF_MODE == strict ]] || return 0
  local cmd=$1; shift
  case $cmd in
    init|doctor|status|sync|version|check|check\ *) return 0 ;;
    feature\ start|feature\ publish|feature\ track|feature\ list) return 0 ;;
    bugfix\ start|bugfix\ publish|bugfix\ track|bugfix\ list) return 0 ;;
    release\ track|release\ list|hotfix\ track|hotfix\ list) return 0 ;;
    feature\ abandon|bugfix\ abandon|release\ abandon|hotfix\ abandon)
      local a
      for a in "$@"; do
        [[ $a == --reason || $a == --reason=* ]] && return 0
      done
      wf_fail "$WF_EXIT_PERMISSION" "strict mode: '$cmd' needs --reason, and may only run when the human asked for it in this request" ;;
    *)
      wf_fail "$WF_EXIT_PERMISSION" "strict mode: '$cmd' is outside the AI boundary. Finish, release and hotfix are human-triggered; pass --mode permissive only when the human asked for it in this request" ;;
  esac
}

# ---- entry --------------------------------------------------------------------

wf_usage() {
  cat <<'EOF'
usage: git wgse-flow [--agent] [--mode strict|permissive] [--yes] [--dry-run] [--json] COMMAND [ARGS]

commands:
  init [--team ORG/SLUG]        generate the config, check workflow, skill and rulesets
  doctor                       check the environment, the repository and GitHub settings
  feature|bugfix|hotfix|release start|publish|finish|abandon|track|list
  status [BRANCH]              where a work branch is and what to do next
  sync                         update the current work branch from its base branch
  check pr|branch|title|repo   read-only validation of the workflow conventions
  help | --help                this text
  version | --version          engine version

global options:
  --agent        the caller is an AI committer (implies --yes, strict boundary by default)
  --mode MODE    AI boundary: strict (default) or permissive
  --yes          non-interactive: never prompt, never open an editor
  --dry-run      run the prechecks and print the plan; change nothing
  --json         print one JSON object on stdout; progress goes to stderr
EOF
}

wf_parse_globals() {
  local -a out=()
  local a take=0 want_version=0
  while [[ $# -gt 0 ]]; do
    a=$1
    if [[ $take -eq 1 ]]; then WF_MODE=$a; take=0; shift; continue; fi
    case $a in
      --agent) WF_AGENT=1; WF_YES=1 ;;
      --mode) take=1 ;;
      --mode=*) WF_MODE=${a#--mode=} ;;
      --yes|-y) WF_YES=1 ;;
      --dry-run) WF_DRY_RUN=1 ;;
      --json) WF_JSON=1 ;;
      --help|-h) WF_PLAIN_OUT=1; wf_usage; exit 0 ;;
      --version) want_version=1 ;;
      *) out+=("$a") ;;
    esac
    shift
  done
  [[ $take -eq 0 ]] || wf_fail "$WF_EXIT_USAGE" "--mode needs a value: strict or permissive"
  [[ $WF_MODE == strict || $WF_MODE == permissive ]] || wf_fail "$WF_EXIT_USAGE" "unknown mode '$WF_MODE' (strict or permissive)"
  if [[ $want_version -eq 1 ]]; then
    WF_COMMAND=version
    wf_result version "$WF_VERSION"
    wf_finish "wgse-flow $WF_VERSION"
  fi
  WF_ARGS=()
  WF_ARGS+=(${out[@]+"${out[@]}"})
}

# wf_init ARGS...: process the global options and dispatch the command.
wf_init() {
  WF_OK=1
  WF_NEXT=""
  WF_ERROR=""
  set -Eeuo pipefail
  trap 'wf_on_exit' EXIT
  trap 'wf_on_err' ERR
  wf_tmp_init
  wf_parse_globals "$@"
  WF_ARGS+=()   # make sure the array is declared even when empty
  [[ ${#WF_ARGS[@]} -gt 0 ]] || { WF_PLAIN_OUT=1; wf_usage >&2; exit "$WF_EXIT_USAGE"; }

  local group=${WF_ARGS[0]} sub=""
  case $group in
    feature|bugfix|hotfix|release)
      sub=${WF_ARGS[1]:-}
      [[ -n "$sub" ]] || wf_fail "$WF_EXIT_USAGE" "usage: git wgse-flow $group start|publish|finish|abandon|track|list"
      WF_COMMAND="$group $sub" ;;
    init|doctor|status|sync)
      WF_COMMAND=$group ;;
    check)
      sub=${WF_ARGS[1]:-pr}
      WF_COMMAND="check $sub" ;;
    help) WF_PLAIN_OUT=1; wf_usage; exit 0 ;;
    *) wf_fail "$WF_EXIT_USAGE" "unknown command '$group' (run 'git wgse-flow help')" ;;
  esac

  wf_gate "$WF_COMMAND" "${WF_ARGS[@]:2}"
  local module="$WF_HOME/lib/cmd-$(wf_module "$group").sh"
  [[ -f "$module" ]] || wf_fail "$WF_EXIT_FAIL" "'$WF_COMMAND' is not available in wgse-flow $WF_VERSION yet"
  # shellcheck source=/dev/null
  . "$module"
  if [[ "$group" == check ]]; then
    wf_cmd_check "${WF_ARGS[@]:1}"
  elif [[ -n "$sub" ]]; then
    wf_cmd_work "$group" "$sub" "${WF_ARGS[@]:2}"
  else
    "wf_cmd_$group" "${WF_ARGS[@]:1}"
  fi
  wf_finish
}

wf_module() { case $1 in feature|bugfix|hotfix|release) echo work ;; *) echo "$1" ;; esac; }
