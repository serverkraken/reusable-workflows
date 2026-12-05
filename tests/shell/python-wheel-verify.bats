#!/usr/bin/env bats
# Tests fuer die Pruefschritte von .github/workflows/python-wheel.yml
# ("Validate inputs", "Verify wheel" und "Verify downloaded wheel").
#
# Die Logik liegt inline im Atom (es checkt das ADOPTER-Repo aus, ein
# Katalog-Skript waere dort nicht erreichbar). Dieser Test zieht die run-Koerper
# mit awk aus dem YAML und fuehrt sie gegen vorbereitete Wheel-Verzeichnisse
# aus. failure-paths-nightly.yml laeuft nur nachts; das hier ist die
# PR-Zeit-Abdeckung der Fehlerpfade.

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  WORKFLOW="$REPO_ROOT/.github/workflows/python-wheel.yml"
  TMP="$(mktemp -d)"
  export RUNNER_TEMP="$TMP/runner"
  DIST="$RUNNER_TEMP/python-wheel/dist"
  IN="$RUNNER_TEMP/python-wheel/in"
  mkdir -p "$DIST" "$IN"
  export GITHUB_OUTPUT="$TMP/out"
  : > "$GITHUB_OUTPUT"
  extract_step "Validate inputs" > "$TMP/validate.sh"
  extract_step "Verify wheel" > "$TMP/verify.sh"
  extract_step "Verify downloaded wheel" > "$TMP/fetch.sh"
  export TAG=v1.2.3 WORKDIR=.
  cd "$TMP"
}

teardown() {
  cd /
  rm -rf "$TMP"
}

extract_step() {
  awk -v name="$1" '
    $0 == "      - name: " name { instep = 1; next }
    instep && /^      - / { exit }
    instep && /^        run: \|$/ { inrun = 1; next }
    inrun {
      if ($0 !~ /^          / && $0 !~ /^[[:space:]]*$/) { exit }
      sub(/^          /, "")
      print
    }
  ' "$WORKFLOW"
}

reason() { sed -n 's/^failure_reason=//p' "$GITHUB_OUTPUT"; }
wheel() { : > "$DIST/$1"; }

@test "the steps could be extracted at all" {
  [ "$(wc -l < "$TMP/validate.sh")" -gt 10 ]
  [ "$(wc -l < "$TMP/verify.sh")" -gt 15 ]
  [ "$(wc -l < "$TMP/fetch.sh")" -gt 10 ]
  grep -q version_mismatch "$TMP/verify.sh"
  grep -q artifact_mismatch "$TMP/fetch.sh"
}

@test "validate: stable tags with and without v, and an empty tag, pass" {
  for t in v1.0.0 1.0.0 v10.20.30 ''; do
    TAG="$t" run bash "$TMP/validate.sh"
    [ "$status" -eq 0 ]
  done
}

@test "validate: prerelease, partial and hostile tags are invalid_input" {
  for t in v1.0.0-rc.1 v1.0 latest 'v1.0.0;id' '1.0.0 ' v01.0.0; do
    : > "$GITHUB_OUTPUT"
    TAG="$t" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "invalid_input" ]
  done
}

@test "validate: absolute and escaping working directories are rejected" {
  for w in '' /etc ../x a/../../b 'a b'; do
    : > "$GITHUB_OUTPUT"
    WORKDIR="$w" run bash "$TMP/validate.sh"
    [ "$status" -ne 0 ]
    [ "$(reason)" = "invalid_working_directory" ]
  done
}

@test "validate: the artifact name is derived from the working directory" {
  WORKDIR=sdk/python run bash "$TMP/validate.sh"
  [ "$status" -eq 0 ]
  grep -qx 'artifact=python-wheel-sdk_python' "$GITHUB_OUTPUT"
}

@test "verify: one wheel whose version matches the tag passes and is described" {
  wheel strassenfuchs_generator_sdk-1.2.3-py3-none-any.whl
  run bash "$TMP/verify.sh"
  [ "$status" -eq 0 ]
  grep -qx 'wheel_name=strassenfuchs_generator_sdk-1.2.3-py3-none-any.whl' "$GITHUB_OUTPUT"
  grep -qx 'wheel_version=1.2.3' "$GITHUB_OUTPUT"
  grep -Eq '^wheel_sha256=[0-9a-f]{64}$' "$GITHUB_OUTPUT"
}

@test "verify: a wheel of another version than the tag is version_mismatch" {
  wheel strassenfuchs_generator_sdk-1.2.2-py3-none-any.whl
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "version_mismatch" ]
}

@test "verify: a tag version that only shares a prefix with the wheel version is version_mismatch" {
  wheel strassenfuchs_generator_sdk-1.2.30-py3-none-any.whl
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "version_mismatch" ]
}

@test "verify: without a tag the version is not compared" {
  wheel strassenfuchs_generator_sdk-9.9.9-py3-none-any.whl
  TAG='' run bash "$TMP/verify.sh"
  [ "$status" -eq 0 ]
}

@test "verify: no wheel, two wheels and a non-wheel file are wheel_invalid" {
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "wheel_invalid" ]
  : > "$GITHUB_OUTPUT"
  wheel a_b-1.2.3-py3-none-any.whl
  wheel c_d-1.2.3-py3-none-any.whl
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "wheel_invalid" ]
  : > "$GITHUB_OUTPUT"
  rm "$DIST"/*
  : > "$DIST/a_b-1.2.3.tar.gz"
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "wheel_invalid" ]
}

@test "verify: a file name that does not follow PEP 427 is wheel_invalid" {
  wheel 'a b-1.2.3-py3-none-any.whl'
  run bash "$TMP/verify.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "wheel_invalid" ]
}

@test "fetch: the artifact must be the wheel the build job described" {
  printf 'wheel-bytes' > "$IN/p_q-1.2.3-py3-none-any.whl"
  sha="$(sha256sum "$IN/p_q-1.2.3-py3-none-any.whl" | cut -d' ' -f1)"
  WANT_NAME=p_q-1.2.3-py3-none-any.whl WANT_SHA="$sha" run bash "$TMP/fetch.sh"
  [ "$status" -eq 0 ]
}

@test "fetch: another name, another content or an extra file is artifact_mismatch" {
  printf 'wheel-bytes' > "$IN/p_q-1.2.3-py3-none-any.whl"
  sha="$(sha256sum "$IN/p_q-1.2.3-py3-none-any.whl" | cut -d' ' -f1)"
  WANT_NAME=other-1.2.3-py3-none-any.whl WANT_SHA="$sha" run bash "$TMP/fetch.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "artifact_mismatch" ]
  : > "$GITHUB_OUTPUT"
  WANT_NAME=p_q-1.2.3-py3-none-any.whl WANT_SHA=0000 run bash "$TMP/fetch.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "artifact_mismatch" ]
  : > "$GITHUB_OUTPUT"
  : > "$IN/extra.whl"
  WANT_NAME=p_q-1.2.3-py3-none-any.whl WANT_SHA="$sha" run bash "$TMP/fetch.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "artifact_mismatch" ]
}
