# Shared setup for the wgse-flow test suite. Load with: load 'lib/setup'
bats_require_minimum_version 1.5.0   # the suite uses `run --separate-stderr`

WF_TEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Source the engine so its functions can be called directly from tests.
# shellcheck source=../../lib/core.sh
. "$WF_TEST_ROOT/lib/core.sh"
# shellcheck source=../../lib/pure.sh
. "$WF_TEST_ROOT/lib/pure.sh"

# The repo root is on PATH so that `git wgse-flow ...` resolves to the entry script.
PATH="$WF_TEST_ROOT:$PATH"
chmod +x "$WF_TEST_ROOT/git-wgse-flow" 2>/dev/null || true

# The fake gh shadows any real installation for the duration of the run.
PATH="$WF_TEST_ROOT/test/fake-bin:$PATH"
export PATH

WF_TEST_TMP="$(mktemp -d "${TMPDIR:-/tmp}/wgse-test.XXXXXX")"
FAKE_GH_HOME="$WF_TEST_TMP/fake-gh"
export FAKE_GH_HOME
mkdir -p "$FAKE_GH_HOME"

# A stable identity for git inside the tests, through environment variables: the suite
# must never write to the user's global git config.
export GIT_AUTHOR_NAME="wgse-flow test"
export GIT_AUTHOR_EMAIL="wgse-flow-test@example.com"
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME"
export GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"

# wf_world GOOD|BAD_DEFAULT_BRANCH|MISSING_RULESETS|...: write a fake-gh world.
wf_world() {
  local variant=$1
  local default_branch="develop" viewer="WRITE" owner_type="Organization"
  case $variant in
    BAD_DEFAULT_BRANCH) default_branch="master" ;;
    USER_OWNED) owner_type="User" ;;
  esac
  cat > "$FAKE_GH_HOME/repo.json" <<EOF
{"nameWithOwner":"acme/vn-engine","defaultBranchRef":{"name":"$default_branch"},"viewerPermission":"$viewer"}
EOF
  cat > "$FAKE_GH_HOME/repo-api.json" <<EOF
{"owner":{"type":"$owner_type"},"allow_merge_commit":true,"allow_squash_merge":true,"allow_rebase_merge":true}
EOF
  cat > "$FAKE_GH_HOME/rulesets.json" <<'EOF'
[
 {"id":1,"name":"develop-core","target":"branch","enforcement":"active"},
 {"id":2,"name":"develop-squash-only","target":"branch","enforcement":"active"},
 {"id":3,"name":"develop-approvals","target":"branch","enforcement":"active"},
 {"id":4,"name":"master-core","target":"branch","enforcement":"active"},
 {"id":5,"name":"master-releasers-only","target":"branch","enforcement":"active"},
 {"id":6,"name":"version-tags","target":"tag","enforcement":"active"}
]
EOF
  mkdir -p "$FAKE_GH_HOME/rulesets"
  cat > "$FAKE_GH_HOME/rulesets/1.json" <<'EOF'
{"id":1,"target":"branch","conditions":{"ref_name":{"include":["refs/heads/develop"]}},
 "rules":[
   {"type":"pull_request","parameters":{"allowed_merge_methods":["squash"],"required_approving_review_count":0}},
   {"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"wgse-flow/check"}]}},
   {"type":"non_fast_forward"},
   {"type":"deletion"}]}
EOF
  cat > "$FAKE_GH_HOME/rulesets/2.json" <<'EOF'
{"id":2,"target":"branch","conditions":{"ref_name":{"include":["refs/heads/develop"]}},
 "bypass_actors":[{"actor_id":777,"actor_type":"Team","bypass_mode":"pull_request"}],
 "rules":[{"type":"pull_request","parameters":{"allowed_merge_methods":["squash"],"required_approving_review_count":1}}]}
EOF
  cat > "$FAKE_GH_HOME/rulesets/3.json" <<'EOF'
{"id":3,"target":"branch","conditions":{"ref_name":{"include":["refs/heads/develop"]}},
 "bypass_actors":[{"actor_id":777,"actor_type":"Team","bypass_mode":"pull_request"}],
 "rules":[{"type":"pull_request","parameters":{"allowed_merge_methods":["squash"],"required_approving_review_count":1}}]}
EOF
  cat > "$FAKE_GH_HOME/rulesets/4.json" <<'EOF'
{"id":4,"target":"branch","conditions":{"ref_name":{"include":["refs/heads/master"]}},
 "rules":[
   {"type":"pull_request","parameters":{"allowed_merge_methods":["merge"],"required_approving_review_count":0}},
   {"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"wgse-flow/check"}]}},
   {"type":"non_fast_forward"},
   {"type":"deletion"}]}
EOF
  cat > "$FAKE_GH_HOME/rulesets/5.json" <<'EOF'
{"id":5,"target":"branch","conditions":{"ref_name":{"include":["refs/heads/master"]}},
 "bypass_actors":[{"actor_id":777,"actor_type":"Team","bypass_mode":"pull_request"}],
 "rules":[{"type":"update"}]}
EOF
  cat > "$FAKE_GH_HOME/rulesets/6.json" <<'EOF'
{"id":6,"target":"tag","conditions":{"ref_name":{"include":["v*"]}},
 "bypass_actors":[{"actor_id":777,"actor_type":"Team","bypass_mode":"always"}],
 "rules":[{"type":"creation"},{"type":"update"},{"type":"deletion"}]}
EOF
  cat > "$FAKE_GH_HOME/labels.json" <<'EOF'
[{"name":"enhancement"},{"name":"bug"},{"name":"release"}]
EOF
  cat > "$FAKE_GH_HOME/team.json" <<'EOF'
{"id":777,"slug":"releasers","name":"releasers"}
EOF
  cat > "$FAKE_GH_HOME/user_teams.json" <<'EOF'
[{"slug":"acme/releasers","id":777}]
EOF
}

# wf_repo_with_config: create a scratch repository with a wgse-flow.conf and cd into it.
wf_repo_with_config() {
  local dir="$WF_TEST_TMP/repo"
  git init -q -b master "$dir"
  git -C "$dir" config user.email "test@example.com"
  git -C "$dir" config user.name "test"
  git -C "$dir" remote add origin "https://github.com/acme/vn-engine.git"
  cat > "$dir/wgse-flow.conf" <<'EOF'
branch.product = master
branch.develop = develop
prefix.feature = feature/
prefix.bugfix = bugfix/
prefix.hotfix = hotfix/
prefix.release = release/
releaser.team = acme/releasers
label.feature = enhancement
label.bugfix = bug
label.hotfix = bug
label.release = release
engine.min_version = 0.1.0
EOF
  cd "$dir"
}
