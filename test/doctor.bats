load 'lib/setup'

# wf_error_ids OUTPUT: the check ids whose status is "error", comma-separated.
wf_error_ids() {
  jq -r '[.checks[] | select(.status == "error") | .id] | join(",")' <<<"$1"
}

@test "doctor passes a correctly configured repository" {
  wf_repo_with_config
  wf_world GOOD
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .ok <<<"$output")" = "true" ]
  [ "$(jq -r .errors <<<"$output")" = "0" ]
  [ "$(wf_error_ids "$output")" = "" ]
  [ "$(jq -r .command <<<"$output")" = "doctor" ]
  [ "$(jq -r '[.checks[] | select(.id == "rulesets.tags") | .status][0]' <<<"$output")" = "ok" ]
}

@test "doctor fails when the default branch is not develop" {
  wf_repo_with_config
  wf_world BAD_DEFAULT_BRANCH
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  [[ "$(wf_error_ids "$output")" == *"github.default_branch"* ]]
}

@test "doctor fails when the repository is not organization-owned" {
  wf_repo_with_config
  wf_world USER_OWNED
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  [[ "$(wf_error_ids "$output")" == *"github.org"* ]]
}

@test "doctor fails when the Releaser bypass, update and tag restrictions are missing" {
  wf_repo_with_config
  wf_world GOOD
  # keep only the two core rulesets: squash and merge methods stay enforced, but the
  # Releaser bypass on squash, the master 'Restrict updates' rule and the tag ruleset are gone
  cat > "$FAKE_GH_HOME/rulesets.json" <<'EOF'
[
 {"id":1,"name":"develop-core","target":"branch","enforcement":"active"},
 {"id":4,"name":"master-core","target":"branch","enforcement":"active"}
]
EOF
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  local errs="$(wf_error_ids "$output")"
  [ "$errs" = "rulesets.develop.bypass,rulesets.master.updates,rulesets.tags" ]
}

@test "doctor fails without a config file" {
  wf_repo_with_config
  wf_world GOOD
  rm wgse-flow.conf
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  [[ "$(wf_error_ids "$output")" == *"config.file"* ]]
}

@test "doctor fails outside a git repository" {
  cd "$WF_TEST_TMP"
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  [[ "$(wf_error_ids "$output")" == *"repo.inside"* ]]
}

@test "doctor reports missing templates as warnings, not errors" {
  wf_repo_with_config
  wf_world GOOD
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.checks[] | select(.id == "files.pr_template") | .status][0]' <<<"$output")" = "warn" ]
}

@test "doctor warns when the tag ruleset bypass mode is not 'always'" {
  wf_repo_with_config
  wf_world GOOD
  # the design gives the Releaser team a plain ("always") bypass on version tags; a tag
  # is not a pull request, so "for pull requests only" is the wrong mode there
  cat > "$FAKE_GH_HOME/rulesets/6.json" <<'EOF'
{"id":6,"target":"tag","conditions":{"ref_name":{"include":["v*"]}},
 "bypass_actors":[{"actor_id":777,"actor_type":"Team","bypass_mode":"pull_request"}],
 "rules":[{"type":"creation"},{"type":"update"},{"type":"deletion"}]}
EOF
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.checks[] | select(.id == "rulesets.tags") | .status][0]' <<<"$output")" = "warn" ]
}
