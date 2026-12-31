load 'lib/setup'

@test "install.sh installs into a chosen directory and verifies itself" {
  local dir="$WF_TEST_TMP/inst"
  run "$WF_TEST_ROOT/install.sh" --dir="$dir"
  [ "$status" -eq 0 ]
  [[ "$output" == *"installed: $dir"* ]]
  [[ "$output" == *"verified: git wgse-flow --version runs"* ]]
  [ -x "$dir/git-wgse-flow" ]
}

@test "install.sh prints a PowerShell hint with a usable path form" {
  local dir="$WF_TEST_TMP/inst2"
  run "$WF_TEST_ROOT/install.sh" --dir="$dir"
  [ "$status" -eq 0 ]
  if [[ "$OSTYPE" == msys* || "$OSTYPE" == cygwin* ]]; then
    # the registry one-liner runs in PowerShell: an MSYS-form path would be useless there
    [[ "$output" != *"\"\$p;$dir\""* ]]
    [[ "$output" == *ExpandString* ]]
  else
    [[ "$output" == *"\"\$p;$dir\""* ]]
  fi
}
