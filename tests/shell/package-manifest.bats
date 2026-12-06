#!/usr/bin/env bats

# Unit-Tests für scripts/package-manifest.sh. `docker` (yq) ist ein Stub: er gibt
# die JSON-Fassung aus, die $YQ_JSON nennt. So braucht der Test kein yq, und
# die CI hat keins. Die JSON-Fälle liegen unter fixtures/package-manifest/.

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"
  mkdir -p "$BINDIR"
  ARGLOG="$TESTDIR/arglog"; : > "$ARGLOG"

  cat > "$BINDIR/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
cat "$YQ_JSON"
EOF
  chmod +x "$BINDIR/docker"
  export PATH="$BINDIR:$PATH" ARGLOG

  FIXTURES="$BATS_TEST_DIRNAME/fixtures/package-manifest"
  MANIFEST="$BATS_TEST_DIRNAME/../fixtures/arena-package/package.keyless.yaml"
  export MANIFEST

  export PACKAGE_API=1
  export TAG='v0.0.1'
  export GAME='katalogtest'
  export PREFIX='ghcr.io/serverkraken/reusable-workflows/test-package-keyless'
  export YQ_IMAGE='mikefarah/yq:4.0.0@sha256:0000000000000000000000000000000000000000000000000000000000000000'
  export YQ_JSON="$FIXTURES/valid.json"
  export GITHUB_OUTPUT="$TESTDIR/out"; : > "$GITHUB_OUTPUT"
  export GAME_DIGEST="sha256:$(printf 'a%.0s' {1..64})"
  export ADAPTER_DIGEST="sha256:$(printf 'b%.0s' {1..64})"
  export OUT="$TESTDIR/filled.yaml"

  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/package-manifest.sh"
}

teardown() {
  rm -rf "$TESTDIR"
}

@test "accepts the fixture for its tag" {
  run bash "$SCRIPT" check
  [ "$status" -eq 0 ]
  [[ "$(cat "$GITHUB_OUTPUT")" == *"version=0.0.1"* ]]
}

@test "refuses a version that is not the tag" {
  export TAG='v0.0.2'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "refuses another game" {
  export YQ_JSON="$FIXTURES/other-game.json"
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "refuses a moving tag" {
  export TAG='v4'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "refuses a prerelease tag" {
  export TAG='v0.0.1-rc1'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "refuses a foreign prefix" {
  export YQ_JSON="$FIXTURES/foreign-prefix.json"
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "refuses a third image" {
  export YQ_JSON="$FIXTURES/third-image.json"
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "refuses a wrong image name" {
  export YQ_JSON="$FIXTURES/wrong-image-name.json"
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
}

@test "fill pins both digests and leaves no placeholder" {
  run bash "$SCRIPT" fill
  [ "$status" -eq 0 ]
  local content
  content="$(cat "$OUT")"
  [[ "$content" != *"<GAME_DIGEST>"* ]]
  [[ "$content" != *"<ADAPTER_DIGEST>"* ]]
  [[ "$content" == *"game@${GAME_DIGEST}"* ]]
  [[ "$content" == *"adapter@${ADAPTER_DIGEST}"* ]]
}

@test "fill refuses a malformed digest" {
  export GAME_DIGEST='sha256:not-a-digest'
  run bash "$SCRIPT" fill
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::"* ]]
  [ ! -s "$OUT" ]
}

@test "refuses an unknown package API" {
  export PACKAGE_API=2
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"PACKAGE_API"* ]]
}
