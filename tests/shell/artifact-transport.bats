#!/usr/bin/env bats

setup() {
  export RUNNER_TEMP="$BATS_TEST_TMPDIR"
  export GITHUB_WORKSPACE="$BATS_TEST_TMPDIR"
  export GITHUB_OUTPUT="$RUNNER_TEMP/output"
  export GITHUB_STEP_SUMMARY="$RUNNER_TEMP/summary"
  export GITHUB_RUN_ID=12345 GITHUB_RUN_ATTEMPT=2
  export BACKEND=github OBJECT=layers PLATFORM=amd64
  export FILE_PATH="$RUNNER_TEMP/result.bin"
  export TOOL="$BATS_TEST_DIRNAME/../../scripts/artifact-transfer.sh"
  printf sample > "$FILE_PATH"
  export EXPECTED
  EXPECTED=$(sha256sum < "$FILE_PATH" | cut -d ' ' -f1)
}

@test "GitHub uses the current attempt and immutable bytes without OIDC" {
  bash "$TOOL" upload
  [ "$(sed -n 's/^name=//p' "$GITHUB_OUTPUT")" = ci-12345-2-amd64-layers ]
  [ "$(sed -n 's/^sha256=//p' "$GITHUB_OUTPUT")" = "$EXPECTED" ]
  export STAGE
  STAGE=$(sed -n 's/^stage=//p' "$GITHUB_OUTPUT")
  export FILE_PATH="$RUNNER_TEMP/download"
  bash "$TOOL" finish
  [ "$(cat "$FILE_PATH")" = sample ]
  run bash "$TOOL" finish
  [ "$status" -ne 0 ]
}

@test "a different SHA never exposes downloaded bytes" {
  bash "$TOOL" upload
  export STAGE
  STAGE=$(sed -n 's/^stage=//p' "$GITHUB_OUTPUT")
  printf tampered > "$STAGE/payload"
  export FILE_PATH="$RUNNER_TEMP/download"
  run bash "$TOOL" finish
  [ "$status" -ne 0 ]
  [ ! -e "$FILE_PATH" ]
}

@test "refuse unsafe names, symlinks, unknown backends and unauthorized Study use" {
  for object in '../out' 'x/y' 'name with space' $'name\nkey=value'; do
    run env OBJECT="$object" bash "$TOOL" upload
    [ "$status" -ne 0 ]
  done
  ln -s "$FILE_PATH" "$RUNNER_TEMP/link"
  run env FILE_PATH="$RUNNER_TEMP/link" bash "$TOOL" upload
  [ "$status" -ne 0 ]
  run env BACKEND=external bash "$TOOL" upload
  [ "$status" -ne 0 ]
  run env BACKEND=study GITHUB_REPOSITORY=someone/else bash "$TOOL" upload
  [ "$status" -ne 0 ]
  [ ! -s "$GITHUB_OUTPUT" ]
}
