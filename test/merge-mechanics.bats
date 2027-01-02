load 'lib/setup'

# Regression tests for the merge mechanics behind the landing strategy: squash into
# develop, merge commits into master, the back-merge as a true merge.

mm_init() { # DIR
  git init -q -b master "$1"
  cd "$1"
  git config user.email "t@t"
  git config user.name "t"
  echo "line: 1" > f.txt; git add .; git commit -qm init
  git checkout -qb develop
  git checkout -qb feature/1-a develop
  echo "line: A" > f.txt; git add .; git commit -qm "feat: a"
  git checkout -q develop
  git merge -q --squash feature/1-a >/dev/null 2>&1
  git commit -qm "feat: a (#1)"
  git checkout -qb release/1.0.0 develop
}

mm_stabilize_true_merge() {
  echo "line: A (stab)" > f.txt; git add .; git commit -qm "fix: stabilization"
  git checkout -q master
  git merge -q --no-ff release/1.0.0 -m "Merge PR #2" >/dev/null
  git tag v1.0.0
}

mm_backmerge_true() {
  git checkout -q develop
  git merge -q --no-ff master -m "back-merge" >/dev/null
}

mm_backmerge_squash() {
  git checkout -q develop
  git merge -q --squash master >/dev/null 2>&1
  git commit -qm "back-merge" >/dev/null
}

mm_feature_c_same_line() {
  git checkout -qb feature/3-c develop
  echo "line: A (stab) plus C" > f.txt; git add .; git commit -qm "feat: c"
  git checkout -q develop
  git merge -q --squash feature/3-c >/dev/null 2>&1
  git commit -qm "feat: c (#3)" >/dev/null
  git checkout -qb release/1.1.0 develop
  git checkout -q master
}

mm_merge() { # BRANCH: print CLEAN or CONFLICT
  local out=CLEAN
  if ! git merge --no-ff "$1" -m merge >/dev/null 2>&1; then
    out=CONFLICT
  fi
  git merge --abort >/dev/null 2>&1 || true
  echo "$out"
}

@test "A: true merge everywhere keeps the next release clean" {
  local d="$WF_TEST_TMP/mm-a"; mm_init "$d"
  mm_stabilize_true_merge
  mm_backmerge_true
  mm_feature_c_same_line
  [ "$(mm_merge release/1.1.0)" = "CLEAN" ]
}

@test "B: a squashed back-merge conflicts at the next release on stabilization lines" {
  local d="$WF_TEST_TMP/mm-b"; mm_init "$d"
  mm_stabilize_true_merge
  mm_backmerge_squash
  mm_feature_c_same_line
  [ "$(mm_merge release/1.1.0)" = "CONFLICT" ]
}

@test "B2: a squashed back-merge is harmless when the next release touches other files" {
  local d="$WF_TEST_TMP/mm-b2"; mm_init "$d"
  mm_stabilize_true_merge
  mm_backmerge_squash
  git checkout -qb feature/3-c develop
  echo c > g.txt; git add .; git commit -qm "feat: c"
  git checkout -q develop
  git merge -q --squash feature/3-c >/dev/null 2>&1
  git commit -qm "feat: c (#3)" >/dev/null
  git checkout -qb release/1.1.0 develop
  git checkout -q master
  [ "$(mm_merge release/1.1.0)" = "CLEAN" ]
}

@test "C: a squashed release conflicts on back-merge even when develop did not advance" {
  local d="$WF_TEST_TMP/mm-c"; mm_init "$d"
  echo "line: A (stab)" > f.txt; git add .; git commit -qm "fix: stabilization"
  git checkout -q master
  git merge -q --squash release/1.0.0 >/dev/null 2>&1
  git commit -qm "release: 1.0.0 (#2)" >/dev/null
  git checkout -q develop
  [ "$(mm_merge master)" = "CONFLICT" ]
}

@test "D: a squashed release without stabilization conflicts when develop advanced on the same lines" {
  local d="$WF_TEST_TMP/mm-d"; mm_init "$d"
  git checkout -q master
  git merge -q --squash release/1.0.0 >/dev/null 2>&1
  git commit -qm "release: 1.0.0 (#2)" >/dev/null
  git checkout -q develop
  git checkout -qb feature/2-b develop
  echo "line: A then B" > f.txt; git add .; git commit -qm "feat: b"
  git checkout -q develop
  git merge -q --squash feature/2-b >/dev/null 2>&1
  git commit -qm "feat: b (#2)" >/dev/null
  [ "$(mm_merge master)" = "CONFLICT" ]
}

@test "E: a squashed release without stabilization is clean when develop advanced elsewhere" {
  local d="$WF_TEST_TMP/mm-e"; mm_init "$d"
  git checkout -q master
  git merge -q --squash release/1.0.0 >/dev/null 2>&1
  git commit -qm "release: 1.0.0 (#2)" >/dev/null
  git checkout -q develop
  git checkout -qb feature/2-b develop
  echo b > b.txt; git add .; git commit -qm "feat: b"
  git checkout -q develop
  git merge -q --squash feature/2-b >/dev/null 2>&1
  git commit -qm "feat: b (#2)" >/dev/null
  [ "$(mm_merge master)" = "CLEAN" ]
}
