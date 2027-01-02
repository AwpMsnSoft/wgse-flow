load 'lib/setup'

# The Release and Hotfix lifecycle (roadmap stage 4): versions fixed at start, Release
# Names read back from history, the two-stage finish (tag, draft GitHub Release,
# back-merge PR - then cleanup after that PR lands as a merge commit), and everything
# that must refuse: patches, reused names, squashed landings, conflicting back-merges.

# rl_release_11: start, publish and land release/1.1.0_Sora as a merge commit, run the
# first stage of finish. Leaves the release branch checked out, the back-merge PR open.
rl_release_11() {
  git wgse-flow --yes release start minor Sora >/dev/null 2>&1
  printf 'note\n' > release.txt
  git add release.txt
  git commit -qm "release: prepare 1.1.0"
  git wgse-flow --yes release publish >/dev/null 2>&1
  local sha
  sha=$(wf_github_merge release/1.1.0_Sora master "Merge pull request #4 from acme/release/1.1.0_Sora")
  wf_fake_pr_merge 4 "$sha"
  git wgse-flow --yes release finish >/dev/null 2>&1 || :   # stage 1 ends with exit 5
}

@test "release start refuses a non-Releaser, then opens the next minor Version Line" {
  wf_release_world
  wf_world NOT_RELEASER
  run git wgse-flow --yes release start minor Sora
  [ "$status" -eq 4 ]
  [[ "$output" == *"only Releasers"* ]]
  wf_world GOOD
  run --separate-stderr git wgse-flow --yes release start minor Sora --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .version <<<"$output")" = "1.1.0" ]
  [ "$(jq -r .releaseName <<<"$output")" = "Sora" ]
  [ "$(jq -r .branch <<<"$output")" = "release/1.1.0_Sora" ]
  [ "$(git symbolic-ref --short HEAD)" = "release/1.1.0_Sora" ]
  git merge-base --is-ancestor origin/develop release/1.1.0_Sora
}

@test "release start validates the bump, the name, uniqueness and one-at-a-time" {
  wf_release_world
  run git wgse-flow --yes release start patch Sora
  [ "$status" -eq 2 ]
  run git wgse-flow --yes release start 1.2.0 Sora
  [ "$status" -eq 2 ]
  [[ "$output" == *"must be the minor or major bump of the current Version '1.0.0'"* ]]
  run git wgse-flow --yes release start minor "Bad Name"
  [ "$status" -eq 2 ]
  run git wgse-flow --yes release start minor Ayaka
  [ "$status" -eq 3 ]
  [[ "$output" == *"already names Version Line 1.0"* ]]
  git checkout -qb release/2.0.0_Probe
  git push -q origin release/2.0.0_Probe   # a release in progress is one origin can see
  run git wgse-flow --yes release start major Sora
  [ "$status" -eq 3 ]
  [[ "$output" == *"a Release is already in progress (branch release/2.0.0_Probe)"* ]]
  git checkout -q develop
  git branch -D release/2.0.0_Probe
  git push -q origin --delete release/2.0.0_Probe
  run git wgse-flow --yes release start 2.0.0 Sora
  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref --short HEAD)" = "release/2.0.0_Sora" ]
}

@test "the first release takes an explicit X.Y.0 only" {
  wf_lifecycle_repo
  wf_world GOOD
  run git wgse-flow --yes release start minor Ayaka
  [ "$status" -eq 2 ]
  [[ "$output" == *"the first release needs an explicit"* ]]
  run git wgse-flow --yes release start 1.0.0 Ayaka
  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref --short HEAD)" = "release/1.0.0_Ayaka" ]
}

@test "hotfix start cuts from master, claims the issue, and needs a release" {
  wf_release_world
  wf_fake_issue 20 "Fix the crash"
  run git wgse-flow --yes hotfix start 20
  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref --short HEAD)" = "hotfix/20-fix-the-crash" ]
  git merge-base --is-ancestor origin/master hotfix/20-fix-the-crash
  [ "$(jq -r --argjson n 20 '.[] | select(.number == $n) | .assignees[0].login' "$FAKE_GH_HOME/issues.json")" = "test-user" ]
  run git wgse-flow --yes hotfix start 20
  [ "$status" -eq 3 ]
  [[ "$output" == *"already exists"* ]]
  wf_lifecycle_repo
  wf_world GOOD
  wf_fake_issue 21 "Fix the crash"
  run git wgse-flow --yes hotfix start 21
  [ "$status" -eq 3 ]
  [[ "$output" == *"a Release exists to hotfix"* ]]
}

@test "release publish opens the PR into master with the release label" {
  wf_release_world
  git wgse-flow --yes release start minor Sora >/dev/null 2>&1
  printf 'note\n' > release.txt
  git add release.txt
  git commit -qm "release: prepare 1.1.0"
  run --separate-stderr git wgse-flow --yes release publish --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .pr <<<"$output")" = "4" ]
  [ "$(jq -r '.[] | select(.number == 4) | "\(.baseRefName)|\(.title)|\(.labels | join(","))"' "$FAKE_GH_HOME/prs.json")" = "master|release: 1.1.0 Sora|release" ]
  [[ "$(jq -r '.[] | select(.number == 4) | .body' "$FAKE_GH_HOME/prs.json")" != *"Closes"* ]]
}

@test "publish takes one release into master at a time and needs a Releaser" {
  wf_release_world
  git wgse-flow --yes release start minor Sora >/dev/null 2>&1
  printf 'note\n' > release.txt
  git add release.txt
  git commit -qm "release: prepare 1.1.0"
  wf_fake_pr 9 release/2.0.0_Zed master OPEN 0 "release: 2.0.0 Zed"
  run git wgse-flow --yes release publish
  [ "$status" -eq 3 ]
  [[ "$output" == *"only one release at a time"* ]]
  jq 'map(if .number == 9 then .state = "CLOSED" else . end)' \
    "$FAKE_GH_HOME/prs.json" > "$FAKE_GH_HOME/prs.tmp" \
    && mv "$FAKE_GH_HOME/prs.tmp" "$FAKE_GH_HOME/prs.json"
  wf_world NOT_RELEASER
  run git wgse-flow --yes release publish
  [ "$status" -eq 4 ]
}

@test "release finish waits for the merge, then refuses a squashed landing" {
  wf_release_world
  git wgse-flow --yes release start minor Sora >/dev/null 2>&1
  printf 'note\n' > release.txt
  git add release.txt
  git commit -qm "release: prepare 1.1.0"
  git wgse-flow --yes release publish >/dev/null 2>&1
  run git wgse-flow --yes release finish
  [ "$status" -eq 5 ]
  [[ "$output" == *"not merged yet"* ]]
  sha=$(wf_github_squash release/1.1.0_Sora master "release: 1.1.0 Sora (#4)")
  wf_fake_pr_merge 4 "$sha"
  run git wgse-flow --yes release finish
  [ "$status" -eq 1 ]
  [[ "$output" == *"did not land as a merge commit"* ]]
  run git tag -l v1.1.0
  [ -z "$output" ]
}

@test "release finish stage 1: tag, draft release, back-merge PR, exit 5" {
  wf_release_world
  rl_release_11
  [ "$(git symbolic-ref --short HEAD)" = "release/1.1.0_Sora" ]   # stage 1 ends on the branch
  run --separate-stderr git wgse-flow --yes release finish --json
  [ "$status" -eq 5 ]
  [ "$(jq -r .tag <<<"$output")" = "v1.1.0" ]
  [ "$(jq -r .releaseName <<<"$output")" = "Sora" ]
  [ "$(jq -r .backmergePr <<<"$output")" = "5" ]
  git fetch -q --tags origin
  [ "$(git rev-parse v1.1.0^{})" = "$(git rev-parse origin/master)" ]
  [ "$(git tag -l --format='%(contents:subject)' v1.1.0)" = "v1.1.0 Sora" ]
  [ "$(jq -r '.[] | select(.tag == "v1.1.0") | "\(.name)|\(.draft)"' "$FAKE_GH_HOME/releases.json")" = "v1.1.0 Sora|true" ]
  # the notes: the landing by type, the compare link, and not the earlier Release's back-merge
  jq -e --arg feat $'### Features\n- add login (#12) (#3)' --arg link "compare/v1.0.0...v1.1.0" \
    '.[] | select(.tag == "v1.1.0") | .body
     | contains($feat) and contains($link) and ((contains("back-merge") or contains("Unsorted")) | not)' \
    "$FAKE_GH_HOME/releases.json" >/dev/null
  jq -e '.[] | select(.number == 5 and .baseRefName == "develop" and .headRefName == "master" and .title == "release: back-merge v1.1.0")' \
    "$FAKE_GH_HOME/prs.json" >/dev/null
  # a rerun adds nothing, and does not mistake its own tag for a missing back-merge
  run git wgse-flow --yes release finish
  [ "$status" -eq 5 ]
  [[ "$output" != *"an earlier back-merge is missing"* ]]
  [ "$(jq length "$FAKE_GH_HOME/releases.json")" = "1" ]
  [ "$(jq length "$FAKE_GH_HOME/prs.json")" = "4" ]   # #2 back-merge, #3, #4, and one #5
}

@test "release finish stage 2 ships when the back-merge lands as a merge commit" {
  wf_release_world
  rl_release_11
  sha=$(wf_github_merge master develop "Merge pull request #5 from acme/master")
  wf_fake_pr_merge 5 "$sha"
  git checkout -q develop   # the second stage is found from any branch
  run git wgse-flow --yes release finish
  [ "$status" -eq 0 ]
  [[ "$output" == *"shipped: v1.1.0 Sora"* ]]
  [ "$(git symbolic-ref --short HEAD)" = "develop" ]
  git merge-base --is-ancestor v1.1.0 origin/develop
  run git show-ref --verify --quiet refs/heads/release/1.1.0_Sora
  [ "$status" -ne 0 ]
  run git ls-remote --heads origin "refs/heads/release/1.1.0_Sora"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "release finish refuses a squashed back-merge and tells how to recover" {
  wf_release_world
  rl_release_11
  sha=$(wf_github_squash master develop "release: back-merge v1.1.0 (#5)")
  wf_fake_pr_merge 5 "$sha"
  run git wgse-flow --yes release finish
  [ "$status" -eq 1 ]
  [[ "$output" == *"it was squashed"* ]]
  run git show-ref --verify --quiet refs/heads/release/1.1.0_Sora
  [ "$status" -eq 0 ]   # kept: nothing was cleaned up
}

@test "a conflicting back-merge is detected before the PR opens" {
  wf_release_world
  git wgse-flow --yes release start minor Sora >/dev/null 2>&1
  printf 'note\n' > release.txt
  git add release.txt
  git commit -qm "release: prepare 1.1.0"
  git wgse-flow --yes release publish >/dev/null 2>&1
  sha=$(wf_github_merge release/1.1.0_Sora master "Merge pull request #4 from acme/release/1.1.0_Sora")
  wf_fake_pr_merge 4 "$sha"
  git checkout -q develop
  printf 'conflicting line\n' > release.txt
  git add release.txt
  git commit -qm "feat: a conflicting change on develop"
  git push -q origin develop
  run git wgse-flow --yes release finish
  [ "$status" -eq 1 ]
  [[ "$output" == *"conflicts"* ]]
  [ "$(jq length "$FAKE_GH_HOME/prs.json")" = "3" ]   # no back-merge PR was opened
}

@test "hotfix: start, publish, land, tag the line's next patch, back-merge, ship" {
  wf_release_world
  wf_fake_issue 20 "Fix the crash"
  git wgse-flow --yes hotfix start 20 >/dev/null 2>&1
  printf 'fix\n' > crash.txt
  git add crash.txt
  git commit -qm "fix: the crash"
  run --separate-stderr git wgse-flow --yes hotfix publish --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .pr <<<"$output")" = "4" ]
  jq -e '.[] | select(.number == 4 and .baseRefName == "master" and .title == "fix: Fix the crash (#20)" and (.body | contains("Closes #20")))' \
    "$FAKE_GH_HOME/prs.json" >/dev/null
  sha=$(wf_github_merge hotfix/20-fix-the-crash master "Merge pull request #4 from acme/hotfix/20-fix-the-crash")
  wf_fake_pr_merge 4 "$sha"
  run git wgse-flow --yes hotfix finish
  [ "$status" -eq 5 ]
  git fetch -q --tags origin
  [ "$(git rev-parse v1.0.1^{})" = "$sha" ]
  [ "$(git tag -l --format='%(contents:subject)' v1.0.1)" = "v1.0.1 Ayaka" ]
  [ "$(jq -r '.[] | select(.tag == "v1.0.1") | .name' "$FAKE_GH_HOME/releases.json")" = "v1.0.1 Ayaka" ]
  jq -e '.[] | select(.title == "release: back-merge v1.0.1")' "$FAKE_GH_HOME/prs.json" >/dev/null
  sha2=$(wf_github_merge master develop "Merge pull request #5 from acme/master")
  wf_fake_pr_merge 5 "$sha2"
  run git wgse-flow --yes hotfix finish
  [ "$status" -eq 0 ]
  [[ "$output" == *"shipped: v1.0.1 Ayaka"* ]]
  jq -e --argjson n 20 '.[] | select(.number == $n and .state == "CLOSED")' "$FAKE_GH_HOME/issues.json" >/dev/null
}

@test "release abandon closes the PR and deletes the branch" {
  wf_release_world
  git wgse-flow --yes release start minor Sora >/dev/null 2>&1
  printf 'note\n' > release.txt
  git add release.txt
  git commit -qm "release: prepare 1.1.0"
  git wgse-flow --yes release publish >/dev/null 2>&1
  run git wgse-flow --yes release abandon --reason "not this quarter"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.[] | select(.number == 4) | .state' "$FAKE_GH_HOME/prs.json")" = "CLOSED" ]
  run git show-ref --verify --quiet refs/heads/release/1.1.0_Sora
  [ "$status" -ne 0 ]
}

@test "status and sync use master as a hotfix's base" {
  wf_release_world
  wf_fake_issue 20 "Fix the crash"
  git wgse-flow --yes hotfix start 20 >/dev/null 2>&1
  run --separate-stderr git wgse-flow --yes status --json
  [ "$status" -eq 0 ]
  [ "$(jq -r .base <<<"$output")" = "master" ]
  printf 'fix\n' > crash.txt
  git add crash.txt
  git commit -qm "fix: the crash"
  run --separate-stderr git wgse-flow --yes sync --json
  [ "$status" -eq 0 ]
  [ "$(git log --format=%s -1)" = "fix: the crash" ]   # nothing was merged in: master did not move
}

@test "Releaser membership ignores the case of the team name (the slug is lowercase on GitHub)" {
  wf_lifecycle_repo
  # the pilot configures the team by its display name, "AwpMsnSoft/Releaser"; the slug is "releaser"
  # (edited through a new file: BSD sed cannot do `sed -i` without a backup suffix)
  sed 's#^releaser.team = .*#releaser.team = acme/Releasers#' wgse-flow.conf > wgse-flow.conf.new \
    && mv -f wgse-flow.conf.new wgse-flow.conf
  git commit -qm "chore: name the Releaser team by its display name" wgse-flow.conf
  git push -q origin develop
  wf_world GOOD
  run git wgse-flow --yes release start 1.0.0 Sora
  [ "$status" -eq 0 ]
  [ "$(git symbolic-ref --short HEAD)" = "release/1.0.0_Sora" ]
  wf_world NOT_RELEASER
  run git wgse-flow --yes release abandon --reason "case check done"
  [ "$status" -eq 4 ]   # lowering the case must not let a non-member through
}

@test "strict AI may list releases but not start one" {
  wf_release_world
  run git wgse-flow --agent release list
  [ "$status" -eq 0 ]
  run git wgse-flow --agent release start minor Sora
  [ "$status" -eq 4 ]
  [[ "$output" == *"strict mode"* ]]
}

@test "the changelog groups by type and warns about non-CC subjects" {
  wf_lifecycle_repo
  # shellcheck source=../lib/release.sh disable=SC1090
  . "$WF_TEST_ROOT/lib/release.sh"
  git tag -a v1.0.0 -m "v1.0.0 Ayaka"
  git commit -q --allow-empty -m "feat: add login (#12) (#3)"
  git commit -q --allow-empty -m "fix(api): stop the leak (#13) (#4)"
  git commit -q --allow-empty -m "perf: cache the index (#14) (#5)"
  git commit -q --allow-empty -m "docs: write the manual (#15) (#6)"
  git commit -q --allow-empty -m "no type at all"
  head=$(git rev-parse HEAD)
  run wf_changelog v1.0.0 "$head" v1.1.0 "https://github.com/acme/vn-engine"
  [ "$status" -eq 0 ]
  [[ "$output" == *"### Features"$'\n'"- add login (#12) (#3)"* ]]
  [[ "$output" == *"### Bug Fixes"$'\n'"- **api**: stop the leak (#13) (#4)"* ]]
  [[ "$output" == *"### Performance Improvements"$'\n'"- cache the index (#14) (#5)"* ]]
  [[ "$output" == *"### Other changes"$'\n'"- write the manual (#15) (#6)"* ]]
  [[ "$output" == *"### Unsorted"$'\n'"- no type at all"* ]]
  [[ "$output" == *"**Full Changelog**: https://github.com/acme/vn-engine/compare/v1.0.0...v1.1.0"* ]]
}

@test "the changelog lists a merge-landed pull request by its title and leaves back-merges out" {
  wf_lifecycle_repo
  # shellcheck source=../lib/gh.sh disable=SC1090
  . "$WF_TEST_ROOT/lib/gh.sh"
  # shellcheck source=../lib/release.sh disable=SC1090
  . "$WF_TEST_ROOT/lib/release.sh"
  WF_TMPDIR="$WF_TEST_TMP/unit"; mkdir -p "$WF_TMPDIR"   # wf_capture writes stderr here
  git tag -a v1.0.0 -m "v1.0.0 Ayaka"
  git commit -q --allow-empty -m "feat: squashed login (#12) (#3)"
  # a pull request that landed with a merge commit: its title is the entry, not its commits
  git checkout -qb feature/13-merge-landed
  git commit -q --allow-empty -m "wip: not an entry"
  git commit -q --allow-empty -m "feat: not an entry either"
  git checkout -q develop
  git merge -q --no-ff feature/13-merge-landed -m "Merge pull request #4 from acme/feature/13-merge-landed"
  wf_fake_pr 4 feature/13-merge-landed develop MERGED 0 "feat: merge-landed login (#13) (#4)"
  # the back-merge of the Release: not a change of its own
  git checkout -qb release-side
  git commit -q --allow-empty -m "release: 1.0.0 Ayaka"
  git checkout -q develop
  git merge -q --no-ff release-side -m "Merge pull request #5 from acme/master"
  wf_fake_pr 5 master develop MERGED 0 "release: back-merge v1.0.0"
  # a merge with a message of its own: the commits of the merged side are the entries
  git checkout -qb feature/14-own-message
  git commit -q --allow-empty -m "fix(ui): the custom merge"
  git checkout -q develop
  git merge -q --no-ff feature/14-own-message -m "merge the UI fix by hand"
  # a merge whose pull request cannot be read: its own subject stays, unsorted
  git checkout -qb feature/15-gone
  git commit -q --allow-empty -m "chore: gone"
  git checkout -q develop
  git merge -q --no-ff feature/15-gone -m "Merge pull request #9 from acme/feature/15-gone"
  head=$(git rev-parse HEAD)
  run wf_changelog v1.0.0 "$head" v1.1.0
  [ "$status" -eq 0 ]
  [[ "$output" == *"### Features"$'\n'"- squashed login (#12) (#3)"$'\n'"- merge-landed login (#13) (#4)"* ]]
  [[ "$output" == *"### Bug Fixes"$'\n'"- **ui**: the custom merge"* ]]
  [[ "$output" == *"### Unsorted"$'\n'"- Merge pull request #9 from acme/feature/15-gone"* ]]
  [[ "$output" != *"back-merge v1.0.0"* ]]
  [[ "$output" != *"not an entry"* ]]
  [[ "$output" != *"chore: gone"* ]]
}
