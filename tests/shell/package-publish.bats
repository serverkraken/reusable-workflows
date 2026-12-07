#!/usr/bin/env bats

load 'lib/assertions'
# Unit-Tests für scripts/package-publish.sh. `docker` (oras) und `gh` sind Stubs.
# Der docker-Stub liest stdin in $STDINLOG: so ist belegt, dass das Token dort
# ankommt und nirgends sonst. Das Manifest, das oras manifest fetch liefert, kommt
# aus $MANIFEST_FILE; jeder Ablehnungstest schreibt eine eigene Fassung hinein.

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"
  mkdir -p "$BINDIR"
  ARGLOG="$TESTDIR/arglog"; : > "$ARGLOG"
  STDINLOG="$TESTDIR/stdinlog"; : > "$STDINLOG"
  MANIFEST_FILE="$TESTDIR/manifest.json"

  cat > "$BINDIR/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
cat >> "$STDINLOG"
case "$*" in
  *" push "*)
    exit "${PUSH_EXIT:-0}" ;;
  *" resolve "*)
    [[ "${RESOLVE_EXIT:-0}" -eq 0 ]] || exit "$RESOLVE_EXIT"
    printf '%s\n' "${RESOLVE_OUT-sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb}" ;;
  *" manifest fetch "*)
    [[ "${MANIFEST_EXIT:-0}" -eq 0 ]] || exit "$MANIFEST_EXIT"
    cat "$MANIFEST_FILE" ;;
  *) echo "docker stub: unexpected args: $*" >&2; exit 99 ;;
esac
EOF
  cat > "$BINDIR/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >> "$ARGLOG"
case "$*" in
  *"/packages/container/"*)
    # VIS_<rolle> (game, adapter, package) setzt die Sichtbarkeit je Paket; 404 heisst
    # neues Paket. Ohne Eintrag gelten die Schalter darunter.
    for a in "$@"; do [[ "$a" == */packages/container/* ]] && url="$a"; done
    role="${url##*%2F}"; role="${role##*/}"; var="VIS_${role//-/_}"
    if [[ -n "${!var-}" ]]; then
      if [[ "${!var}" == 404 ]]; then echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi
      if [[ "${!var}" == 500 ]]; then echo "gh: Server Error (HTTP 500)" >&2; exit 1; fi
      printf '%s\n' "${!var}"; exit 0
    fi
    # Aufrufzaehler: PKG_NEW=1 laesst den ersten Abruf mit 404 (neues Paket) scheitern.
    n=$(cat "$PKGCOUNT" 2>/dev/null || echo 0); n=$((n + 1)); echo "$n" > "$PKGCOUNT"
    if [[ "${PKG_NEW:-0}" == 1 && "$n" -eq 1 ]]; then echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi
    if [[ "${GH_PKG_EXIT:-0}" -ne 0 ]]; then echo "${PKG_STDERR:-}" >&2; exit "$GH_PKG_EXIT"; fi
    printf '%s\n' "${PKG_VIS-private}" ;;
  "api repos/"*)
    [[ "${GH_REPO_EXIT:-0}" -eq 0 ]] || exit "$GH_REPO_EXIT"
    printf '%s\n' "${REPO_PRIVATE-true}" ;;
  *) echo "gh stub: unexpected args: $*" >&2; exit 99 ;;
esac
EOF
  chmod +x "$BINDIR/docker" "$BINDIR/gh"
  PKGCOUNT="$TESTDIR/pkgcount"
  export PATH="$BINDIR:$PATH" ARGLOG STDINLOG MANIFEST_FILE PKGCOUNT

  export WORK_DIR="$TESTDIR/work"
  mkdir -p "$WORK_DIR"
  printf 'game: test\n' > "$WORK_DIR/package.yaml"
  export FILE="$WORK_DIR/package.yaml"
  export GITHUB_OUTPUT="$TESTDIR/out"; : > "$GITHUB_OUTPUT"
  export PACKAGE_API=1
  export REF='ghcr.io/serverkraken/gen/arena-x'
  export TAG='v1.2.3'
  export ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0@sha256:5fabb4e523de1781443c227fca62782a51aeacd044413c07f54dc64935d7f013'
  export REGISTRY_USER='octocat'
  export REGISTRY_TOKEN='tok-0123456789'
  export REPO='serverkraken/reusable-workflows'
  export GH_TOKEN='gh-token-value'
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/package-publish.sh"
  DIGEST_B="sha256:$(printf 'b%.0s' {1..64})"
  LAYER_MT='application/vnd.serverkraken.arena.manifest.v1+yaml'
  FILE_SIZE="$(wc -c < "$FILE" | tr -d ' ')"
  FILE_SHA="sha256:$(shasum -a 256 "$FILE" | cut -d' ' -f1)"
  LAYER_JSON="$(layer_json "$LAYER_MT" "$FILE_SHA" "$FILE_SIZE")"
  manifest_json
}
teardown() { rm -rf "$TESTDIR"; }

# Ein Layer-Eintrag im Manifest. Argumente: mediaType, digest, size.
layer_json() {
  printf '{"mediaType":"%s","digest":"%s","size":%s}' "$1" "$2" "$3"
}

# Schreibt das Manifest, das oras manifest fetch liefert. Argumente: mediaType,
# artifactType, Layer-Liste (JSON, ohne Klammern; leer ist erlaubt). Ohne Argumente:
# gültiges Paket.
manifest_json() {
  printf '{"schemaVersion":2,"mediaType":"%s","artifactType":"%s","config":{"mediaType":"application/vnd.oci.empty.v1+json","digest":"sha256:%s","size":2},"layers":[%s]}\n' \
    "${1:-application/vnd.oci.image.manifest.v1+json}" \
    "${2:-application/vnd.serverkraken.arena.package.v1}" \
    "$(printf 'e%.0s' {1..64})" \
    "${3-$LAYER_JSON}" > "$MANIFEST_FILE"
}

@test "pushes with the arena artifact type and the source annotation" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qF -- "--artifact-type application/vnd.serverkraken.arena.package.v1" "$ARGLOG"
  grep -qF -- "--annotation org.opencontainers.image.source=https://github.com/serverkraken/reusable-workflows" "$ARGLOG"
  grep -qF -- "ghcr.io/serverkraken/gen/arena-x:v1.2.3 package.yaml:application/vnd.serverkraken.arena.manifest.v1+yaml" "$ARGLOG"
  # genau ein Datei:Medientyp-Argument
  [ "$(grep ' push ' "$ARGLOG" | grep -o '[a-z.]*\.yaml:application/[a-z0-9.+-]*' | wc -l | tr -d ' ')" -eq 1 ]
}

@test "runs oras in the file directory as the calling user" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qF -- "docker run --rm -i --user $(id -u):$(id -g) -v $WORK_DIR:/workspace -w /workspace $ORAS_IMAGE push " "$ARGLOG"
}

@test "token reaches oras only on stdin" {
  REGISTRY_TOKEN=s3cr3t-token-value run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  refute_grep -q s3cr3t-token-value "$ARGLOG"
  [[ "$output" != *"s3cr3t-token-value"* ]]
  grep -q -- "--password-stdin" "$ARGLOG"
  grep -q s3cr3t-token-value "$STDINLOG"
  refute_grep -q -e s3cr3t-token-value -e gh-token-value "$GITHUB_OUTPUT"
}

@test "an inherited xtrace does not print the token" {
  REGISTRY_TOKEN=s3cr3t-token-value run bash -x "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"s3cr3t-token-value"* ]]
}

@test "every registry call logs in with the user and the stdin token" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c -- "--username octocat --password-stdin" "$ARGLOG")" -eq 3 ]
}

@test "fetches the manifest by digest, not by tag" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qF -- "manifest fetch ghcr.io/serverkraken/gen/arena-x@$DIGEST_B" "$ARGLOG"
  refute_grep -q -- "manifest fetch ghcr.io/serverkraken/gen/arena-x:" "$ARGLOG"
}

@test "refuses a manifest with a second layer" {
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.serverkraken.arena.package.v1 "$LAYER_JSON,$LAYER_JSON"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest must have exactly one manifest layer"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a manifest without a manifest layer" {
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.serverkraken.arena.package.v1 ""
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest must have exactly one manifest layer"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a manifest whose only layer has another type" {
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.serverkraken.arena.package.v1 \
    "$(layer_json application/vnd.oci.image.layer.v1.tar "$FILE_SHA" "$FILE_SIZE")"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest must have exactly one manifest layer"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "accepts an additional layer of another type" {
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.serverkraken.arena.package.v1 \
    "$LAYER_JSON,$(layer_json application/vnd.oci.image.layer.v1.tar "$FILE_SHA" "$FILE_SIZE")"
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q '^digest=' "$GITHUB_OUTPUT"
}

@test "refuses a manifest layer with a wrong digest" {
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.serverkraken.arena.package.v1 \
    "$(layer_json "$LAYER_MT" "sha256:$(printf 'd%.0s' {1..64})" "$FILE_SIZE")"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest layer does not match the file"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a manifest layer with the right digest and a wrong size" {
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.serverkraken.arena.package.v1 \
    "$(layer_json "$LAYER_MT" "$FILE_SHA" "$((FILE_SIZE + 1))")"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest layer does not match the file"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a file above the manifest layer limit before any registry call" {
  head -c 1048564 /dev/zero > "$FILE"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::FILE exceeds the manifest layer limit"* ]]
  [ ! -s "$ARGLOG" ]
}

@test "accepts a file at the manifest layer limit" {
  head -c 1048563 /dev/zero > "$FILE"
  local digest
  digest="sha256:$(shasum -a 256 "$FILE" | cut -d' ' -f1)"
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.serverkraken.arena.package.v1 \
    "$(layer_json "$LAYER_MT" "$digest" 1048563)"
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "refuses a manifest that is not JSON" {
  printf 'not json\n' > "$MANIFEST_FILE"
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest is not JSON"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a missing package file before any registry call" {
  FILE="$TESTDIR/absent/package.yaml" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::FILE does not exist"* ]]
  [ ! -s "$ARGLOG" ]
}

@test "refuses a wrong artifactType" {
  manifest_json application/vnd.oci.image.manifest.v1+json application/vnd.example.other.v1
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest has the wrong artifactType"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a wrong mediaType" {
  manifest_json application/vnd.docker.distribution.manifest.v2+json
  run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::manifest has the wrong mediaType"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "a failed resolve fails the script before the manifest fetch" {
  RESOLVE_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::oras resolve failed"* ]]
  refute_grep -q ' manifest fetch ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a registry answer without digest" {
  RESOLVE_OUT='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::registry returned no digest"* ]]
  refute_grep -q ' manifest fetch ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a malformed registry digest" {
  for d in "sha256:xyz" "sha512:$(printf 'a%.0s' {1..128})" "sha256:$(printf 'B%.0s' {1..64})"; do
    : > "$ARGLOG"
    RESOLVE_OUT="$d" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::registry returned no digest"* ]]
    refute_grep -q ' manifest fetch ' "$ARGLOG"
    [ ! -s "$GITHUB_OUTPUT" ]
  done
}

@test "refuses a public package of a private repository" {
  REPO_PRIVATE=true PKG_VIS=public run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::package visibility is not private"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "refuses a package that is not private in a private repository" {
  for v in null '' internal; do
    # Jeder Lauf zaehlt fuer sich: ein Push aus einem frueheren Durchgang darf den
    # Beleg nicht verdecken.
    : > "$ARGLOG"
    REPO_PRIVATE=true PKG_VIS="$v" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::package visibility is not private"* ]]
    refute_grep -q ' push ' "$ARGLOG"
    [ ! -s "$GITHUB_OUTPUT" ]
  done
}

@test "only the status line HTTP 404 means a new package" {
  # Der Fehlertext nennt 404 an anderer Stelle (Proxy-Seite, Request-ID): das ist
  # kein neues Paket, sondern ein Lesefehler, und nichts darf gepusht werden.
  REPO_PRIVATE=true GH_PKG_EXIT=1 PKG_STDERR='gh: upstream said HTTP 404 in a cached page, request 404-abc (HTTP 502)' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not read package visibility"* ]]
  refute_grep -q ' push ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "public repository allows a public package" {
  REPO_PRIVATE=false PKG_VIS=public run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::notice::package inherits public visibility"* ]]
  grep -q '^digest=' "$GITHUB_OUTPUT"
  refute_grep -q '/packages/container/' "$ARGLOG"
}

@test "writes the digest output" {
  RESOLVE_OUT="$DIGEST_B" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -qx "digest=$DIGEST_B" "$GITHUB_OUTPUT"
}

@test "refuses an unknown package API" {
  PACKAGE_API=2 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::PACKAGE_API must be 1"* ]]
  [ ! -s "$ARGLOG" ]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "a failed push fails the script and writes no digest" {
  PUSH_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  refute_grep -q ' resolve ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "a failed manifest fetch fails the script" {
  MANIFEST_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::oras manifest fetch failed"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "fails when the repository visibility cannot be read" {
  GH_REPO_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not read repository visibility"* ]]
}

@test "an unreadable repository visibility aborts instead of passing" {
  for v in null '' maybe; do
    REPO_PRIVATE="$v" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::could not read repository visibility"* ]]
    [ ! -s "$GITHUB_OUTPUT" ]
  done
}

@test "fails when the package visibility cannot be read" {
  GH_PKG_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not read package visibility"* ]]
}

@test "refuses a public existing package of a private repository before the push" {
  REPO_PRIVATE=true PKG_VIS=public run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::package visibility is not private"* ]]
  refute_grep -q ' push ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "pushes a new package of a private repository and checks it afterwards" {
  PKG_NEW=1 PKG_VIS=private run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q ' push ' "$ARGLOG"
  grep -q '^digest=' "$GITHUB_OUTPUT"
  [ "$(grep -c '/packages/container/' "$ARGLOG")" -eq 2 ]
}

@test "refuses a new package that turns out public after the push" {
  PKG_NEW=1 PKG_VIS=public run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::package visibility is not private"* ]]
  grep -q ' push ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "an unreadable package visibility before the push aborts without push" {
  GH_PKG_EXIT=1 PKG_STDERR="gh: Server Error (HTTP 500)" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not read package visibility"* ]]
  [[ "$output" != *"HTTP 500"* ]]
  refute_grep -q ' push ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "url-encodes every slash of a nested package name" {
  REF=ghcr.io/serverkraken/gen/sub/osm-x run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q -- "/orgs/serverkraken/packages/container/gen%2Fsub%2Fosm-x" "$ARGLOG"
}

# --- Vorpruefung im Job plan (Modus precheck) -----------------------------------
# Vor jedem Build: ein bestehendes oeffentliches Paket (game, adapter, package) in
# einem privaten Repo bricht ab, bevor docker-build Spiel- oder Adapter-Image
# hineinschiebt. Ein Push aendert die Sichtbarkeit eines bestehenden Pakets nicht.

precheck() {
  env -u FILE -u REF -u TAG -u ORAS_IMAGE -u REGISTRY_USER -u REGISTRY_TOKEN \
    PREFIX="${PREFIX-ghcr.io/serverkraken/pakettest}" bash "$SCRIPT" precheck
}

@test "precheck refuses a public game package of a private repository before any build" {
  REPO_PRIVATE=true VIS_game=public VIS_adapter=404 VIS_package=404 run precheck
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::package visibility is not private (game)"* ]]
  refute_grep -q '^docker ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "precheck refuses a public adapter or package package of a private repository" {
  for role in adapter package; do
    : > "$ARGLOG"
    unset VIS_game VIS_adapter VIS_package
    declare -x VIS_game=404 VIS_adapter=404 VIS_package=404
    declare -x "VIS_${role}=public"
    REPO_PRIVATE=true run precheck
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::package visibility is not private (${role})"* ]]
  done
}

@test "precheck passes a private repository whose three packages are all new" {
  REPO_PRIVATE=true VIS_game=404 VIS_adapter=404 VIS_package=404 run precheck
  [ "$status" -eq 0 ]
  grep -qF -- "/orgs/serverkraken/packages/container/pakettest%2Fgame" "$ARGLOG"
  grep -qF -- "/orgs/serverkraken/packages/container/pakettest%2Fadapter" "$ARGLOG"
  grep -qF -- "/orgs/serverkraken/packages/container/pakettest%2Fpackage" "$ARGLOG"
  refute_grep -q '^docker ' "$ARGLOG"
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "precheck passes a private repository whose packages are private" {
  REPO_PRIVATE=true VIS_game=private VIS_adapter=private VIS_package=404 run precheck
  [ "$status" -eq 0 ]
}

@test "precheck skips the package lookups in a public repository" {
  REPO_PRIVATE=false VIS_game=public VIS_adapter=public VIS_package=public run precheck
  [ "$status" -eq 0 ]
  refute_grep -q '/packages/container/' "$ARGLOG"
}

@test "precheck aborts when a package visibility cannot be read" {
  REPO_PRIVATE=true VIS_game=404 VIS_adapter=500 VIS_package=404 run precheck
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not read package visibility"* ]]
  [[ "$output" != *"HTTP 500"* ]]
}

@test "precheck aborts when the repository visibility cannot be read" {
  REPO_PRIVATE=maybe run precheck
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::could not read repository visibility"* ]]
}

@test "precheck requires PREFIX" {
  PREFIX= run precheck
  [ "$status" -eq 1 ]
  [[ "$output" == *"PREFIX"* ]]
}

@test "an unknown mode is refused" {
  run bash "$SCRIPT" publsh
  [ "$status" -eq 1 ]
  [[ "$output" == *"usage"* ]]
  [ ! -s "$ARGLOG" ]
}

@test "the plan job runs the precheck with packages: read before the builds" {
  wf="$BATS_TEST_DIRNAME/../../.github/workflows/package.yml"
  plan="$(awk '/^  plan:$/{on=1} /^  build-game:$/{on=0} on' "$wf")"
  [[ "$plan" == *"packages: read"* ]]
  [[ "$plan" == *"bash .catalog/scripts/package-publish.sh precheck"* ]]
  # Die Builds haengen an plan: kein Image entsteht vor der Vorpruefung.
  awk '/^  build-game:$/,/^    needs:/' "$wf" | grep -q 'needs: \[guard, plan\]'
  awk '/^  build-adapter:$/,/^    needs:/' "$wf" | grep -q 'needs: \[guard, plan\]'
}
