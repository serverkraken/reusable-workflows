#!/usr/bin/env bats

setup() {
  export TOOL="$BATS_TEST_DIRNAME/../../actions/arc-tools"
  export PATH="$BATS_TEST_TMPDIR:$PATH" RUNNER_TEMP="$BATS_TEST_TMPDIR"
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/report" GITHUB_OUTPUT="$BATS_TEST_TMPDIR/outputs"
  export ACTIONS_ID_TOKEN_REQUEST_URL=https://test.actions.githubusercontent.com/oidc
  export ACTIONS_ID_TOKEN_REQUEST_TOKEN=mock-request
  export GITHUB_REF=refs/heads/main GITHUB_REF_PROTECTED=true GITHUB_EVENT_NAME=push
  export GITHUB_REPOSITORY=serverkraken/actions-runner-image GITHUB_REPOSITORY_ID=1244582394 GITHUB_REPOSITORY_OWNER_ID=145558702
  export GITHUB_WORKFLOW_REF="$GITHUB_REPOSITORY/.github/workflows/validate.yml@$GITHUB_REF"
  export RUNNER_NAME=sk-ci-low-w4-runner-abc RUNNER_OS=Linux RUNNER_ARCH=X64
  export TRACE="$BATS_TEST_TMPDIR/requests"
  export SHA
  SHA=$(printf sample | sha256sum | cut -d ' ' -f1)
  cat > "$BATS_TEST_TMPDIR/curl" <<'MOCK'
#!/usr/bin/env bash
set -eu
args="$*"
while (($#)); do
  case "$1" in
    --output|-o) shift; output=$1 ;;
    --upload-file) shift; payload=$1 ;;
  esac
  shift
done
case "$args" in
  *mock-request*|*mock.token*|*http://*) exit 12 ;;
  *test.actions.githubusercontent.com*)
    [[ "$args" == *"audience=urn:serverkraken:ci-artifacts:tools:v1:"*":amd64:$SHA"* ]]
    [[ "$(cat)" == "Authorization: bearer mock-request" ]]
    echo oidc >> "$TRACE"
    echo '{"value":"mock.token"}' ;;
  *ci-transfer.study.en75.mybackbone.cc*)
    [[ "$args" != *"--location"* && "$args" == *"transfer/v1/tools/amd64/$SHA"* ]]
    [[ "$(cat)" == "Authorization: Bearer mock.token" ]]
    if [[ -n "${payload:-}" ]]; then
      [[ "$(cat "$payload")" == sample ]]
      echo put >> "$TRACE"
      printf '%s' "${PUT_CODE:-200}"
    else
      echo get >> "$TRACE"
      if [[ "${GET_CODE:-200}" == 404 ]] && ! grep -q put "$TRACE"; then
        printf '%s' "${PROBLEM:-}" > "$output"
        printf 404
      else
        printf '%s' "${PAYLOAD:-sample}" > "$output"
        if grep -q put "$TRACE"; then printf 200; else printf '%s' "${GET_CODE:-200}"; fi
      fi
    fi ;;
  *github.com/owner/tool/releases/download/*)
    [[ "$args" != *"-H"* ]]
    echo origin >> "$TRACE"
    printf '%s' "${UPSTREAM:-sample}" > "$output" ;;
  *) exit 13 ;;
esac
MOCK
  chmod +x "$BATS_TEST_TMPDIR/curl"
}

fetch() {
  bash "$TOOL/fetch.sh" "$RUNNER_TEMP" demo v1 "$SHA" https://github.com/owner/tool/releases/download/v1/tool
}

@test "warm restore needs only one fresh assertion, no public download" {
  fetch
  [ "$(cat "$RUNNER_TEMP/demo")" = sample ]
  [ "$(cat "$TRACE")" = $'oidc\nget' ]
  grep -q 'hit' "$GITHUB_STEP_SUMMARY"
  ! grep -q mock "$GITHUB_STEP_SUMMARY"
}

@test "only a typed miss may populate the immutable cache" {
  export GET_CODE=404 PROBLEM='{"status":404,"reason":"not_found"}'
  fetch
  [ "$(cat "$TRACE")" = $'oidc\nget\norigin\noidc\nput' ]
  grep -q 'miss' "$GITHUB_STEP_SUMMARY"
}

@test "racing writers verify the winner with a fresh grant" {
  export GET_CODE=404 PROBLEM='{"status":404,"reason":"not_found"}' PUT_CODE=409 PAYLOAD=tampered
  run fetch
  [ "$status" -ne 0 ]
  [ "$(cat "$TRACE")" = $'oidc\nget\norigin\noidc\nput\noidc\nget' ]
  [ ! -e "$RUNNER_TEMP/demo" ]
}

@test "refuse wrong bytes from cache and from source" {
  export PAYLOAD=tampered
  run fetch
  [ "$status" -ne 0 ]
  ! grep -q origin "$TRACE"
  export GET_CODE=404 PROBLEM='{"status":404,"reason":"not_found"}' UPSTREAM=tampered
  run fetch
  [ "$status" -ne 0 ]
  ! grep -q put "$TRACE"
  [ ! -e "$RUNNER_TEMP/demo" ]
}

@test "denial, unavailable cache and unrelated 404 never fall back" {
  for code in 403 503 404 302; do
    run env GET_CODE="$code" bash "$TOOL/fetch.sh" "$RUNNER_TEMP" demo v1 "$SHA" https://github.com/owner/tool/releases/download/v1/tool
    [ "$status" -ne 0 ]
  done
  ! grep -q origin "$TRACE"
  [ ! -e "$RUNNER_TEMP/demo" ]
}

@test "reject unauthorized workflows and runner pools before exchange" {
  for field in GITHUB_REPOSITORY_ID=123 RUNNER_NAME=old GITHUB_EVENT_NAME=pull_request GITHUB_REF_PROTECTED=false GITHUB_WORKFLOW_REF=other RUNNER_ARCH=ARM64; do
    run env "$field" bash "$TOOL/setup.sh"
    [ "$status" -ne 0 ]
  done
  [ ! -e "$TRACE" ]
}

@test "ARC tool lock covers all pinned validation dependencies at their declared versions" {
  while read -r source repo name version sha url; do
    [[ "$sha" =~ ^[a-f0-9]{64}$ ]]
    case "$source" in
      github-releases) [[ "$url" == "https://github.com/$repo/releases/download/$version/"* ]] ;;
      pypi) [[ "$url" == "https://files.pythonhosted.org/packages/"*"/$name-$version-"*.whl ]] ;;
      *) return 1 ;;
    esac
  done < "$TOOL/tools.lock"
  [ "$(cut -d' ' -f3 "$TOOL/tools.lock" | LC_ALL=C sort | paste -sd, -)" = actionlint,hadolint,pathspec,python,pyyaml,uv,yamllint ]
}
