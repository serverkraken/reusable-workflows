#!/usr/bin/env bats

setup() {
  local workflow="$BATS_TEST_DIRNAME/../../.github/workflows/crowdsec-test.yml"
  cd "$BATS_TEST_TMPDIR"
  yq -r '.jobs.test.if' "$workflow" > guard
  yq -r '.jobs.test.steps[] | select(.id == "run") | .run' "$workflow" > samples.sh
  export RUNNER_TEMP="$PWD" CONFIG_DIR=config SAMPLES_DIR=samples GITHUB_OUTPUT="$PWD/out"
  export LOG_TYPE=sample IMAGE=fixture PATH="$PWD:$PATH"
  mkdir config samples
  touch samples/check.log samples/check.expect
  cat > docker <<'SH'
#!/usr/bin/env bash
printf '%s' "${FIRED:-}" > "$RUNNER_TEMP/crowdsec-out/check.fired"
SH
  chmod +x docker
}

@test "CrowdSec checks the caller before assigning a runner" {
  condition="$(tr -s '[:space:]' ' ' < guard)"
  [[ "$condition" == "(github.event_name != 'pull_request' && github.event_name != 'pull_request_target') || github.event.pull_request.head.repo.full_name == github.repository " ]]
}

@test "CrowdSec reports missing and unexpected scenarios with the same locale as sort" {
  export REAL_COMM
  REAL_COMM="$(command -v comm)"
  cat > comm <<'SH'
#!/usr/bin/env bash
[[ "${LC_ALL:-}" == C ]] || exit 1
exec "$REAL_COMM" "$@"
SH
  chmod +x comm
  printf '  Common\r\n# note\nmissing\n' > samples/check.expect
  run env LC_ALL=POSIX FIRED=$'Common\nunexpected\n' bash samples.sh
  [ "$status" -ne 0 ]
  [[ "$output" == *"did not fire: [missing]; unexpected: [unexpected]"* ]]
  [[ "$(<out)" == *"failure_reason=sample_mismatch"* ]]
}

@test "CrowdSec distinguishes a valid empty expectation from a failed comparison" {
  run bash samples.sh
  [ "$status" -eq 0 ]
  [[ "$(<out)" == *"samples_failed=0"* ]]
  echo expected > samples/check.expect
  printf '#!/usr/bin/env bash\nexit 2\n' > sort
  chmod +x sort
  run bash samples.sh
  [ "$status" -ne 0 ]
  [[ "$(<out)" == *"failure_reason=crowdsec_failed"* ]]
}
