#!/usr/bin/env bats

setup() {
  export ROOT="$BATS_TEST_DIRNAME/../.."
  export RUNNER_TEMP="$BATS_TEST_TMPDIR/run"
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/outputs"
  export GITHUB_ACTION_PATH="$BATS_TEST_TMPDIR/actions/install-oras"
  mkdir -p "$RUNNER_TEMP" "$GITHUB_ACTION_PATH" "$BATS_TEST_TMPDIR"/{scripts,bin,usr/bin}
  cp "$ROOT"/scripts/verified-download.sh "$BATS_TEST_TMPDIR/scripts/"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  cd "$BATS_TEST_TMPDIR"
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/actions/install-oras/action.yml" install > install
  ORAS_VERSION=$(yq -r '.runs.steps[0].env.ORAS_VERSION' "$ROOT/actions/install-oras/action.yml")
  export ORAS_VERSION
  printf '#!/bin/sh\necho "$TEST_MACHINE"\n' > bin/uname
  printf '#!/bin/sh\nexit 22\n' > bin/curl
  chmod +x bin/uname bin/curl
}

@test "ORAS uses only the reviewed archive of the runner architecture" {
  for pair in x86_64:x86_64 aarch64:aarch64 arm64:aarch64; do
    export TEST_MACHINE="${pair%:*}"
    arch="${pair#*:}"
    url="https://packages.wolfi.dev/os/$arch/oras-$ORAS_VERSION-r0.apk"
    awk -v url="$url" '$2==url {n++} END {exit n!=1}' "$ROOT/scripts/tool-downloads.sha256"
    echo "$arch" > usr/bin/oras
    # Simulate the concatenated control and data streams of a signed APK.
    echo metadata > .PKGINFO
    tar -cf - .PKGINFO | gzip -c > fixture.apk
    tar -cf - usr/bin/oras | gzip -c >> fixture.apk
    digest=$(sha256sum fixture.apk | cut -d' ' -f1)
    echo "$digest  $url" > scripts/tool-downloads.sha256
    mkdir -p "$RUNNER_TEMP/sk-downloads"
    cp fixture.apk "$RUNNER_TEMP/sk-downloads/$digest"
    : > "$GITHUB_OUTPUT"
    bash install
    binary=$(sed -n 's/^binary=//p' "$GITHUB_OUTPUT")
    [[ "$binary" == "$RUNNER_TEMP/"* && -x "$binary" ]]
    cmp usr/bin/oras "$binary"
    echo corrupt > "$RUNNER_TEMP/sk-downloads/$digest"
    : > "$GITHUB_OUTPUT"
    run bash install
    [ "$status" -ne 0 ]
    [ ! -s "$GITHUB_OUTPUT" ]
  done
}

@test "ORAS refuses unknown architectures and missing checksum pins" {
  cp "$ROOT/scripts/tool-downloads.sha256" scripts/
  TEST_MACHINE=riscv64 run bash install
  [ "$status" -ne 0 ]
  TEST_MACHINE=x86_64 ORAS_VERSION=99.99.99 run bash install
  [ "$status" -ne 0 ]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "native ORAS sees only its workspace, registry username and password on stdin" {
  export REGISTRY_USER=octo REGISTRY_TOKEN=registry-secret GH_TOKEN=gh-secret
  export ACTIONS_ID_TOKEN_REQUEST_TOKEN=oidc-secret COSIGN_PRIVATE_KEY=key-secret SOPS_AGE_KEY=age-secret
  export ORAS_BIN="$RUNNER_TEMP/oras" ORAS_IMAGE=''
  cat > "$ORAS_BIN" <<'STUB'
#!/bin/sh
set -eu
[ -f package.yaml ]
[ "$*" = "push package.yaml --username octo --password-stdin" ]
[ "$(cat)" = registry-secret ]
if env | grep -Eq 'SECRET|TOKEN|PASSWORD|PRIVATE_KEY|SOPS_AGE_KEY|DOCKER_CONFIG'; then exit 90; fi
echo native
STUB
  chmod +x "$ORAS_BIN"
  mkdir artifact
  touch artifact/package.yaml
  run env SHELLOPTS=xtrace bash -c 'set -eo pipefail; source "$ROOT/scripts/lib/oras.sh"; oras_auth "$PWD/artifact" push package.yaml'
  [ "$status" -eq 0 ]
  [[ "$output" == *native* && "$output" != *-secret* ]]
}

@test "missing or ambiguous ORAS selection never falls back to PATH" {
  export REGISTRY_USER=octo REGISTRY_TOKEN=private
  printf '#!/bin/sh\nexit 0\n' > bin/oras
  chmod +x bin/oras
  for candidate in "" oras "$RUNNER_TEMP/missing"; do
    ORAS_BIN="$candidate" ORAS_IMAGE='' run bash -c 'source "$ROOT/scripts/lib/oras.sh"; oras_auth "" discover sample'
    [ "$status" -ne 0 ]
  done
  ORAS_BIN="$PWD/bin/oras" ORAS_IMAGE='example:1' run bash -c 'source "$ROOT/scripts/lib/oras.sh"; oras_auth "" discover sample'
  [ "$status" -ne 0 ]
}
