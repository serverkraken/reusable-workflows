#!/usr/bin/env bats

setup() {
  export ROOT="$BATS_TEST_DIRNAME/../.." RUNNER_TEMP="$BATS_TEST_TMPDIR"
  cd "$RUNNER_TEMP"
  export PATH="$PWD:$PATH" GH_REPO=org/demo DEFAULT_BRANCH=main GITHUB_SHA=sha
  export GITHUB_STEP_SUMMARY=summary GITHUB_SERVER_URL=https://github.com GITHUB_RUN_ID=123
  export EXPECTED=linux/amd64,linux/arm64 ACTUAL=linux/amd64,linux/arm64 RESULT=success COUNT=0
  export REF="ghcr.io/org/demo@sha256:$(printf '%064d' 1)"
  export SCANNED="$REF"
  mkdir scripts
  cp "$ROOT"/scripts/report-regression.sh scripts/
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/rescan-image.yml" decision > decision
  cat > gh <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
  'api repos/org/demo/git/ref/heads/main') echo "${CURRENT:-sha}" ;;
  'api repos/org/demo/actions/runs/123') echo '{"run_attempt":2,"conclusion":"success","status":"completed"}' ;;
  'issue list') echo "${ISSUES:-[]}" ;;
  'api repos/org/demo/labels/ci-nightly') exit 0 ;;
  'issue '*) echo "$*" >> issued ;;
  *) exit 92 ;;
esac
GH
  chmod +x gh
}

@test "pin lookup reads a consumer digest and rejects ambiguous, missing and floating references" {
  repo=ghcr.io/org/demo
  target="$repo:v1.2.3@${REF#*@}"
  for line in "ARG BASE_IMAGE=$target" "FROM $target AS build" "  image: \"$target\""; do
    run python3 "$ROOT/scripts/pinned-image.py" "$repo" <<< "$line"
    [ "$status" -eq 0 ] && [ "$output" = "$REF" ]
  done
  for line in "# image: $target" "image: $repo:latest" "FROM $target-extra" "image: other" \
              "$(printf 'FROM %s\nFROM %s@sha256:%064d\n' "$target" "$repo" 2)"; do
    run python3 "$ROOT/scripts/pinned-image.py" "$repo" <<< "$line"
    [ "$status" -ne 0 ]
  done
}

@test "incomplete, superseded or failed scans can never close a finding" {
  export ISSUES='[{"number":9,"title":"CI auf main · Trivy ghcr.io/org/demo"}]'
  for invalid in RESULT=failure RESULT=skipped RESULT=cancelled COUNT='' COUNT=unknown ACTUAL=linux/amd64 SCANNED=other CURRENT=new; do
    run env "$invalid" bash decision
    [ "$status" -ne 0 ]
    [ ! -e issued ]
  done
  bash decision
  grep -F 'issue close 9' issued
}

@test "findings open or update the same image issue and fail the run" {
  COUNT=1 run bash decision
  [ "$status" -ne 0 ]
  grep -F 'issue create' issued
  export ISSUES='[{"number":9,"title":"CI auf main · Trivy ghcr.io/org/demo"}]'
  COUNT=3 run bash decision
  [ "$status" -ne 0 ]
  grep -F 'issue comment 9' issued
  grep -F "$REF" issued
}

@test "main workflow regression tracking ignores older attempts and only accepts this branch head" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/report-main.yml" track > track
  export CHECK_NAME=ci SHA=sha RUN=123 ATTEMPT=2 RUN_URL=run
  export ISSUES='[{"number":3,"title":"CI auf main · ci"}]'
  CURRENT=new bash track
  ATTEMPT=1 bash track
  [ ! -e issued ]
  bash track
  grep -F 'issue close 3' issued
}

@test "all deployed consumers must independently resolve the same digest" {
  cp "$ROOT/scripts/pinned-image.py" scripts/
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/rescan-image.yml" resolve > resolve
  export IMAGE=ghcr.io/org/demo GITHUB_REPOSITORY=org/demo GITHUB_OUTPUT=out PLATFORMS=linux/amd64
  export SOURCE=$'check.yaml\nfull.yaml'
  cat > gh <<'GH'
#!/usr/bin/env bash
case "$4" in
  repos/org/demo/contents/check.yaml?ref=sha) echo "image: $REF" ;;
  repos/org/demo/contents/full.yaml?ref=sha) echo "image: $SCANNED" ;;
  *) exit 92 ;;
esac
GH
  bash resolve
  [ "$(cat out)" = "ref=$REF" ]
  : > out
  export SCANNED="$IMAGE@sha256:$(printf '%064d' 2)"
  run bash resolve
  [ "$status" -ne 0 ]
  [ ! -s out ]
  SOURCE='' run bash resolve
  [ "$status" -ne 0 ]
}

@test "private reader requires a default-branch dispatch or schedule and an immutable same-owner GHCR pin" {
  export GITHUB_REPOSITORY_OWNER=org GITHUB_REF=refs/heads/main GITHUB_EVENT_NAME=schedule
  export IMAGE_REF="$REF" GITHUB_OUTPUT=out
  file="$ROOT/.github/workflows/trivy-image.yml"
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$file" slug > slug.sh
  for event in schedule workflow_dispatch; do
    : > out
    GITHUB_EVENT_NAME="$event" bash slug.sh
    grep -Fx 'consumer_pin=true' out
  done
  for invalid in GITHUB_EVENT_NAME=pull_request GITHUB_EVENT_NAME=pull_request_target GITHUB_EVENT_NAME=push \
    GITHUB_REF=refs/heads/feature GITHUB_REF=refs/tags/main DEFAULT_BRANCH='' GITHUB_REPOSITORY_OWNER=other \
    IMAGE_REF=ghcr.io/org/demo:v1 "IMAGE_REF=${REF/ghcr.io/other.io}" "IMAGE_REF=${REF/org/org2}" \
    "IMAGE_REF=${REF/org/org/..}" "IMAGE_REF=$REF-extra" "IMAGE_REF=${REF%?}"; do
    : > out
    env "$invalid" bash slug.sh
    if grep -q '^consumer_pin=' out; then echo "unexpected reader for $invalid"; return 1; fi
  done
  [[ "$(yq '.jobs.scan.steps[] | select(.name == "Log in to GHCR") | .with.token' "$file")" == \
    "\${{ steps.slug.outputs.consumer_pin == 'true' && secrets.rescan_ghcr_read_token || github.token }}" ]]
  [ "$(yq '.jobs.scan.secrets.rescan_ghcr_read_token' "$ROOT/.github/workflows/rescan-image.yml")" = \
    '${{ secrets.rescan_ghcr_read_token }}' ]
}
