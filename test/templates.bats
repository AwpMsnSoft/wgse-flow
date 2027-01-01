load 'lib/setup'

# The workflow template is what `init` installs and what the pilot runs verbatim, but
# it cannot be executed in the suite. Its contract with the engine is asserted
# textually: the required check's context name, the PR number variable the engine
# reads, and the two checkouts in the right order (the pull request before the engine).
# A template bug here is invisible locally and deadlocks pull requests on GitHub.

TEMPLATE="$WF_TEST_ROOT/templates/workflows/wgse-flow.yml"

steps_of() { sed -n 's/^      - name: //p' "$TEMPLATE"; }

# block FROM TO: the non-empty lines of the step named FROM, up to the step named TO.
block() {
  awk -v from="- name: $1" -v to="- name: $2" \
    'index($0, from) { on = 1; next } index($0, to) { on = 0 } on && NF' "$TEMPLATE"
}

@test "the workflow template carries the engine's contract" {
  grep -qxF "    name: $WF_CHECK_NAME" "$TEMPLATE"
  grep -qxF "  pull_request:" "$TEMPLATE"
  grep -qxF "  pull-requests: write" "$TEMPLATE"
  grep -qxF "      WGSE_FLOW_REF: WGSE_FLOW_REF_PLACEHOLDER" "$TEMPLATE"
  grep -qxF '      WGSE_FLOW_PR_NUMBER: ${{ github.event.pull_request.number }}' "$TEMPLATE"
  grep -qxF '      GH_TOKEN: ${{ github.token }}' "$TEMPLATE"
  grep -qxF '          git wgse-flow --yes check pr --comment' "$TEMPLATE"
}

@test "the workflow template checks out the pull request before the engine" {
  [ "$(steps_of | wc -l)" -eq 3 ]
  [ "$(steps_of | sed -n 1p)" = "check out the pull request" ]
  [ "$(steps_of | sed -n 2p)" = "check out the engine at the pinned version" ]
  [ "$(steps_of | sed -n 3p)" = "check the pull request against the workflow conventions" ]

  local pr engine
  pr=$(block "check out the pull request" "check out the engine at the pinned version")
  engine=$(block "check out the engine at the pinned version" "check the pull request against the workflow conventions")

  # the pull request checkout: the repository itself, no other repository or path
  grep -qx '        uses: actions/checkout@v7' <<<"$pr"
  ! grep -Eq '(^|[[:space:]])(repository|path|ref):' <<<"$pr"
  # the engine checkout: the engine repository, pinned through WGSE_FLOW_REF, at .wgse-flow
  grep -qx '        uses: actions/checkout@v7' <<<"$engine"
  grep -qx '          repository: AwpMsnSoft/wgse-flow' <<<"$engine"
  grep -qx '          ref: ${{ env.WGSE_FLOW_REF }}' <<<"$engine"
  grep -qx '          path: .wgse-flow' <<<"$engine"
  # no workflow token may survive into the check step
  [ "$(grep -c 'persist-credentials: false' "$TEMPLATE")" -eq 2 ]
}
