#!/usr/bin/env bats

load 'lib/assertions'
# Unit tests for scripts/osm-extract-publish.sh. `docker` (oras) und `gh` sind
# Stubs. Der docker-Stub liest stdin in $STDINLOG: so ist belegt, dass das Token
# dort ankommt und nirgends sonst.

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"
  mkdir -p "$BINDIR"
  ARGLOG="$TESTDIR/arglog"; : > "$ARGLOG"
  STDINLOG="$TESTDIR/stdinlog"; : > "$STDINLOG"

  cat > "$BINDIR/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
cat >> "$STDINLOG"
case "$*" in
  *" push "*)
    exit "${PUSH_EXIT:-0}" ;;
  *" resolve "*)
    printf '%s\n' "${RESOLVE_OUT-sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb}" ;;
  *) echo "docker stub: unexpected args: $*" >&2; exit 99 ;;
esac
EOF
  cat > "$BINDIR/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$ARGLOG"
case "$*" in
  *"/packages/container/"*)
    [[ "${GH_PKG_EXIT:-0}" -eq 0 ]] || exit "$GH_PKG_EXIT"
    printf '%s\n' "${PKG_VIS-private}" ;;
  "api repos/"*)
    [[ "${GH_REPO_EXIT:-0}" -eq 0 ]] || exit "$GH_REPO_EXIT"
    printf '%s\n' "${REPO_PRIVATE-true}" ;;
  *) echo "gh stub: unexpected args: $*" >&2; exit 99 ;;
esac
EOF
  chmod +x "$BINDIR/docker" "$BINDIR/gh"
  export PATH="$BINDIR:$PATH" ARGLOG STDINLOG

  export WORK_DIR="$TESTDIR/work"
  mkdir -p "$WORK_DIR/art"
  : > "$WORK_DIR/art/ausschnitt.osm.pbf"
  export GITHUB_OUTPUT="$TESTDIR/out"; : > "$GITHUB_OUTPUT"
  export IMAGE='ghcr.io/serverkraken/gen/osm-kerpen-sindorf'
  export TAG='260101'
  export ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0@sha256:5fabb4e523de1781443c227fca62782a51aeacd044413c07f54dc64935d7f013'
  export REGISTRY_USER='octocat'
  export REGISTRY_TOKEN='tok-0123456789'
  export SOURCE_LABEL='https://download.geofabrik.de/europe/germany/nordrhein-westfalen-260101.osm.pbf'
  export SOURCE_SHA256='0b3590ce6a6339d6ee1e3ef3030829771fc965c76049d6a9f31c5ca74a715696'
  export DATA_TIMESTAMP='2026-01-01T21:21:30Z'
  export BBOX='6.6610,50.9059,6.6896,50.9240'
  export REPO='serverkraken/strassenfuchs-map-station-generator'
  export GH_TOKEN='gh-token-value'
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/osm-extract-publish.sh"
  DIGEST_B="sha256:$(printf 'b%.0s' {1..64})"
}
teardown() { rm -rf "$TESTDIR"; }

@test "native ORAS pushes from the artifact directory and resolves the tag without Docker" {
  export ORAS_IMAGE='' ORAS_BIN="$BINDIR/oras"
  cat > "$ORAS_BIN" <<'STUB'
#!/bin/sh
set -eu
[ -f ausschnitt.osm.pbf ]
[ "$(cat)" = tok-0123456789 ]
[ -z "${REGISTRY_TOKEN:-}${GH_TOKEN:-}" ]
case "$1" in
  push) echo "$*" > ../pushed ;;
  resolve) [ -s ../pushed ] && printf 'sha256:%064d\n' 1 ;;
  *) exit 99 ;;
esac
STUB
  chmod +x "$ORAS_BIN"
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qF "$IMAGE:$TAG" "$WORK_DIR/pushed"
  refute_grep -q 'docker' "$ARGLOG"
}

@test "pushes one layer with media and artifact type" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q -- "ausschnitt.osm.pbf:application/vnd.serverkraken.osm-extract.pbf" "$ARGLOG"
  grep -q -- "--artifact-type application/vnd.serverkraken.osm-extract.v1" "$ARGLOG"
  # genau ein Datei:Medientyp-Argument
  [ "$(grep ' push ' "$ARGLOG" | grep -o '[a-z.]*\.pbf:application/[a-z0-9.+-]*' | wc -l | tr -d ' ')" -eq 1 ]
  grep -q -- "ghcr.io/serverkraken/gen/osm-kerpen-sindorf:260101" "$ARGLOG"
}

@test "oras runs without a leading oras, as the calling user" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q -- "docker run --rm -i --user $(id -u):$(id -g) -v $WORK_DIR/art:/workspace -w /workspace $ORAS_IMAGE push " "$ARGLOG"
  grep -q -- "$ORAS_IMAGE resolve " "$ARGLOG"
  refute_grep -q -- "$ORAS_IMAGE oras " "$ARGLOG"
}

@test "sets every annotation" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qF -- "--annotation org.opencontainers.image.created=2026-01-01T21:21:30Z" "$ARGLOG"
  grep -qF -- "--annotation org.opencontainers.image.source=https://github.com/serverkraken/strassenfuchs-map-station-generator" "$ARGLOG"
  grep -qF -- "--annotation org.opencontainers.image.licenses=ODbL-1.0" "$ARGLOG"
  grep -qF -- "--annotation org.opencontainers.image.description=OpenStreetMap extract, © OpenStreetMap contributors" "$ARGLOG"
  grep -qF -- "--annotation de.serverkraken.osm-extract.source.url=$SOURCE_LABEL" "$ARGLOG"
  grep -qF -- "--annotation de.serverkraken.osm-extract.source.sha256=$SOURCE_SHA256" "$ARGLOG"
  grep -qF -- "--annotation de.serverkraken.osm-extract.source.date=260101" "$ARGLOG"
  grep -qF -- "--annotation de.serverkraken.osm-extract.data.timestamp=2026-01-01T21:21:30Z" "$ARGLOG"
  grep -qF -- "--annotation de.serverkraken.osm-extract.bbox=$BBOX" "$ARGLOG"
  [ "$(grep ' push ' "$ARGLOG" | grep -o -- '--annotation ' | wc -l | tr -d ' ')" -eq 9 ]
}

@test "carries no run-specific annotation" {
  GITHUB_RUN_ID=4711 GITHUB_SHA=abc123 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  refute_grep -q -e 4711 -e abc123 "$ARGLOG"
}

@test "reports the resolved digest" {
  RESOLVE_OUT="$DIGEST_B" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qx "digest=$DIGEST_B" "$GITHUB_OUTPUT"
}

@test "rejects a malformed digest" {
  RESOLVE_OUT='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"registry returned no digest"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "a failed push fails the script" {
  PUSH_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  refute_grep -q ' resolve ' "$ARGLOG"
  refute_grep -q '^digest=' "$GITHUB_OUTPUT"
}

@test "fails when the package is not private in a private repository" {
  REPO_PRIVATE=true PKG_VIS=public run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"package gen/osm-kerpen-sindorf is public, expected private"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "public repository allows a public package" {
  REPO_PRIVATE=false PKG_VIS=public run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::notice::package inherits public visibility"* ]]
  grep -q '^digest=' "$GITHUB_OUTPUT"
  refute_grep -q '/packages/container/' "$ARGLOG"
}

@test "fails when the repository visibility cannot be read" {
  GH_REPO_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not read repository visibility"* ]]
}

@test "fails when the package visibility cannot be read" {
  GH_PKG_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not read package visibility"* ]]
}

@test "url-encodes a nested package name" {
  IMAGE=ghcr.io/serverkraken/gen/osm-x run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q -- "/orgs/serverkraken/packages/container/gen%2Fosm-x" "$ARGLOG"
}

@test "token never appears in arguments or output, only on stdin" {
  REGISTRY_TOKEN=s3cr3t-token-value run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  refute_grep -q s3cr3t-token-value "$ARGLOG"
  [[ "$output" != *"s3cr3t-token-value"* ]]
  grep -q -- "--password-stdin" "$ARGLOG"
  grep -q s3cr3t-token-value "$STDINLOG"
  refute_grep -q -e s3cr3t-token-value -e gh-token-value "$GITHUB_OUTPUT"
}

@test "both registry calls log in with the user and the stdin token" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c -- "--username octocat --password-stdin" "$ARGLOG")" -eq 2 ]
}

@test "an unreadable repository visibility aborts instead of passing" {
  for v in null '' maybe; do
    REPO_PRIVATE="$v" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"could not read repository visibility"* ]]
    [ ! -s "$GITHUB_OUTPUT" ]
  done
}
