#!/usr/bin/env bats
#
# Vorlage workflows.package (package.yml.tmpl, release-please-config): was der
# Aufrufer an Tag, Rechten, Secrets und extra-files wirklich ausgibt. Die Go-Tests
# in internal/app/render pruefen Tag-Regeln, Lock und cleanup mit einem
# gefaelschten Executor; hier laeuft das ECHTE gomplate. In der CI (validate.yml)
# ist es installiert; fehlt es dort, schlaegt der Test fehl statt zu skippen.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  FIX="$REPO_ROOT/tests/fixtures/onboard/arena-package"
  WORK="$(mktemp -d)"
  need_tools
}

teardown() {
  rm -rf "$WORK"
}

need_tools() {
  local tool
  for tool in go gomplate jq; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      if [[ -n "${CI:-}" ]]; then
        echo "$tool fehlt in der CI: die Vorlagen-Tests duerfen nicht still entfallen" >&2
        return 1
      fi
      skip "$tool nicht installiert"
    fi
  done
}

sk_bin() {
  local bin="${BATS_RUN_TMPDIR:-$WORK}/sk-workflows-package"
  if [[ ! -x "$bin" ]]; then
    (cd "$REPO_ROOT" && go build -o "$bin" ./cmd/sk-workflows) >&2 || return 1
  fi
  printf '%s' "$bin"
}

# repo_with <signing> [extra workflows.package lines...]: Kopie der Fixture mit
# neuem Manifest unter $WORK/repo.
repo_with() {
  local signing="$1"; shift
  mkdir -p "$WORK/repo"
  cp -R "$FIX/." "$WORK/repo/"
  rm -rf "$WORK/repo/expected"
  {
    printf 'schema: 1\nworkflows:\n  package:\n    game: pakettest\n    signing: %s\n' "$signing"
    local line
    for line in "$@"; do printf '    %s\n' "$line"; done
    printf '    images:\n      game:\n        dockerfile: images/game/Containerfile\n        context: images/game\n'
    printf '      adapter:\n        dockerfile: images/adapter/Containerfile\n        context: .\n'
  } > "$WORK/repo/.github/onboard.yml"
}

# preview <pin> <rendered_against>: rendert $WORK/repo nach $WORK/out.
preview() {
  "$(sk_bin)" preview -catalog-path "$REPO_ROOT" -repo-path "$WORK/repo" \
    -pin-version "$1" -rendered-against "$2" -out "$WORK/out"
}

@test "package caller: keyless grants id-token, inherits secrets, pins the full tag" {
  repo_with keyless
  preview v5 v5.0.0
  f="$WORK/out/.github/workflows/package.yml"
  grep -q 'uses: serverkraken/reusable-workflows/.github/workflows/package.yml@v5.0.0$' "$f"
  grep -q '^      id-token: write$' "$f"
  grep -q '^    secrets: inherit$' "$f"
  grep -q "tags: \['v\*.\*.\*'\]" "$f"
  grep -q 'cancel-in-progress: false' "$f"
  run grep -q 'sops_age_key' "$f"
  [ "$status" -ne 0 ]
  run grep -q 'key_file' "$f"
  [ "$status" -ne 0 ]
  run grep -q 'platforms:' "$f"
  [ "$status" -ne 0 ]
}

@test "package caller: key signing grants NO id-token and lists only the three secrets" {
  repo_with key 'key_file: .cosign/cosign.key.sops' 'platforms: linux/amd64' 'adapter_build_secret_repos: arena'
  preview v5 v5.0.0
  f="$WORK/out/.github/workflows/package.yml"
  run grep -q 'id-token' "$f"
  [ "$status" -ne 0 ]
  run grep -q 'secrets: inherit' "$f"
  [ "$status" -ne 0 ]
  grep -q '^      contents: read$' "$f"
  grep -q '^      packages: write$' "$f"
  grep -q '^      pull-requests: write$' "$f"
  grep -q 'key_file: ".cosign/cosign.key.sops"' "$f"
  grep -q 'platforms: "linux/amd64"' "$f"
  grep -q 'adapter_build_secret_repos: "arena"' "$f"
  grep -q 'release_please_app_client_id: ${{ secrets.RELEASE_PLEASE_APP_CLIENT_ID }}' "$f"
  grep -q 'release_please_app_private_key: ${{ secrets.RELEASE_PLEASE_APP_PRIVATE_KEY }}' "$f"
  grep -q 'sops_age_key: ${{ secrets.SOPS_AGE_KEY }}' "$f"
}

@test "package caller: a rendered_against that is not a full tag fails before writing" {
  repo_with keyless
  run preview v5 v5
  [ "$status" -ne 0 ]
  [[ "$output" == *"rendered_against"* ]]
  [ ! -f "$WORK/out/.github/workflows/package.yml" ]
}

@test "package caller: quotes manifest values that would read as another YAML type" {
  repo_with keyless
  sed -i.bak 's/game: pakettest/game: "true"/' "$WORK/repo/.github/onboard.yml"
  preview v5 v5.0.0
  grep -q '^      game: "true"$' "$WORK/out/.github/workflows/package.yml"
}

@test "release-please: the package manifest is a generic extra file" {
  repo_with keyless 'manifest: package.yaml'
  preview v5 v5.0.0
  run jq -c '.packages["."]["extra-files"]' "$WORK/out/release-please-config.json"
  [ "$status" -eq 0 ]
  [ "$output" = '[{"type":"generic","path":"package.yaml"}]' ]
  run jq -r '.packages["."]["release-type"]' "$WORK/out/release-please-config.json"
  [ "$output" = "simple" ]
}

@test "package-only repo renders no cleanup workflow and locks none" {
  repo_with keyless
  preview v5 v5.0.0
  [ ! -f "$WORK/out/.github/workflows/cleanup.yml" ]
  run jq -r '.files | keys[]' "$WORK/out/.github/onboard.lock.json"
  [[ "$output" != *"cleanup.yml"* ]]
  [[ "$output" == *"package.yml"* ]]
}
