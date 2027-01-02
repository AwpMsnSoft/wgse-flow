load 'lib/setup'

@test "--version prints the engine version" {
  run git wgse-flow --version
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "wgse-flow 0.6.0" ]
}

@test "--version --json prints one JSON object on stdout" {
  run git wgse-flow --version --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .ok <<<"$output")" = "true" ]
  [ "$(jq -r .command <<<"$output")" = "version" ]
  [ "$(jq -r .version <<<"$output")" = "0.6.0" ]
  [ "$(jq -r .next <<<"$output")" = "null" ]
}

@test "-h exits 0 and prints usage (git intercepts --help for external subcommands)" {
  run git wgse-flow -h
  [ "$status" -eq 0 ]
  [[ "$output" == *"usage: git wgse-flow"* ]]
}

@test "help command works without a repository" {
  cd "$WF_TEST_TMP"
  run git wgse-flow help
  [ "$status" -eq 0 ]
  [[ "$output" == *"usage: git wgse-flow"* ]]
}

@test "unknown command exits 2" {
  run git wgse-flow bogus
  [ "$status" -eq 2 ]
}

@test "missing subcommand exits 2" {
  run git wgse-flow feature
  [ "$status" -eq 2 ]
}

@test "strict AI refuses release commands with exit 4" {
  cd "$WF_TEST_TMP"
  run git wgse-flow --agent release start 1.0.0 Ayaka
  [ "$status" -eq 4 ]
  [[ "$output" == *"strict mode"* ]]
}

@test "strict AI refuses finish with exit 4" {
  run git wgse-flow --agent feature finish
  [ "$status" -eq 4 ]
}

@test "strict AI refuses abandon without --reason" {
  run git wgse-flow --agent feature abandon
  [ "$status" -eq 4 ]
  [[ "$output" == *"--reason"* ]]
}

@test "permissive AI passes the gate while strict is denied" {
  wf_lifecycle_repo
  wf_world GOOD
  run --separate-stderr git wgse-flow --agent --mode permissive release finish --json
  # past the gate and the Releaser check; the command stops at its prechecks because
  # no release has landed yet
  [ "$status" -eq 3 ]
  [[ "$output" == *"no landed release is waiting"* ]]
}

@test "wf_step honors --dry-run" {
  WF_DRY_RUN=1
  run wf_step "try to fail" false
  [ "$status" -eq 0 ]
}

@test "wf_step maps a failing step to exit 6" {
  WF_DRY_RUN=0
  run wf_step "try to fail" false
  [ "$status" -eq 6 ]
}

@test "wf_precheck reports failures with exit 3" {
  WF_DRY_RUN=0
  run wf_precheck "environment ready" false
  [ "$status" -eq 3 ]
  run wf_precheck "environment ready" true
  [ "$status" -eq 0 ]
}
