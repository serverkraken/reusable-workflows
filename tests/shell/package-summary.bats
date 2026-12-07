#!/usr/bin/env bats

# Der Schritt `summary` aus package.yml: gezogener run-Rumpf, mit Umgebung gefuettert.
#
# Die Zusammenfassung darf `trustPolicy: serverkraken-public` nur nennen, wenn die
# Pruefkette im Kern das Paket annimmt: Ereignis push, Ref ein voller Tag vX.Y.Z,
# Eingabe tag leer oder gleich dem gepushten Tag, Katalog-Ref ein voller Tag.
# Keyless-Signaturen sind nicht rueckholbar; eine falsche Bescheinigung waere
# schlimmer als keine.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$REPO_ROOT/.github/workflows/package.yml" summary > "$WORK/body.sh"
  [ -s "$WORK/body.sh" ]

  D1="sha256:1111111111111111111111111111111111111111111111111111111111111111"
  D2="sha256:2222222222222222222222222222222222222222222222222222222222222222"
  D3="sha256:3333333333333333333333333333333333333333333333333333333333333333"
  # Ausgangslage: sauberer keyless-Lauf auf einem Tag-Push.
  export GAME=pakettest MODE=keyless INPUT_TAG="" TAG=v1.2.3 VERSION=1.2.3 WORKLOAD_KIND=GameServer
  export PREFIX=serverkraken/pakettest KEY_FILE=.cosign/cosign.key.sops
  export CATALOG_REF=refs/tags/v4.40.0
  export PACKAGE_DIGEST="$D1" GAME_DIGEST="$D2" ADAPTER_DIGEST="$D3"
  export SIGNED_MODE=keyless RESULTS="success success success success success success skipped"
  export EVENT_NAME=push REF=refs/tags/v1.2.3 COSIGN_VERSION=v3.1.4
  export GITHUB_STEP_SUMMARY="$WORK/summary.md"
  : > "$GITHUB_STEP_SUMMARY"
}

teardown() {
  rm -rf "$WORK"
}

summary() { cat "$GITHUB_STEP_SUMMARY"; }

run_body() { bash "$WORK/body.sh"; }

assert_rejected() {
  # $1 = Teil des Grundes
  local s; s="$(summary)"
  [[ "$s" == *"does not satisfy serverkraken-public"* ]]
  [[ "$s" == *"$1"* ]]
  [[ "$s" != *"trustPolicy:"* ]]
}

@test "summary names serverkraken-public for a clean keyless tag push" {
  run run_body
  [ "$status" -eq 0 ]
  local s; s="$(summary)"
  [[ "$s" == *"## package"* ]]
  [[ "$s" == *"trustPolicy: serverkraken-public"* ]]
  [[ "$s" != *"does not satisfy serverkraken-public"* ]]
  [[ "$s" == *"ghcr.io/serverkraken/pakettest/package@$D1"* ]]
  [[ "$s" == *"package.yml@refs/tags/v4.40.0"* ]]
  [[ "$s" == *"Result:** ✓"* ]]
}

@test "summary accepts an input tag equal to the pushed tag" {
  INPUT_TAG=v1.2.3 run run_body
  [[ "$(summary)" == *"trustPolicy: serverkraken-public"* ]]
}

@test "summary rejects an event other than push" {
  EVENT_NAME=workflow_dispatch run run_body
  assert_rejected "not a push"
}

@test "summary rejects a branch ref" {
  REF=refs/heads/main run run_body
  assert_rejected "not a tag"
}

@test "summary rejects a prerelease tag that the glob would let through" {
  REF=refs/tags/v1.2.3-rc1 run run_body
  assert_rejected "not a tag"
}

@test "summary rejects a tag with leading zeros" {
  REF=refs/tags/v01.2.3 run run_body
  assert_rejected "not a tag"
}

@test "summary rejects an input tag that differs from the pushed tag" {
  INPUT_TAG=v1.2.4 run run_body
  assert_rejected "differs from the pushed tag"
}

@test "summary rejects the moving major as catalog ref" {
  CATALOG_REF=refs/tags/v4 run run_body
  assert_rejected "not pin the catalog to a full tag"
}

@test "summary rejects a branch and a commit as catalog ref" {
  CATALOG_REF=refs/heads/main run run_body
  assert_rejected "not pin the catalog to a full tag"
  : > "$GITHUB_STEP_SUMMARY"
  CATALOG_REF=0123456789abcdef0123456789abcdef01234567 run run_body
  assert_rejected "not pin the catalog to a full tag"
}

@test "summary lists every reason when several conditions fail" {
  EVENT_NAME=pull_request REF=refs/pull/3/merge CATALOG_REF=refs/heads/main run run_body
  local s; s="$(summary)"
  [[ "$s" == *"not a push"* && "$s" == *"not a tag"* && "$s" == *"not pin the catalog"* ]]
}

@test "summary for key mode shows a placeholder policy and no keyless warning" {
  MODE=key SIGNED_MODE=key CATALOG_REF=refs/heads/main EVENT_NAME=workflow_dispatch run run_body
  local s; s="$(summary)"
  [[ "$s" == *"trustPolicy: <your private trust policy>"* ]]
  [[ "$s" != *"does not satisfy serverkraken-public"* ]]
  [[ "$s" == *"key signature: .cosign/cosign.key.sops"* ]]
}

@test "summary for a failed run reports it and prints no PackageVersion" {
  SIGNED_MODE="" RESULTS="success success failure skipped skipped skipped skipped" run run_body
  local s; s="$(summary)"
  [[ "$s" == *"Result:** ✗"* ]]
  [[ "$s" != *"PackageVersion"* ]]
  [[ "$s" != *"trustPolicy:"* ]]
}

@test "summary prints no artifact table when the plan produced no prefix" {
  PREFIX="" PACKAGE_DIGEST="" GAME_DIGEST="" ADAPTER_DIGEST="" SIGNED_MODE="" TAG="" \
    RESULTS="success failure skipped skipped skipped skipped skipped" run run_body
  local s; s="$(summary)"
  [[ "$s" == *"## package"* ]]
  [[ "$s" != *"ghcr.io//"* ]]
  [[ "$s" != *"| package |"* ]]
}

@test "summary neutralises odd characters of the game name and key file" {
  GAME='a`b: c' MODE=key SIGNED_MODE=key KEY_FILE='x`y z' run run_body
  local s; s="$(summary)"
  [[ "$s" != *'a`b'* ]]
  [[ "$s" != *'x`y'* ]]
}

@test "the PackageVersion snippet names the workload kind of the manifest" {
  run run_body
  [ "$status" -eq 0 ]
  local s; s="$(summary)"
  [[ "$s" == *$'  version: "1.2.3"\n  workloadKind: GameServer\n  artifact:'* ]]
  : > "$GITHUB_STEP_SUMMARY"
  MODE=key SIGNED_MODE=key WORKLOAD_KIND=GameService run run_body
  [[ "$(summary)" == *"  workloadKind: GameService"* ]]
}

@test "the snippet leaves out a workload kind it cannot vouch for" {
  WORKLOAD_KIND='Game Server' run run_body
  [ "$status" -eq 0 ]
  [[ "$(summary)" == *"  workloadKind: <from identity.workloadKind>"* ]]
}
