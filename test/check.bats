load 'lib/setup'

# Tests for `git wgse-flow check ...`. The rules live in lib/cmd-check.sh; GitHub is
# the stateful fake gh, so every rule can be driven into passing and failing states.

link_closes() { # PR_NUMBER ISSUE_NUMBER: give the PR a body that links its issue.
  jq --arg n "$1" --arg b "Closes #$2" \
    'map(if .number == ($n | tonumber) then .body = $b else . end)' \
    "$FAKE_GH_HOME/prs.json" > "$FAKE_GH_HOME/prs.tmp" \
    && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
}

@test "check title passes valid titles and fails wrong kinds" {
  cd "$WF_TEST_TMP"
  run git wgse-flow check title "feat: add login" --kind feature
  [ "$status" -eq 0 ]
  run git wgse-flow check title "feat: add login" --kind bugfix
  [ "$status" -eq 1 ]
  run git wgse-flow check title "not a title" --kind feature
  [ "$status" -eq 1 ]
  run git wgse-flow check title "feat: x"
  [ "$status" -eq 2 ]
  run git wgse-flow check title "feat: x" --kind nope
  [ "$status" -eq 2 ]
}

@test "check branch passes work branch names and rejects others" {
  wf_lifecycle_repo
  run git wgse-flow check branch feature/12-add-login
  [ "$status" -eq 0 ]
  run git wgse-flow check branch main
  [ "$status" -eq 1 ]
}

@test "check pr passes a compliant same-repo feature PR" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "feature/12-add-login" develop OPEN 0 "feat: Add login (#12)"
  link_closes 1 12
  run --separate-stderr git wgse-flow --yes check pr --number 1 --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .blocking <<<"$output")" = "0" ]
  [ "$(jq -r .kind <<<"$output")" = "feature" ]
  [ "$(jq -r .fork <<<"$output")" = "false" ]
}

@test "check pr blocks a wrong title type and a missing Closes line" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "feature/12-add-login" develop OPEN 0 "fix: wrong kind"
  link_closes 1 12
  run --separate-stderr git wgse-flow --yes check pr --number 1 --json
  [ "$status" -eq 1 ]
  [ "$(jq -r .blocking <<<"$output")" = "1" ]
  [[ "$(jq -r '.findings[] | select(.rule == "title") | .message' <<<"$output")" == *"not allowed"* ]]
  jq 'map(.title = "feat: Add login (#12)" | .body = "no link here")' \
    "$FAKE_GH_HOME/prs.json" > "$FAKE_GH_HOME/prs.tmp" \
    && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  run --separate-stderr git wgse-flow --yes check pr --number 1 --json
  [ "$status" -eq 1 ]
  [[ "$(jq -r '.findings[] | select(.rule == "issue") | .message' <<<"$output")" == *"Closes #12"* ]]
}

@test "check pr blocks when the issue is closed or missing" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login" CLOSED
  wf_fake_pr 1 "feature/12-add-login" develop OPEN 0 "feat: Add login (#12)"
  link_closes 1 12
  run --separate-stderr git wgse-flow --yes check pr --number 1 --json
  [ "$status" -eq 1 ]
  [[ "$(jq -r '.findings[] | select(.rule == "issue") | .message' <<<"$output")" == *"CLOSED"* ]]
  jq 'map(.headRefName = "feature/99-nothing")' "$FAKE_GH_HOME/prs.json" \
    > "$FAKE_GH_HOME/prs.tmp" && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  run --separate-stderr git wgse-flow --yes check pr --number 1 --json
  [ "$status" -eq 1 ]
  [[ "$(jq -r '.findings[] | select(.rule == "issue") | .message' <<<"$output")" == *"does not exist"* ]]
}

@test "check pr blocks a feature PR aimed at master" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "feature/12-add-login" master OPEN 0 "feat: Add login (#12)"
  link_closes 1 12
  run --separate-stderr git wgse-flow --yes check pr --number 1 --json
  [ "$status" -eq 1 ]
  [[ "$(jq -r '.findings[] | select(.rule == "target") | .message' <<<"$output")" == *"targets develop"* ]]
}

@test "check pr passes the back-merge PR with only a title check" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_pr 9 master develop OPEN 0 "release: back-merge v1.0.0" test-user
  run --separate-stderr git wgse-flow --yes check pr --number 9 --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .exempt <<<"$output")" = "true" ]
  [ "$(jq -r .blocking <<<"$output")" = "0" ]
}

@test "check pr requires a Releaser as the author of a release PR" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_pr 9 "release/1.0.0_Ayaka" master OPEN 0 "release: 1.0.0 Ayaka" random-user
  run --separate-stderr git wgse-flow --yes check pr --number 9 --json
  [ "$status" -eq 1 ]
  [ "$(jq -r '.findings[] | select(.rule == "releaser") | .severity' <<<"$output")" = "block" ]
  wf_fake_pr 10 "release/1.0.0_Ayaka" master OPEN 0 "release: 1.0.0 Ayaka" test-user
  run --separate-stderr git wgse-flow --yes check pr --number 10 --json
  [ "$status" -eq 0 ]
}

@test "check pr degrades the Releaser rule to a note when the token cannot read the team" {
  # GITHUB_TOKEN answers Not Found for an organisation's teams, which must not be
  # mistaken for "the author is not a member" (found on the pilot's first release PR)
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_pr 9 "release/1.0.0_Ayaka" master OPEN 0 "release: 1.0.0 Ayaka" random-user
  FAKE_GH_NO_TEAM_READ=1 run --separate-stderr git wgse-flow --yes check pr --number 9 --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '.findings[] | select(.rule == "releaser") | .severity' <<<"$output")" = "note" ]
  [ "$(jq -r .blocking <<<"$output")" = "0" ]
}

@test "check pr only hints on a fork PR" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_pr 11 patch-1 develop OPEN 0 "fix: something" outsider-user
  jq 'map(if .number == 11 then .isCrossRepository = true else . end)' \
    "$FAKE_GH_HOME/prs.json" > "$FAKE_GH_HOME/prs.tmp" \
    && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  run --separate-stderr git wgse-flow --yes check pr --number 11 --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .fork <<<"$output")" = "true" ]
  [ "$(jq -r .blocking <<<"$output")" = "0" ]
  [ "$(jq -r .hints <<<"$output")" -ge 1 ]
}

@test "check pr reads the number from the environment and can comment" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "feature/12-add-login" develop OPEN 0 "fix: wrong kind"
  link_closes 1 12
  WGSE_FLOW_PR_NUMBER=1 run --separate-stderr git wgse-flow --yes check pr --comment --json
  [ "$status" -eq 1 ]
  grep -q "comment on pr 1" "$FAKE_GH_HOME/calls.log"
}

@test "check pr outside a repository says what the workflow forgot in CI" {
  cd "$WF_TEST_TMP"   # the test temp dir is not a git repository
  # GITHUB_ACTIONS is pinned both ways: under Actions the suite inherits it as true
  run env -u GITHUB_ACTIONS git wgse-flow --yes check pr --number 1
  [ "$status" -eq 3 ]
  [[ "$output" == *"not inside a git repository"* ]]
  [[ "$output" != *"check out the pull request"* ]]
  GITHUB_ACTIONS=true run git wgse-flow --yes check pr --number 1
  [ "$status" -eq 3 ]
  [[ "$output" == *"check out the pull request"* ]]
}

@test "check pr encodes GitHub Actions annotations" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "patch%0A" develop OPEN 0 "feat: Add login (#12)"
  GITHUB_ACTIONS=true run git wgse-flow --yes check pr --number 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error title=wgse-flow check::branch: 'patch%250A' is not a work branch name"* ]]
  jq 'map(if .number == 1 then .isCrossRepository = true else . end)' \
    "$FAKE_GH_HOME/prs.json" > "$FAKE_GH_HOME/prs.tmp" \
    && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  GITHUB_ACTIONS=true run git wgse-flow --yes check pr --number 1
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning title=wgse-flow check::branch: branch names are not renamed on forks"* ]]
}

@test "check pr runs under a CI token, which has no user identity" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "feature/12-add-login" develop OPEN 0 "feat: Add login (#12)"
  link_closes 1 12
  FAKE_GH_NO_USER=1 GITHUB_ACTIONS=true run --separate-stderr git wgse-flow --yes check pr --number 1 --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .blocking <<<"$output")" = "0" ]
}

@test "the check comment follows the findings: posted, updated, then removed" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "feature/12-add-login" develop OPEN 0 "fix: wrong kind"
  link_closes 1 12
  local c="$FAKE_GH_HOME/comments.json"
  # a blocking finding posts one comment
  run git wgse-flow --yes check pr --number 1 --comment
  [ "$status" -eq 1 ]
  [ "$(jq 'length' "$c")" = "1" ]
  local cid
  cid=$(jq -r '.[0].id' "$c")
  [[ "$(jq -r '.[0].body' "$c")" == *"Must fix"* ]]
  [[ "$(jq -r '.[0].body' "$c")" == *'**title**'* ]]
  # a different blocking finding updates that comment instead of adding a second one
  jq 'map(.title = "feat: Add login (#12)" | .body = "no link here")' \
    "$FAKE_GH_HOME/prs.json" > "$FAKE_GH_HOME/prs.tmp" \
    && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  run git wgse-flow --yes check pr --number 1 --comment
  [ "$status" -eq 1 ]
  [ "$(jq 'length' "$c")" = "1" ]
  [ "$(jq -r '.[0].id' "$c")" = "$cid" ]
  [[ "$(jq -r '.[0].body' "$c")" == *'**issue**'* ]]
  [[ "$(jq -r '.[0].body' "$c")" != *'**title**'* ]]
  # once the pull request is clean the comment must not keep saying "must fix"
  link_closes 1 12
  run git wgse-flow --yes check pr --number 1 --comment
  [ "$status" -eq 0 ]
  [ "$(jq 'length' "$c")" = "0" ]
  # and a clean run without an earlier comment leaves nothing behind
  run git wgse-flow --yes check pr --number 1 --comment
  [ "$status" -eq 0 ]
  [ "$(jq 'length' "$c")" = "0" ]
}

@test "the check comment is found across pages: gh runs the filter once per page" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  wf_fake_pr 1 "feature/12-add-login" develop OPEN 0 "fix: wrong kind"
  link_closes 1 12
  local c="$FAKE_GH_HOME/comments.json" i
  # three other comments and pages of two: the check's comment lands on a third page
  printf 'just a review remark\n' > "$FAKE_GH_HOME/noise.md"
  for i in 1 2 3; do gh pr comment 1 --body-file "$FAKE_GH_HOME/noise.md"; done
  FAKE_GH_PAGE_SIZE=2 run git wgse-flow --yes check pr --number 1 --comment
  [ "$status" -eq 1 ]
  [ "$(jq 'length' "$c")" = "4" ]
  [[ "$(jq -r '.[3].body' "$c")" == *"Must fix"* ]]
  # still blocked: the comment on the third page is updated, not duplicated
  FAKE_GH_PAGE_SIZE=2 run git wgse-flow --yes check pr --number 1 --comment
  [ "$status" -eq 1 ]
  [ "$(jq 'length' "$c")" = "4" ]
  # clean: that same comment is removed
  jq 'map(.title = "feat: Add login (#12)")' "$FAKE_GH_HOME/prs.json" \
    > "$FAKE_GH_HOME/prs.tmp" && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  FAKE_GH_PAGE_SIZE=2 run git wgse-flow --yes check pr --number 1 --comment
  [ "$status" -eq 0 ]
  [ "$(jq 'length' "$c")" = "3" ]
  [[ "$(jq -r 'map(.body) | join(" ")' "$c")" != *"wgse-flow:check"* ]]
}
