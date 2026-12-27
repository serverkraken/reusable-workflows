#!/usr/bin/env bats

setup() {
  export GITHUB_ENV="$BATS_TEST_TMPDIR/env" GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary"
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/outputs" CONTRACT_FILE=api/openapi.yaml
  export GITHUB_EVENT_NAME=pull_request
  cd "$BATS_TEST_TMPDIR"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$BATS_TEST_DIRNAME/../../.github/workflows/mise-run.yml" baseline > baseline
  git init -q -b main
  git config user.name test
  git config user.email test@example.org
  git config commit.gpgsign false
  mkdir api
  echo 'openapi: 3.1.0' > "$CONTRACT_FILE"
  git add api
  git commit -qm base
  BASE=$(git rev-parse HEAD)
  git checkout -qb topic
  echo 'paths: {}' >> "$CONTRACT_FILE"
  git commit -qam change
  HEAD=$(git rev-parse HEAD)
  git checkout -q main
  git merge --no-ff -qm merged topic
  GITHUB_SHA=$(git rev-parse HEAD)
  export HEAD BASE GITHUB_SHA
}

@test "compatibility and SDK tasks share the actual base on a PR or push" {
  bash baseline
  [ "$(cat "$GITHUB_ENV")" = "CONTRACT_BASE=$BASE" ]
  GITHUB_EVENT_NAME=push BASE="$HEAD" bash baseline
  [ "$(tail -1 "$GITHUB_ENV")" = "CONTRACT_BASE=$HEAD" ]
}

@test "obsolete parent, wrong revision, missing contract and unsupported events block the tasks" {
  for invalid in BASE="$HEAD" HEAD="$BASE" GITHUB_SHA="$BASE" CONTRACT_FILE=api/missing.yaml \
    CONTRACT_FILE=../openapi.yml GITHUB_EVENT_NAME=workflow_dispatch; do
    run env "$invalid" bash baseline
    [ "$status" -ne 0 ]
    [ ! -e "$GITHUB_ENV" ]
    grep -Fx 'failure_reason=invalid_contract_base' "$GITHUB_OUTPUT"
  done
}

@test "an empty contract after a push cannot turn into a successful comparison" {
  : > "$CONTRACT_FILE"
  git commit -qam empty
  GITHUB_SHA=$(git rev-parse HEAD)
  GITHUB_EVENT_NAME=push run bash baseline
  [ "$status" -ne 0 ]
  [ ! -e "$GITHUB_ENV" ]
}
