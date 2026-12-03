#!/usr/bin/env bats

# `private_go_repos` in test-go.yml und lint-go.yml: ohne Liste aendert sich
# nichts, mit Liste aber ohne App-Secrets bricht der Job laut ab. Geprueft gegen
# den ausgelieferten Schritt `Check private_go_repos` (run-Rumpf und `if`), nicht
# gegen eine Kopie. Der End-zu-Ende-Fall mit echtem Runner steht in
# failure-paths-nightly.yml.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"
  export GITHUB_OUTPUT="$WORK/out"
  : > "$GITHUB_OUTPUT"
}

teardown() { rm -rf "$WORK"; }

_body() {
  yq -r '.jobs.[].steps[] | select(.name == "Check private_go_repos") | .run' \
    "$REPO_ROOT/.github/workflows/$1.yml" > "$WORK/body.sh"
  [ -s "$WORK/body.sh" ]
}

@test "ohne private_go_repos kein Token-Schritt: beide Schritte haengen an der nicht leeren Liste" {
  for wf in test-go lint-go; do
    run yq -r '.jobs.[].steps[] | select(.name == "Check private_go_repos") | .if' \
      "$REPO_ROOT/.github/workflows/$wf.yml"
    [ "$output" = "toJSON(fromJSON(inputs.private_go_repos)) != '[]'" ]
    # Der Token-Schritt laeuft nur, wenn die Pruefung gelaufen UND gelungen ist.
    run yq -r '.jobs.[].steps[] | select((.uses // "") | test("create-github-app-token")) | .if' \
      "$REPO_ROOT/.github/workflows/$wf.yml"
    [ "$output" = "steps.private.outcome == 'success'" ]
    # Genau ein Token-Schritt, ohne skip-token-revoke.
    run yq -r '[.jobs.[].steps[] | select((.uses // "") | test("create-github-app-token"))] | length' \
      "$REPO_ROOT/.github/workflows/$wf.yml"
    [ "$output" = "1" ]
    run yq -r '.jobs.[].steps[] | select((.uses // "") | test("create-github-app-token")) | .with | has("skip-token-revoke")' \
      "$REPO_ROOT/.github/workflows/$wf.yml"
    [ "$output" = "false" ]
  done
  # Standard der Eingabe ist die leere Liste.
  run yq -r '.on.workflow_call.inputs.private_go_repos.default' "$REPO_ROOT/.github/workflows/test-go.yml"
  [ "$output" = "[]" ]
}

@test "mit Liste ohne Secrets: Abbruch mit Meldung" {
  for wf in test-go lint-go; do
    _body "$wf"
    REPOS='["arena"]' CLIENT_ID="" PRIVATE_KEY="" run bash "$WORK/body.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"private_go_repos is set, but the secrets"* ]]
    [[ "$output" == *"release_please_app_client_id"* ]]
  done
}

@test "Owner im Namen: Abbruch, bevor ein Token fuer ein fremdes Repo gemintet wird" {
  for wf in test-go lint-go; do
    _body "$wf"
    REPOS='["serverkraken/arena"]' CLIENT_ID=x PRIVATE_KEY=y run bash "$WORK/body.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"bare repository names"* ]]
  done
}

@test "mit Liste und Secrets: repositories und GOPRIVATE je Repo" {
  _body test-go
  REPOS='["arena","proto"]' CLIENT_ID=x PRIVATE_KEY=y run bash "$WORK/body.sh"
  [ "$status" -eq 0 ]
  run cat "$GITHUB_OUTPUT"
  [[ "$output" == *"repositories=arena,proto"* ]]
  [[ "$output" == *"goprivate=github.com/serverkraken/arena,github.com/serverkraken/proto"* ]]
}
