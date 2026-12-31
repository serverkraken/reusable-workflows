#!/usr/bin/env bats

setup() {
  export ROOT="$BATS_TEST_DIRNAME/../.."
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/temp with spaces" GITHUB_PATH="$BATS_TEST_TMPDIR/path"
  mkdir -p "$RUNNER_TEMP"
  cd "$BATS_TEST_TMPDIR"
  printf '#!/usr/bin/env bash\necho verified\n' > binary
}

@test "isolated installs shadow a stale executable and never share destinations" {
  printf '#!/usr/bin/env bash\nexit 12\n' > tool
  chmod +x tool
  export PATH="$PWD:$PATH"
  first=$(bash "$ROOT/scripts/install-job-tool.sh" binary tool)
  second=$(bash "$ROOT/scripts/install-job-tool.sh" binary tool)
  [[ "$first" == "$RUNNER_TEMP"/* && "$second" != "$first" ]]
  [[ "$(cat "$GITHUB_PATH")" == "$(printf '%s\n%s' "$first" "$second")" ]]
  [ "$(PATH="$first:$PATH" tool)" = verified ]
  [ "$("$second/tool")" = verified ]
  run tool
  [ "$status" -eq 12 ]
}

@test "failed, linked or invalid installations never publish a path" {
  ln -s binary linked
  for source in missing linked; do
    run bash "$ROOT/scripts/install-job-tool.sh" "$source" safe
    [ "$status" -ne 0 ]
  done
  for name in ../tool /tmp/not-a-tool $'unsafe\nsecond'; do
    run bash "$ROOT/scripts/install-job-tool.sh" binary "$name"
    [ "$status" -ne 0 ]
  done
  run env RUNNER_TEMP="$RUNNER_TEMP:extra" bash "$ROOT/scripts/install-job-tool.sh" binary safe
  [ "$status" -ne 0 ]
  [ ! -e "$GITHUB_PATH" ]
}
