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

# ----- tag_name: exakter Name, Versionsvergleich ohne fuehrendes v -----

@test "verify: tag_name with and without a leading v compare against the same wheel version" {
  wheel strassenfuchs_generator_sdk-1.0.0-py3-none-any.whl
  for t in v1.0.0 1.0.0; do
    : > "$GITHUB_OUTPUT"
    TAG="$t" run bash "$TMP/verify.sh"
    [ "$status" -eq 0 ]
    grep -qx 'wheel_version=1.0.0' "$GITHUB_OUTPUT"
  done
}

# ----- Upload-Job mit gh-Stub: release_missing, upload_failed, Re-Run -----
# Der Stub bildet ein Release mit Assets nach (Zustand in $GHS): `release view`,
# `release upload` (ohne --clobber ein Fehler bei vorhandenem Namen) und
# `api repos/<r>/releases/tags/<tag> --jq <expr>` mit dem Feld `digest`.

gh_setup() {
  GHS="$TMP/gh"; mkdir -p "$GHS" "$TMP/bin"
  export GHS PATH="$TMP/bin:$PATH" GH_TOKEN=x REPO=serverkraken/r
  cat > "$TMP/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >> "$GHS/calls"
case "$1 $2" in
  "release view")
    [[ -f "$GHS/release_tag" && "$3" == "$(cat "$GHS/release_tag")" ]] || { echo "release not found" >&2; exit 1; }
    echo "$3" ;;
  "release upload")
    [[ -z "${GH_FAIL_UPLOAD:-}" ]] || { echo "boom" >&2; exit 1; }
    [[ "$3" == "$(cat "$GHS/release_tag")" ]] || exit 1
    name="$(basename "$4")"
    if jq -e --arg n "$name" 'any(.[]; .name == $n)' "$GHS/assets.json" >/dev/null; then echo "asset exists" >&2; exit 1; fi
    sha="$(sha256sum "$4" | cut -d' ' -f1)"
    d="sha256:$sha"; [[ -z "${GH_NO_DIGEST:-}" ]] || d=""
    jq --arg n "$name" --arg d "$d" '. + [{name:$n, digest:(if $d=="" then null else $d end)}]' "$GHS/assets.json" > "$GHS/a.new" && mv "$GHS/a.new" "$GHS/assets.json" ;;
  "api repos/serverkraken/r/releases/tags/"*)
    [[ "${2##*/}" == "$(cat "$GHS/release_tag")" ]] || exit 1
    [[ "$3" == "--jq" ]] && jq -c "{assets: $(cat "$GHS/assets.json")} | $4" <<<'{}' ;;
  *) echo "unexpected gh call: $*" >&2; exit 2 ;;
esac
STUB
  chmod +x "$TMP/bin/gh"
  echo '[]' > "$GHS/assets.json"
  extract_step "Check release exists" > "$TMP/release.sh"
  extract_step "Upload wheel to release" > "$TMP/upload.sh"
  mkdir -p "$IN"
  printf 'wheel-bytes' > "$IN/p_q-1.2.3-py3-none-any.whl"
  export WANT_NAME=p_q-1.2.3-py3-none-any.whl
  WANT_SHA="$(sha256sum "$IN/$WANT_NAME" | cut -d' ' -f1)"; export WANT_SHA
  export TAG=v1.2.3
}

@test "upload: the steps could be extracted at all" {
  gh_setup
  [ "$(wc -l < "$TMP/release.sh")" -gt 5 ]
  [ "$(wc -l < "$TMP/upload.sh")" -gt 25 ]
}

@test "upload: no release with that exact name is release_missing" {
  gh_setup
  echo v1.2.3 > "$GHS/release_tag"
  TAG=1.2.3 run bash "$TMP/release.sh"     # kein Raten: `1.2.3` findet `v1.2.3` nicht
  [ "$status" -ne 0 ]
  [ "$(reason)" = "release_missing" ]
  : > "$GITHUB_OUTPUT"
  run bash "$TMP/release.sh"
  [ "$status" -eq 0 ]
}

@test "upload: a successful upload uses the tag verbatim and reads back the asset" {
  gh_setup
  echo v1.2.3 > "$GHS/release_tag"
  run bash "$TMP/upload.sh"
  [ "$status" -eq 0 ]
  grep -qx 'uploaded=true' "$GITHUB_OUTPUT"
  ! grep -q already_present "$GITHUB_OUTPUT"
  grep -q "^gh release upload v1.2.3 " "$GHS/calls"
  ! grep -q -- '--clobber' "$GHS/calls"
}

@test "upload: a failing gh release upload is upload_failed" {
  gh_setup
  echo v1.2.3 > "$GHS/release_tag"
  GH_FAIL_UPLOAD=1 run bash "$TMP/upload.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "upload_failed" ]
  ! grep -q uploaded "$GITHUB_OUTPUT"
}

@test "upload: re-run with the same asset (same sha256) is a green no-op and uploads nothing" {
  gh_setup
  echo v1.2.3 > "$GHS/release_tag"
  jq -n --arg d "sha256:$WANT_SHA" --arg n "$WANT_NAME" '[{name:$n,digest:$d}]' > "$GHS/assets.json"
  run bash "$TMP/upload.sh"
  [ "$status" -eq 0 ]
  grep -qx 'already_present=true' "$GITHUB_OUTPUT"
  grep -qx 'uploaded=true' "$GITHUB_OUTPUT"
  ! grep -q "release upload" "$GHS/calls"
}

@test "upload: an asset of the same name with another digest is upload_failed and is not replaced" {
  gh_setup
  echo v1.2.3 > "$GHS/release_tag"
  jq -n --arg n "$WANT_NAME" '[{name:$n,digest:"sha256:0000"}]' > "$GHS/assets.json"
  run bash "$TMP/upload.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "upload_failed" ]
  ! grep -q "release upload" "$GHS/calls"
}

@test "upload: an asset of the same name without a digest is upload_failed, not assumed identical" {
  gh_setup
  echo v1.2.3 > "$GHS/release_tag"
  jq -n --arg n "$WANT_NAME" '[{name:$n}]' > "$GHS/assets.json"
  run bash "$TMP/upload.sh"
  [ "$status" -ne 0 ]
  [ "$(reason)" = "upload_failed" ]
}
