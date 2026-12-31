load 'lib/setup'

@test "semver_valid accepts X.Y.Z and rejects the rest" {
  semver_valid 1.2.3
  [ "$SEM_MAJOR" = "1" ]
  [ "$SEM_MINOR" = "2" ]
  [ "$SEM_PATCH" = "3" ]
  run semver_valid 1.2
  [ "$status" -ne 0 ]
  run semver_valid v1.2.3
  [ "$status" -ne 0 ]
  run semver_valid 1.2.3-rc.1
  [ "$status" -ne 0 ]
}

@test "semver_compare orders numerically, not lexically" {
  [ "$(semver_compare 1.2.3 1.2.3)" = "0" ]
  [ "$(semver_compare 1.10.0 1.9.0)" = "1" ]
  [ "$(semver_compare 1.9.0 1.10.0)" = "-1" ]
  [ "$(semver_compare 2.0.0 1.99.99)" = "1" ]
}

@test "semver_bump zeroes the lower components" {
  [ "$(semver_bump 1.2.3 major)" = "2.0.0" ]
  [ "$(semver_bump 1.2.3 minor)" = "1.3.0" ]
  [ "$(semver_bump 1.2.3 patch)" = "1.2.4" ]
  [ "$(semver_bump 1.02.03 patch)" = "1.2.4" ]
}

@test "version_from_tag strips v and rejects other tags" {
  [ "$(version_from_tag v1.2.3)" = "1.2.3" ]
  run version_from_tag 1.2.3
  [ "$status" -ne 0 ]
  run version_from_tag v1.2.3-rc.1
  [ "$status" -ne 0 ]
}

@test "latest_version picks the highest vX.Y.Z and ignores the rest" {
  out=$(printf 'v1.9.0\nv1.10.0\nv2\nv1.10.1\nnot-a-tag\n' | latest_version)
  [ "$out" = "1.10.1" ]
  run latest_version <<< "main"
  [ "$status" -ne 0 ]
}

@test "release_name_ok is letters first, then letters and digits" {
  release_name_ok Ayaka
  [ "$?" -eq 0 ]
  release_name_ok Ayaka2
  [ "$?" -eq 0 ]
  run release_name_ok 2Ayaka
  [ "$status" -ne 0 ]
  run release_name_ok a-b
  [ "$status" -ne 0 ]
}

@test "release_resolve allows only minor and major bumps" {
  [ "$(release_resolve minor 1.2.3)" = "1.3.0" ]
  [ "$(release_resolve major 1.2.3)" = "2.0.0" ]
  [ "$(release_resolve 1.3.0 1.2.3)" = "1.3.0" ]
  [ "$(release_resolve 2.0.0 1.2.3)" = "2.0.0" ]
  run release_resolve 1.2.4 1.2.3
  [ "$status" -ne 0 ]
  run release_resolve patch 1.2.3
  [ "$status" -ne 0 ]
  run release_resolve minor ""
  [ "$status" -ne 0 ]
  [ "$(release_resolve 0.1.0 "")" = "0.1.0" ]
}

@test "slug_from_title keeps ASCII, collapses the rest, never truncates" {
  out=$(slug_from_title "Add login (v2)!")
  [ "$out" = "add-login-v2" ]
  out=$(slug_from_title "支持 Kirby 游戏引擎")
  [ "$out" = "kirby" ]
  out=$(slug_from_title "hello--world  test")
  [ "$out" = "hello-world-test" ]
  out=$(slug_from_title "trailing-dash-")
  [ "$out" = "trailing-dash" ]
  run slug_from_title "纯中文标题"
  [ "$status" -ne 0 ]
}

@test "branch_parse understands all four configured prefixes" {
  branch_parse feature/12-add-login feature/ bugfix/ hotfix/ release/
  [ "$BR_KIND" = "feature" ]
  [ "$BR_ISSUE" = "12" ]
  [ "$BR_SLUG" = "add-login" ]
  branch_parse hotfix/57-crash-on-start feature/ bugfix/ hotfix/ release/
  [ "$BR_KIND" = "hotfix" ]
  [ "$BR_ISSUE" = "57" ]
  branch_parse release/1.4.0_Ayaka feature/ bugfix/ hotfix/ release/
  [ "$BR_KIND" = "release" ]
  [ "$BR_VERSION" = "1.4.0" ]
  [ "$BR_NAME" = "Ayaka" ]
  run branch_parse main feature/ bugfix/ hotfix/ release/
  [ "$status" -ne 0 ]
  run branch_parse feature/without-issue feature/ bugfix/ hotfix/ release/
  [ "$status" -ne 0 ]
}

@test "title_parse reads type, scope, breaking marker and description" {
  title_parse "feat(core): add login"
  [ "$TITLE_TYPE" = "feat" ]
  [ "$TITLE_SCOPE" = "core" ]
  [ "$TITLE_BREAKING" = "0" ]
  [ "$TITLE_DESC" = "add login" ]
  title_parse "feat!: rewrite login"
  [ "$TITLE_BREAKING" = "1" ]
  run title_parse "not a conventional title"
  [ "$status" -ne 0 ]
  run title_parse "feat:"
  [ "$status" -ne 0 ]
}

@test "title types are assigned to kinds (ADR 0012)" {
  title_check feature "feat: x"
  [ "$?" -eq 0 ]
  title_check feature "chore(deps): x"
  [ "$?" -eq 0 ]
  title_check feature "docs: x"
  [ "$?" -eq 0 ]
  run title_check feature "fix: x"
  [ "$status" -ne 0 ]
  title_check bugfix "fix: x"
  [ "$?" -eq 0 ]
  title_check bugfix "revert: x"
  [ "$?" -eq 0 ]
  run title_check bugfix "chore: x"
  [ "$status" -ne 0 ]
  title_check hotfix "fix: x"
  [ "$?" -eq 0 ]
  title_check release "release: 1.4.0 Ayaka"
  [ "$?" -eq 0 ]
  run title_check release "feat: 1.4.0 Ayaka"
  [ "$status" -ne 0 ]
  run title_check feature "支持中文: x"
  [ "$status" -ne 0 ]
}

@test "title_default uses the kind's default type" {
  [ "$(title_default feature "Add login" 12)" = "feat: Add login (#12)" ]
  [ "$(title_default bugfix "Crash on start" 57)" = "fix: Crash on start (#57)" ]
  [ "$(title_default release "1.4.0 Ayaka")" = "release: 1.4.0 Ayaka" ]
  run title_default bogus "x"
  [ "$status" -ne 0 ]
}

@test "kind_guess_from_type maps fork PR titles" {
  [ "$(kind_guess_from_type feat)" = "feature" ]
  [ "$(kind_guess_from_type chore)" = "feature" ]
  [ "$(kind_guess_from_type revert)" = "feature" ]
  [ "$(kind_guess_from_type fix)" = "bugfix" ]
  [ "$(kind_guess_from_type release)" = "release" ]
}
