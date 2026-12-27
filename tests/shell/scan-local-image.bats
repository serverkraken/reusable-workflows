#!/usr/bin/env bats

setup() {
  local root="$BATS_TEST_DIRNAME/../.."
  export GITHUB_ACTION_PATH="$root/actions/scan-local-image"
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/output" GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary"
  export RUNNER_TEMP="$BATS_TEST_TMPDIR" TIMEOUT_MINUTES=15 PLATFORM=linux/arm64
  export IMAGE_ID="sha256:$(printf 'a%.0s' {1..64})"
  cd "$BATS_TEST_TMPDIR"
  python3 "$root/tests/shell/lib/extract-run-body.py" "$GITHUB_ACTION_PATH/action.yml" scan > step
  cat > docker <<'DOCKER'
#!/usr/bin/env bash
[[ "$1 $2 $3" == "image inspect --format" && "$5" == "$IMAGE_ID" ]] || exit 91
echo "${ACTUAL:-$IMAGE_ID $PLATFORM}"
exit "${DOCKER_STATUS:-0}"
DOCKER
  cat > trivy <<'TRIVY'
#!/usr/bin/env bash
printf '%s\n' "$@" > arguments
echo "scanner output"
exit "${SCAN_STATUS:-0}"
TRIVY
  chmod +x docker trivy
  export PATH="$PWD:$PATH"
}

@test "local scan returns the same image ID only after a Docker-only scan" {
  bash -e -o pipefail step
  [ "$(<output)" = "image_id=$IMAGE_ID" ]
  [[ "$(<summary)" == *"$PLATFORM"*"$IMAGE_ID"* ]]
  python3 - "$IMAGE_ID" <<'PY'
import pathlib, sys
args = pathlib.Path('arguments').read_text().splitlines()
assert args[0] == 'image' and args[-1] == sys.argv[1]
for key, value in [('--image-src','docker'),('--exit-code','1'),('--timeout','15m'),
                   ('--config',''),('--ignorefile',''),('--severity','HIGH,CRITICAL'),
                   ('--scanners','vuln,secret,misconfig')]:
    assert args.count(key)==1 and args[args.index(key)+1]==value
assert '--ignore-unfixed' in args and '--input' not in args
PY
}

@test "image mismatch, missing state, invalid timeout and mutable tags never reach Trivy" {
  for invalid in "ACTUAL=$IMAGE_ID linux/amd64" "ACTUAL=other $PLATFORM" "DOCKER_STATUS=2" \
      "TIMEOUT_MINUTES=0" "TIMEOUT_MINUTES=5 --exit-code 0" "IMAGE_ID=localhost/app:latest" \
      "IMAGE_ID=sha256:abc" "PLATFORM=linux/arm/v7"; do
    run env "$invalid" bash -e -o pipefail step
    [ "$status" -ne 0 ]
    [ ! -e arguments ] && [ ! -s "$GITHUB_OUTPUT" ]
  done
}

@test "findings, timeout and scanner errors keep the local ID unavailable to the lab" {
  local code
  for code in 1 124 2; do
    run env SCAN_STATUS="$code" bash -e -o pipefail step
    [ "$status" = "$code" ]
    [ ! -s "$GITHUB_OUTPUT" ]
    [ "$(<trivy-image.log)" = 'scanner output' ]
  done
}
