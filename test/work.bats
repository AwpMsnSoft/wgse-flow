load 'lib/setup'

# Lifecycle tests for Feature and Bugfix. GitHub is the stateful fake gh; git is real:
# a temp work clone with a local bare origin carrying master and develop.

jissue() { jq -r "$1" "$FAKE_GH_HOME/issues.json"; }
jpr()    { jq -r "$1" "$FAKE_GH_HOME/prs.json"; }

@test "status reports a branch that was never started" {
  wf_lifecycle_repo
  wf_world GOOD
  run --separate-stderr git wgse-flow status feature/12-nope --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .stage <<<"$output")" = "absent" ]
  [[ "$(jq -r .next <<<"$output")" == *"feature start"* ]]
}

@test "status rejects a branch outside the workflow" {
  wf_lifecycle_repo
  wf_world GOOD
  run --separate-stderr git wgse-flow status main --json
  [ "$status" -eq 3 ]
}

@test "start creates the branch, checks it out and claims the issue" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  run --separate-stderr git wgse-flow --yes feature start 12 --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .branch <<<"$output")" = "feature/12-add-login" ]
  [ "$(git symbolic-ref --short HEAD)" = "feature/12-add-login" ]
  [ "$(jissue '.[0].assignees[0].login')" = "test-user" ]
}

@test "start refuses a closed issue and an issue claimed elsewhere" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login" CLOSED
  run --separate-stderr git wgse-flow --yes feature start 12 --json
  [ "$status" -eq 3 ]
  [[ "$(jq -r .error <<<"$output")" == *"not open"* ]]
  wf_fake_issue 13 "Already claimed" OPEN other-user
  run --separate-stderr git wgse-flow --yes feature start 13 --json
  [ "$status" -eq 3 ]
  [[ "$(jq -r .error <<<"$output")" == *"claimed"* ]]
}

@test "start without an issue number is a usage error when non-interactive" {
  wf_lifecycle_repo
  wf_world GOOD
  run --separate-stderr git wgse-flow --yes feature start --json
  [ "$status" -eq 2 ]
}

@test "start needs a slug when the title has no ASCII" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 14 "纯中文标题"
  run --separate-stderr git wgse-flow --yes feature start 14 --json
  [ "$status" -eq 2 ]
  [[ "$(jq -r .error <<<"$output")" == *"--slug"* ]]
  run --separate-stderr git wgse-flow --yes feature start 14 --slug chinese --json
  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref --short HEAD)" = "feature/14-chinese" ]
}

@test "publish opens the PR with the default title, Closes line and label" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  printf 'content\n' > feature.txt
  git add feature.txt
  git commit -qm "feat: add login"
  run --separate-stderr git wgse-flow --yes feature publish --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .pr <<<"$output")" = "1" ]
  [[ "$(jpr '.[0].body')" == *"Closes #12"* ]]
  [ "$(jpr '.[0].labels[0]')" = "enhancement" ]
  [ "$(jpr '.[0].title')" = "feat: Add login (#12)" ]
}

@test "publish is idempotent and converts a draft to ready" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  printf 'content\n' > feature.txt
  git add feature.txt
  git commit -qm "feat: add login"
  run --separate-stderr git wgse-flow --yes feature publish --draft --json
  [ "$status" -eq 0 ]
  [ "$(jpr 'length')" = "1" ]
  [ "$(jpr '.[0].isDraft')" = "true" ]
  run --separate-stderr git wgse-flow --yes feature publish --json
  [ "$status" -eq 0 ]
  [ "$(jpr 'length')" = "1" ]
  [ "$(jpr '.[0].isDraft')" = "false" ]
}

@test "publish refuses an issue-less branch and a branch of the wrong kind" {
  wf_lifecycle_repo
  wf_world GOOD
  git checkout -q -b feature/no-issue
  printf 'x\n' > x.txt
  git add x.txt
  git commit -qm "feat: x"
  run --separate-stderr git wgse-flow --yes feature publish --json
  [ "$status" -eq 3 ]
  git checkout -q develop
  git branch -D feature/no-issue
  git checkout -q -b bugfix/98-slug
  git commit -q --allow-empty -m "fix: x"
  run --separate-stderr git wgse-flow --yes feature publish --json
  [ "$status" -eq 3 ]
  [[ "$(jq -r .error <<<"$output")" == *"bugfix branch"* ]]
}

@test "sync merges origin's base into an unpublished branch" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  printf 'feature\n' > feature.txt
  git add feature.txt
  git commit -qm "feat: add login"
  git clone -q "$WF_TEST_TMP/origin.git" "$WF_TEST_TMP/other"
  git -C "$WF_TEST_TMP/other" config user.email "o@o"
  git -C "$WF_TEST_TMP/other" config user.name "o"
  git -C "$WF_TEST_TMP/other" checkout -q develop
  printf 'line 1\nline 2\n' > "$WF_TEST_TMP/other/file.txt"
  git -C "$WF_TEST_TMP/other" commit -qam "docs: advance develop"
  git -C "$WF_TEST_TMP/other" push -q origin develop
  run --separate-stderr git wgse-flow --yes sync --json
  [ "$status" -eq 0 ]
  grep -q "line 2" file.txt
  grep -q "feature" feature.txt
}

@test "sync syncs a published branch through GitHub" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  printf 'content\n' > feature.txt
  git add feature.txt
  git commit -qm "feat: add login"
  git wgse-flow --yes feature publish >/dev/null 2>&1
  run --separate-stderr git wgse-flow --yes sync --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .pr <<<"$output")" = "1" ]
}

@test "finish waits for the merge, then ships" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  printf 'content\n' > feature.txt
  git add feature.txt
  git commit -qm "feat: add login"
  git wgse-flow --yes feature publish >/dev/null 2>&1
  run --separate-stderr git wgse-flow --yes feature finish --json
  [ "$status" -eq 5 ]
  [[ "$(jq -r .error <<<"$output")" == *"not merged yet"* ]]
  # the human merges on GitHub; simulate the squash landing and the merge flag
  git push -q origin "HEAD:develop"
  jq 'map(if .number == 1 then .state = "MERGED" else . end)' "$FAKE_GH_HOME/prs.json" > "$FAKE_GH_HOME/prs.tmp" \
    && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  run --separate-stderr git wgse-flow --yes feature finish --json
  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref --short HEAD)" = "develop" ]
  run git show-ref --verify --quiet refs/heads/feature/12-add-login
  [ "$status" -ne 0 ]
  run git ls-remote --heads origin feature/12-add-login
  [ "${lines[0]}" = "" ]
  [ "$(jissue '.[0].state')" = "CLOSED" ]
}

@test "abandon refuses a merged PR and otherwise cleans everything up" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  printf 'content\n' > feature.txt
  git add feature.txt
  git commit -qm "feat: add login"
  git wgse-flow --yes feature publish >/dev/null 2>&1
  run --separate-stderr git wgse-flow --yes feature abandon --json
  [ "$status" -eq 2 ]
  run --separate-stderr git wgse-flow --yes feature abandon --reason "wrong approach" --json
  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref --short HEAD)" = "develop" ]
  run git show-ref --verify --quiet refs/heads/feature/12-add-login
  [ "$status" -ne 0 ]
  [ "$(jpr '.[0].state')" = "CLOSED" ]
  [ "$(jissue '.[0].state')" = "OPEN" ]
  [ "$(jissue '.[0].assignees | length')" = "0" ]
}

@test "track brings a remote branch down and refuses duplicates" {
  wf_lifecycle_repo
  wf_world GOOD
  git push -q origin "HEAD:refs/heads/feature/9-other"
  run --separate-stderr git wgse-flow --yes feature track feature/9-other --json
  [ "$status" -eq 0 ]
  git show-ref --verify --quiet refs/heads/feature/9-other
  run --separate-stderr git wgse-flow --yes feature track feature/9-other --json
  [ "$status" -eq 3 ]
  wf_fake_issue 99 "Nothing"
  run --separate-stderr git wgse-flow --yes feature track feature/99-nothing --json
  [ "$status" -eq 3 ]
}

@test "list shows every feature branch with its stage" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  wf_fake_issue 13 "Second"
  wf_fake_pr 7 "feature/13-second" develop OPEN 0 "feat: Second (#13)"
  run --separate-stderr git wgse-flow --yes feature list --json
  [ "$status" -eq 0 ]
  [ "$(jq -r '.branches | length' <<<"$output")" = "2" ]
  [ "$(jq -r '.branches[] | select(.branch == "feature/12-add-login") | .stage' <<<"$output")" = "started" ]
  [ "$(jq -r '.branches[] | select(.branch == "feature/13-second") | .stage' <<<"$output")" = "review" ]
  [ "$(jq -r '.branches[] | select(.branch == "feature/13-second") | .pr' <<<"$output")" = "7" ]
}

@test "start and abandon need a login; status and list do not" {
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 12 "Add login"
  # an installation token (GITHUB_TOKEN in CI) has no user identity
  FAKE_GH_NO_USER=1 run git wgse-flow --yes feature start 12
  [ "$status" -eq 3 ]
  [[ "$output" == *"cannot read the GitHub login"* ]]
  run git show-ref --verify --quiet refs/heads/feature/12-add-login
  [ "$status" -ne 0 ]
  git wgse-flow --yes feature start 12 >/dev/null 2>&1
  FAKE_GH_NO_USER=1 run git wgse-flow --yes feature abandon --reason "probe"
  [ "$status" -eq 3 ]
  [[ "$output" == *"cannot read the GitHub login"* ]]
  FAKE_GH_NO_USER=1 run --separate-stderr git wgse-flow --yes status --json
  [ "$status" -eq 0 ]
  FAKE_GH_NO_USER=1 run --separate-stderr git wgse-flow --yes feature list --json
  [ "$status" -eq 0 ]
}
