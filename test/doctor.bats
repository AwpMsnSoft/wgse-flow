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

@test "doctor fails when the update and tag restrictions are missing" {
  wf_repo_with_config
  wf_world GOOD
  # keep only the two core rulesets: the merge-type rule and the required check stay
  # enforced, but the approvals bypass, the master 'Restrict updates' rule and the tag
  # ruleset are gone
  cat > "$FAKE_GH_HOME/rulesets.json" <<'EOF'
[
 {"id":1,"name":"develop-core","target":"branch","enforcement":"active"},
 {"id":3,"name":"master-core","target":"branch","enforcement":"active"}
]
EOF
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  local errs="$(wf_error_ids "$output")"
  [ "$errs" = "rulesets.master.updates,rulesets.tags" ]
}

@test "doctor fails when approvals exist without a Releaser bypass" {
  wf_repo_with_config
  wf_world GOOD
  cat > "$FAKE_GH_HOME/rulesets/2.json" <<'EOF'
{"id":2,"target":"branch","conditions":{"ref_name":{"include":["refs/heads/develop"]}},
 "rules":[{"type":"pull_request","parameters":{"required_approving_review_count":1}}]}
EOF
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  [[ "$(wf_error_ids "$output")" == *"rulesets.develop.bypass"* ]]
}

@test "doctor fails when rebase merges are allowed on develop" {
  wf_repo_with_config
  wf_world GOOD
  cat > "$FAKE_GH_HOME/rulesets/1.json" <<'EOF'
{"id":1,"target":"branch","conditions":{"ref_name":{"include":["refs/heads/develop"]}},
 "rules":[
   {"type":"pull_request","parameters":{"allowed_merge_methods":["squash","merge","rebase"],"required_approving_review_count":0}},
   {"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"wgse-flow/check"}]}},
   {"type":"non_fast_forward"},
   {"type":"deletion"}]}
EOF
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  [[ "$(wf_error_ids "$output")" == *"rulesets.develop.methods"* ]]
}

@test "doctor names rulesets that cover a branch but are disabled" {
  wf_repo_with_config
  wf_world DISABLED
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 1 ]
  [[ "$(jq -r '[.checks[] | select(.id == "rulesets.develop.disabled") | .detail][0]' <<<"$output")" == *"develop-core"* ]]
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
  cat > "$FAKE_GH_HOME/rulesets/5.json" <<'EOF'
{"id":5,"target":"tag","conditions":{"ref_name":{"include":["v*"]}},
 "bypass_actors":[{"actor_id":777,"actor_type":"Team","bypass_mode":"pull_request"}],
 "rules":[{"type":"creation"},{"type":"update"},{"type":"deletion"}]}
EOF
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.checks[] | select(.id == "rulesets.tags") | .status][0]' <<<"$output")" = "warn" ]
}

@test "doctor reads labels and rulesets across pages" {
  wf_repo_with_config
  wf_world GOOD
  # gh runs a --jq filter once per page; with one row per page the lists still hold
  FAKE_GH_PAGE_SIZE=1 run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 0 ]
  [ "$(wf_error_ids "$output")" = "" ]
  [ "$(jq -r '[.checks[] | select(.id | startswith("labels.")) | .status] | join(",")' <<<"$output")" = "ok,ok,ok,ok" ]
  # the team's access is one value per page too: wrapped in an array it would read "["
  [ "$(jq -r '[.checks[] | select(.id == "config.team.access") | .status][0]' <<<"$output")" = "ok" ]
}

@test "doctor warns when the Releaser team cannot write to the repository" {
  wf_repo_with_config
  wf_world GOOD
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.checks[] | select(.id == "config.team.access") | .status][0]' <<<"$output")" = "ok" ]
  # a team that may only read cannot land anything: section 3.3 gives it write access
  cat > "$FAKE_GH_HOME/repo-teams.json" <<'EOF'
[{"slug":"releasers","name":"releasers","permission":"pull"}]
EOF
  run --separate-stderr git wgse-flow doctor --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '[.checks[] | select(.id == "config.team.access") | .status][0]' <<<"$output")" = "warn" ]
  local detail
  detail="$(jq -r '[.checks[] | select(.id == "config.team.access") | .detail][0]' <<<"$output")"
  [[ "$detail" == *"permission=push"* ]]
}
