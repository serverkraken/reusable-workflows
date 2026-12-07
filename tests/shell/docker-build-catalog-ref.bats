#!/usr/bin/env bats

# Die vier Schritte `catalog-ref` aus docker-build.yml (Jobs version, build, merge,
# post-comment), als gezogene run-Rumpf. Die Eingabe `catalog_ref` bindet den
# Katalog-Checkout an einen Commit; package.yml setzt sie, damit der geschachtelte
# Build keinen Code von einem beweglichen Tag ausfuehrt. Leer bleibt alles wie vorher.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"
  for n in 0 1 2 3; do
    python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
      "$REPO_ROOT/.github/workflows/docker-build.yml" catalog-ref "$n" > "$WORK/body$n.sh"
    [ -s "$WORK/body$n.sh" ]
  done
  SHA="0123456789abcdef0123456789abcdef01234567"
  SELF="fedcba9876543210fedcba9876543210fedcba98"
  : > "$WORK/out"
}

teardown() {
  rm -rf "$WORK"
}

# $1 = Rumpf-Nummer, $2 = IS_SELF_CI, $3 = INPUT_CATALOG_REF
run_body() {
  IS_SELF_CI="$2" SELF_SHA="$SELF" INPUT_CATALOG_REF="$3" GITHUB_OUTPUT="$WORK/out" \
    bash "$WORK/body$1.sh"
}

@test "the four ref steps exist and mention the input" {
  [ -s "$WORK/body3.sh" ]
  run python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$REPO_ROOT/.github/workflows/docker-build.yml" catalog-ref 4
  [ "$status" -ne 0 ]
}

@test "catalog_ref wins over the floating major and over the self-ci sha" {
  for n in 0 1 2 3; do
    : > "$WORK/out"
    run run_body "$n" false "$SHA"
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/out")" = "ref=$SHA" ]
    : > "$WORK/out"
    run run_body "$n" true "$SHA"
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/out")" = "ref=$SHA" ]
  done
}

@test "an empty catalog_ref keeps the behaviour of before" {
  for n in 0 1 2 3; do
    : > "$WORK/out"
    run run_body "$n" false ""
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/out")" = "ref=v4" ]
    : > "$WORK/out"
    run run_body "$n" true ""
    [ "$status" -eq 0 ]
    [ "$(cat "$WORK/out")" = "ref=$SELF" ]
  done
}

@test "a catalog_ref that is not 40 lowercase hex digits fails closed" {
  for bad in "v4" "main" "0123456789abcdef" "${SHA}0" "${SHA:1}" "0123456789ABCDEF0123456789ABCDEF01234567" "refs/tags/v4.40.0"; do
    for n in 0 1 2 3; do
      : > "$WORK/out"
      run run_body "$n" false "$bad"
      [ "$status" -eq 1 ]
      [[ "$output" == *"catalog_ref must be a 40 digit commit hash"* ]]
      [ ! -s "$WORK/out" ]
    done
  done
}
