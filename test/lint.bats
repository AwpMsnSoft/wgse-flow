load 'lib/setup'

# The engine must stay bash 3.2 compatible (macOS ships bash 3.2). Lint the sources
# for the bash 4+ constructs the code review would otherwise miss.

wf_lib_files() {
  find "$WF_TEST_ROOT/lib" "$WF_TEST_ROOT/test/fake-bin" -type f -name '*.sh' -o -type f -name gh | sort
}

@test "sources pass bash -n" {
  local f
  while IFS= read -r f; do
    bash -n "$f"
  done < <(wf_lib_files)
  bash -n "$WF_TEST_ROOT/git-wgse-flow"
  bash -n "$WF_TEST_ROOT/install.sh"
  bash -n "$WF_TEST_ROOT/test/run.sh"
}

@test "sources avoid bash 4+ constructs" {
  local f bad=1
  local pattern='declare -A|declare -g|mapfile|readarray|\|&|;;&|read -i|coproc|\$\{[A-Za-z_]+(,+|\^\^)'
  while IFS= read -r f; do
    if grep -nE "$pattern" "$f"; then
      wf_err "bash 4+ construct found in $f"
      bad=0
    fi
  done < <(wf_lib_files)
  [ "$bad" -eq 1 ]
}

@test "sources contain no CRLF line endings" {
  local f bad=1
  while IFS= read -r f; do
    if grep -q $'\r' "$f"; then
      wf_err "CRLF found in $f"
      bad=0
    fi
  done < <(wf_lib_files)
  [ "$bad" -eq 1 ]
}
