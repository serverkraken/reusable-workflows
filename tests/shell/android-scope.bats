#!/usr/bin/env bats

setup() {
  export WORK="$BATS_TEST_TMPDIR" GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out"
  export APPS='["apps/mobile","apps/tools"]' DRAFT=false
  python3 tests/shell/lib/extract-run-body.py \
    tests/fixtures/onboard/flutter-app/expected/.github/workflows/ci-android.yml choose > "$WORK/select"
  mkdir "$WORK/checkout"
  cd "$WORK/checkout"
  git init -q
  git config user.name test
  git config user.email test@example.com
  mkdir -p apps/mobile apps/tools
  touch apps/mobile/lib.dart apps/tools/lib.dart
  git add .
  git commit -qm base
  BASE=$(git rev-parse HEAD)
  export BASE
}

select_builds() {
  git add .
  git commit -qm change
  bash "$WORK/select"
  jq -enc --argjson actual "$(cut -d= -f2- "$GITHUB_OUTPUT")" --argjson expected "$1" '$actual==$expected'
}

@test "Android builds only the app that changed" {
  echo changed > apps/tools/lib.dart
  select_builds '["apps/tools"]'
}

@test "shared and unknown changes run all Android builds" {
  touch unknown
  echo changed > apps/tools/lib.dart
  select_builds "$APPS"
}

@test "renamed files cannot silently drop a build" {
  git mv apps/mobile/lib.dart apps/tools/lib2.dart
  select_builds "$APPS"
}

@test "deleted files cannot silently drop a build" {
  git rm -q apps/tools/lib.dart
  select_builds "$APPS"
}

@test "draft, branch and incomplete comparisons have explicit outcomes" {
  echo changed > apps/mobile/lib.dart
  git commit -qam change
  for base in "" unknown; do
    : > "$GITHUB_OUTPUT"
    BASE="$base" bash "$WORK/select"
    [ "$(cut -d= -f2- "$GITHUB_OUTPUT" | jq -c .)" = "$APPS" ]
  done
  : > "$GITHUB_OUTPUT"
  DRAFT=true bash "$WORK/select"
  [ "$(<"$GITHUB_OUTPUT")" = 'paths=[]' ]
}
