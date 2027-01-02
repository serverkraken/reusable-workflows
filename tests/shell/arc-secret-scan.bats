#!/usr/bin/env bats

setup() {
  export TOOL="$BATS_TEST_DIRNAME/../../actions/arc-secret-scan"
  export RUNNER_TEMP="$BATS_TEST_TMPDIR"
  export SCANNER="$RUNNER_TEMP/test-scanner"
  export GITHUB_OUTPUT="$RUNNER_TEMP/outputs" GITHUB_STEP_SUMMARY="$RUNNER_TEMP/summary"
  export GITHUB_EVENT_NAME=push
  cd "$RUNNER_TEMP"
  git init -q -b main
  git config user.name "Example"
  git config user.email "example@example.org"
  git commit -qm initial --allow-empty
  export BEFORE GITHUB_SHA
  BEFORE=$(git rev-parse HEAD)
  git commit -qm next --allow-empty
  GITHUB_SHA=$(git rev-parse HEAD)
  cat > "$SCANNER" <<'STUB'
#!/usr/bin/env bash
set -eu
printf '%s\n' "$@" > "$RUNNER_TEMP/args"
[[ "${FAIL:-}" != true ]] || exit 2
for i in "$@"; do
  if [[ "$i" == --report-path=* ]]; then printf '%s' "$REPORT" > "${i#*=}"; fi
done
STUB
  chmod +x "$SCANNER"
  export REPORT='{"runs":[{"results":[]}]}'
}

@test "ARC scans the entire new commit range with redaction and no retained report" {
  bash "$TOOL/scan.sh"
  grep -Fxq -- "--log-opts=$BEFORE..$GITHUB_SHA" args
  grep -Fxq -- "--redact=100" args
  grep -Fxq findings_count=0 "$GITHUB_OUTPUT"
  ! compgen -G "$RUNNER_TEMP/secret-report.*"
}

@test "manual checks and missing bases scan reachable history" {
  GITHUB_EVENT_NAME=workflow_dispatch bash "$TOOL/scan.sh"
  grep -Fxq -- "--log-opts=$GITHUB_SHA" args
  BEFORE=0000000000000000000000000000000000000000 bash "$TOOL/scan.sh"
  grep -Fxq -- "--log-opts=$GITHUB_SHA" args
}

@test "findings, malformed reports and scanner failure all block the job" {
  run env REPORT='{"runs":[{"results":[{}]},{"results":[{}]}]}' bash "$TOOL/scan.sh"
  [ "$status" -ne 0 ]
  grep -Fxq findings_count=2 "$GITHUB_OUTPUT"
  for bad in '{"runs":[]}' '{"runs":[{}]}' invalid; do
    run env REPORT="$bad" bash "$TOOL/scan.sh"
    [ "$status" -ne 0 ]
  done
  run env FAIL=true bash "$TOOL/scan.sh"
  [ "$status" -ne 0 ]
  ! compgen -G "$RUNNER_TEMP/secret-report.*"
}

@test "a different checkout or shallow clone is rejected before scan" {
  run env GITHUB_SHA="$BEFORE" bash "$TOOL/scan.sh"
  [ "$status" -ne 0 ]
  git clone -q --depth=1 "file://$RUNNER_TEMP" "$RUNNER_TEMP/shallow"
  cd "$RUNNER_TEMP/shallow"
  run bash "$TOOL/scan.sh"
  [ "$status" -ne 0 ]
  [ ! -e "$RUNNER_TEMP/args" ]
}

@test "only the direct private service workflow can use this tool path" {
  export GITHUB_REPOSITORY=serverkraken/ci-artifacts GITHUB_REPOSITORY_ID=1520961517 GITHUB_REPOSITORY_OWNER_ID=145558702
  export GITHUB_WORKFLOW_REF="$GITHUB_REPOSITORY/.github/workflows/ci.yml@refs/heads/main"
  export GITHUB_REF=refs/heads/main GITHUB_REF_PROTECTED=true
  export RUNNER_NAME=sk-ci-low-w4-runner-abc RUNNER_OS=Linux RUNNER_ARCH=X64
  for field in GITHUB_REPOSITORY_ID=1244582394 GITHUB_EVENT_NAME=pull_request GITHUB_REF_PROTECTED=false GITHUB_WORKFLOW_REF=other RUNNER_ARCH=ARM64; do
    run env "$field" bash "$TOOL/setup.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"scope rejected"* ]]
  done
  read -r source repo name version sha url < "$TOOL/tools.lock"
  [ "$source/$repo/$name" = github-releases/gitleaks/gitleaks/gitleaks ]
  [[ "$sha" =~ ^[0-9a-f]{64}$ ]]
  [[ "$url" == "https://github.com/$repo/releases/download/$version/gitleaks_${version#v}_linux_x64.tar.gz" ]]
}
