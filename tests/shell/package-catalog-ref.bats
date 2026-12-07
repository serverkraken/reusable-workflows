#!/usr/bin/env bats

# Der Schritt `catalog-ref` aus dem Job `guard` von package.yml.
#
# Getestet wird der AUSGELIEFERTE run-Rumpf: er wird aus der YAML gezogen und
# ausgefuehrt, nicht eine Kopie davon (Muster cleanup-images-probe.bats).
#
# Der Schritt bestimmt, von welchem Katalog-Commit die Skripte stammen, die
# signieren. Fail-closed: ein leerer, fremder oder unlesbarer Kontextwert bricht
# ab und schreibt nichts nach GITHUB_OUTPUT; es gibt keinen Rueckfall auf einen
# beweglichen Tag. Der Mechanismus (Kontextwerte `job.workflow_sha` und
# `job.workflow_ref` im aufgerufenen Workflow) wurde in einem Probelauf belegt.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"

  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$REPO_ROOT/.github/workflows/package.yml" catalog-ref > "$WORK/body.sh"
  [ -s "$WORK/body.sh" ]

  SHA="0123456789abcdef0123456789abcdef01234567"
  WF="serverkraken/reusable-workflows/.github/workflows/package.yml"
  : > "$WORK/out"
}

teardown() {
  rm -rf "$WORK"
}

# $1 = job.workflow_sha, $2 = job.workflow_ref
run_body() {
  WORKFLOW_SHA="$1" WORKFLOW_REF="$2" GITHUB_OUTPUT="$WORK/out" bash "$WORK/body.sh"
}

assert_refused() {
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::Katalog-Ref nicht bestimmbar"* ]]
  # Fail-closed: nichts fuer die folgenden Jobs.
  [ ! -s "$WORK/out" ]
}

@test "catalog-ref takes the commit of the called workflow from the context" {
  run run_body "$SHA" "$WF@refs/tags/v4.40.0"
  [ "$status" -eq 0 ]
  [[ "$(cat "$WORK/out")" == *"catalog_sha=$SHA"* ]]
  [[ "$(cat "$WORK/out")" == *"catalog_ref=refs/tags/v4.40.0"* ]]
}

@test "catalog-ref accepts the local self-ci call of a pull request" {
  run run_body "$SHA" "$WF@refs/pull/12/merge"
  [ "$status" -eq 0 ]
  [[ "$(cat "$WORK/out")" == *"catalog_sha=$SHA"* ]]
}

@test "catalog-ref writes exactly the two outputs" {
  run run_body "$SHA" "$WF@refs/tags/v4.40.0"
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$WORK/out" | tr -d ' ')" -eq 2 ]
}

@test "catalog-ref refuses an empty context value" {
  run run_body "" "$WF@refs/tags/v4.40.0"
  assert_refused
}

@test "catalog-ref refuses an empty workflow ref" {
  run run_body "$SHA" ""
  assert_refused
}

@test "catalog-ref refuses a commit that is not 40 lowercase hex digits" {
  for bad in "0123456789abcdef" "${SHA}0" "${SHA:1}" "0123456789ABCDEF0123456789ABCDEF01234567" "v4" "main" "0123456789abcdef0123456789abcdef0123456g"; do
    : > "$WORK/out"
    run run_body "$bad" "$WF@refs/tags/v4.40.0"
    assert_refused
  done
}

@test "catalog-ref refuses a foreign repository" {
  run run_body "$SHA" "evil/reusable-workflows/.github/workflows/package.yml@refs/tags/v4.40.0"
  assert_refused
}

@test "catalog-ref refuses another workflow file of the catalog" {
  run run_body "$SHA" "serverkraken/reusable-workflows/.github/workflows/docker-build.yml@refs/tags/v4.40.0"
  assert_refused
}

@test "catalog-ref refuses a workflow ref that only starts like the catalog" {
  run run_body "$SHA" "serverkraken/reusable-workflows-fork/.github/workflows/package.yml@refs/tags/v4.40.0"
  assert_refused
}

@test "catalog-ref refuses a workflow ref without a readable ref" {
  run run_body "$SHA" "$WF@"
  assert_refused
  : > "$WORK/out"
  run run_body "$SHA" "$WF@refs/tags/v1 ::error::x"
  assert_refused
}

@test "catalog-ref refuses a newline in the ref so no output line can be injected" {
  run run_body "$SHA" "$WF@refs/tags/v1"$'\n'"catalog_sha=$SHA"
  assert_refused
}

@test "catalog-ref lets a branch ref and a commit ref through (the summary warns)" {
  # Zugelassen, weil die Self-CI des Katalogs so aufruft; die Zusammenfassung des
  # Atoms warnt, dass solche Pakete serverkraken-public nicht bestehen.
  run run_body "$SHA" "$WF@refs/heads/main"
  [ "$status" -eq 0 ]
  [[ "$(cat "$WORK/out")" == *"catalog_ref=refs/heads/main"* ]]
  : > "$WORK/out"
  run run_body "$SHA" "$WF@$SHA"
  [ "$status" -eq 0 ]
  [[ "$(cat "$WORK/out")" == *"catalog_ref=$SHA"* ]]
}
