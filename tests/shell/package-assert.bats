#!/usr/bin/env bats
# shellcheck disable=SC2030,SC2031  # jeder @test laeuft in einer Subshell, Exporte sind Absicht

bats_require_minimum_version 1.5.0

load 'lib/assertions'
# Unit-Tests fuer scripts/package-assert.sh. `cosign` und `docker` (oras) sind Stubs.
# Der docker-Stub liefert Manifeste (m_<hex>), Blobs (b_<hex>) und Referrer-Listen
# (d_<hex>) aus $FIX; eine fehlende Datei ist ein oras-Fehler. Jeder Ablehnungstest
# aendert genau eine Stelle eines gueltigen Pakets und prueft die feste Meldung.

BT='application/vnd.dev.sigstore.bundle.v0.3+json'
LT='application/vnd.serverkraken.arena.manifest.v1+yaml'
AT='application/vnd.serverkraken.arena.package.v1'
MT='application/vnd.oci.image.manifest.v1+json'
REG_TOKEN='reg-tok-0123456789'

hex() { printf "${1}%.0s" {1..64}; }

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"; FIX="$TESTDIR/fix"
  mkdir -p "$BINDIR" "$FIX"
  ARGLOG="$TESTDIR/arglog"; : > "$ARGLOG"
  STDINLOG="$TESTDIR/stdinlog"; : > "$STDINLOG"
  export ARGLOG STDINLOG FIX

  cat > "$BINDIR/cosign" <<'STUB'
#!/usr/bin/env bash
echo "cosign $*" >> "$ARGLOG"
if [[ "$*" == *"docker-build.yml"* ]]; then exit "${COSIGN_DOCKER_BUILD_EXIT:-1}"; fi
if [[ -n "${COSIGN_FAIL_FOR:-}" && "$*" == *"$COSIGN_FAIL_FOR"* ]]; then exit 1; fi
exit 0
STUB
  cat > "$BINDIR/docker" <<'STUB'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
cat >> "$STDINLOG"
ref=''
for a in "$@"; do [[ "$a" == *@sha256:* && "$a" != ghcr.io/oras-project/* ]] && ref="$a"; done
d="${ref##*@sha256:}"
case "$*" in
  *" discover "*) f="$FIX/d_$d" ;;
  *" manifest fetch "*) f="$FIX/m_$d" ;;
  *" blob fetch "*) f="$FIX/b_$d" ;;
  *) echo "docker stub: unexpected args: $*" >&2; exit 99 ;;
esac
[[ -f "$f" ]] || exit 1
cat "$f"
STUB
  chmod +x "$BINDIR/cosign" "$BINDIR/docker"
  export PATH="$BINDIR:$PATH"

  export PACKAGE_API=1 MODE=keyless SIGNER_REF=refs/pull/1/merge
  export ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0@sha256:5fabb4e523de1781443c227fca62782a51aeacd044413c07f54dc64935d7f013'
  export REGISTRY_USER=octocat REGISTRY_TOKEN="$REG_TOKEN"
  PKG_HEX="$(hex 3)"; GAME_HEX="$(hex 1)"; AD_HEX="$(hex 2)"
  export PACKAGE_REF="ghcr.io/serverkraken/gen/package@sha256:$PKG_HEX"
  export GAME_IMAGE="ghcr.io/serverkraken/gen/game@sha256:$GAME_HEX"
  export ADAPTER_IMAGE="ghcr.io/serverkraken/gen/adapter@sha256:$AD_HEX"
  export PUBLIC_KEY="$TESTDIR/cosign.pub"; echo pub > "$PUBLIC_KEY"
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/package-assert.sh"

  # Paket-Manifest, sein Layer und je Subject Referrer, Referrer-Manifest und Bundle.
  PKG_LAYER="$(hex 9)"
  package_manifest "$MT" "$AT" "$(jq -nc --arg l "$LT" --arg d "sha256:$PKG_LAYER" '[{mediaType:$l,digest:$d,size:1}]')"
  printf 'images:\n  - ref: %s\n  - ref: %s\n' "$GAME_IMAGE" "$ADAPTER_IMAGE" > "$FIX/b_$PKG_LAYER"
  make_referrer a d "$PKG_HEX"
  make_referrer b e "$GAME_HEX"
  make_referrer c f "$AD_HEX"
}
teardown() { rm -rf "$TESTDIR"; }

# Paket-Manifest: mediaType, artifactType, Layer-Liste (JSON-Array).
package_manifest() {
  jq -nc --arg m "$1" --arg a "$2" --argjson l "$3" '{schemaVersion:2,mediaType:$m,artifactType:$a,layers:$l}' > "$FIX/m_$PKG_HEX"
}

# Bundle fuer das Subject mit Hex $1; Parameter ueber die Umgebung der Aufrufer.
bundle_json() {
  local payload
  payload="$(jq -nc --arg h "$1" --arg p "${PRED:-https://sigstore.dev/cosign/sign/v1}" \
    '{_type:"https://in-toto.io/Statement/v1",subject:[{digest:{sha256:$h}}],predicateType:$p}' | base64 | tr -d '\r\n')"
  jq -nc --arg mt "${BMT:-$BT}" --arg pl "$payload" --argjson ts "${TS:-1}" --argjson tl "${TL:-1}" \
    '{mediaType:$mt,dsseEnvelope:{payload:$pl},verificationMaterial:{timestampVerificationData:{rfc3161Timestamps:[range($ts)|{signedTimestamp:"x"}]},tlogEntries:[range($tl)|{logIndex:1}]}}'
}

# Referrer fuer ein Subject: Zeichen der Referrer-Digests ($1), der Layer-Digests ($2), Subject-Hex ($3).
# Gueltig; Tests ueberschreiben Dateien mit break_*.
make_referrer() {
  local rd ld
  rd="$(hex "$1")"; ld="$(hex "$2")"
  jq -nc --arg t "$BT" --arg d "$rd" '{referrers:[{artifactType:$t,digest:("sha256:"+$d)}]}' > "$FIX/d_$3"
  jq -nc --arg t "$BT" --arg s "sha256:$3" --arg l "sha256:$ld" \
    '{artifactType:$t,subject:{digest:$s},layers:[{mediaType:$t,digest:$l,size:1}]}' > "$FIX/m_$rd"
  TL="${TL_FOR:-1}" bundle_json "$3" > "$FIX/b_$ld"
}

use_key_mode() { export MODE=key; TL_FOR=0; make_referrer a d "$PKG_HEX"; make_referrer b e "$GAME_HEX"; make_referrer c f "$AD_HEX"; }

# Ablehnung: rc 1, die letzte Zeile ist genau die Meldung $1, und es gibt keine zweite
# Fehlerzeile. Fortschrittszeilen davor sind erlaubt.
assert_refused() {
  [ "$status" -eq 1 ]
  [ "${lines[$((${#lines[@]} - 1))]}" = "::error::$1" ]
  [ "$(grep -c '^::error::' <<<"$output")" -eq 1 ]
}

# --- Erfolg -------------------------------------------------------------------------

@test "keyless accepts a valid package" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"bundles ok (keyless)"* ]]
}

@test "keyless verifies every subject with the exact identity and the counter check" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  local base='--certificate-oidc-issuer https://token.actions.githubusercontent.com --certificate-identity https://github.com/serverkraken/reusable-workflows/.github/workflows'
  grep -qxF -- "cosign verify $base/package.yml@refs/pull/1/merge $PACKAGE_REF" "$ARGLOG"
  grep -qxF -- "cosign verify $base/package.yml@refs/pull/1/merge $GAME_IMAGE" "$ARGLOG"
  grep -qxF -- "cosign verify $base/package.yml@refs/pull/1/merge $ADAPTER_IMAGE" "$ARGLOG"
  grep -qxF -- "cosign verify $base/docker-build.yml@refs/pull/1/merge $GAME_IMAGE" "$ARGLOG"
}

@test "key accepts a valid package and verifies with the key and the timestamp" {
  use_key_mode
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"bundles ok (key)"* ]]
  for s in "$PACKAGE_REF" "$GAME_IMAGE" "$ADAPTER_IMAGE"; do
    grep -qxF -- "cosign verify --key $PUBLIC_KEY --insecure-ignore-tlog=true --use-signed-timestamps $s" "$ARGLOG"
  done
  refute_grep -q -e 'certificate-identity' "$ARGLOG"
}

@test "the token reaches oras only on stdin" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  refute_grep -qF -- "$REG_TOKEN" "$ARGLOG"
  [[ "$output" != *"$REG_TOKEN"* ]]
  grep -qF -- "$REG_TOKEN" "$STDINLOG"
  grep -q -- '--password-stdin' "$ARGLOG"
}

@test "an inherited xtrace does not print the token" {
  run env SHELLOPTS=xtrace bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"$REG_TOKEN"* ]]
}

# --- Signaturen ----------------------------------------------------------------------

@test "keyless refuses a subject whose signature does not verify" {
  COSIGN_FAIL_FOR="$ADAPTER_IMAGE" run bash "$SCRIPT"
  assert_refused "a signature does not verify against package.yml"
}

@test "keyless refuses when docker-build.yml verifies too" {
  COSIGN_DOCKER_BUILD_EXIT=0 run bash "$SCRIPT"
  assert_refused "the game image verifies against docker-build.yml; package.yml must be the only signer"
}

@test "key refuses a subject whose signature does not verify" {
  use_key_mode
  COSIGN_FAIL_FOR="$GAME_IMAGE" run bash "$SCRIPT"
  assert_refused "a signature does not verify against the public key"
}

# --- Paket-Manifest -------------------------------------------------------------------

@test "refuses a package manifest with the wrong mediaType" {
  package_manifest application/vnd.other+json "$AT" "$(jq -nc --arg l "$LT" --arg d "sha256:$PKG_LAYER" '[{mediaType:$l,digest:$d,size:1}]')"
  run bash "$SCRIPT"
  assert_refused "package manifest has the wrong mediaType"
}

@test "refuses a package manifest with the wrong artifactType" {
  package_manifest "$MT" application/vnd.other.v1 "$(jq -nc --arg l "$LT" --arg d "sha256:$PKG_LAYER" '[{mediaType:$l,digest:$d,size:1}]')"
  run bash "$SCRIPT"
  assert_refused "package manifest has the wrong artifactType"
}

@test "refuses a package manifest with two manifest layers" {
  package_manifest "$MT" "$AT" "$(jq -nc --arg l "$LT" --arg d "sha256:$PKG_LAYER" '[{mediaType:$l,digest:$d,size:1},{mediaType:$l,digest:$d,size:1}]')"
  run bash "$SCRIPT"
  assert_refused "package manifest must have exactly one manifest layer"
}

@test "refuses a manifest layer that does not name both images" {
  printf 'images:\n  - ref: %s\n' "$GAME_IMAGE" > "$FIX/b_$PKG_LAYER"
  run bash "$SCRIPT"
  assert_refused "the manifest layer does not name both image digests"
}

# --- Referrer und Bundle ----------------------------------------------------------------

@test "refuses a subject without a bundle referrer" {
  printf '{"referrers":[]}\n' > "$FIX/d_$GAME_HEX"
  run bash "$SCRIPT"
  assert_refused "no sigstore bundle hangs at a subject"
}

@test "refuses a failing oras discover" {
  rm "$FIX/d_$AD_HEX"
  run bash "$SCRIPT"
  assert_refused "oras discover failed"
}

@test "refuses a referrer manifest with the wrong artifactType" {
  jq '.artifactType = "application/vnd.other+json"' "$FIX/m_$(hex b)" > "$FIX/x" && mv "$FIX/x" "$FIX/m_$(hex b)"
  run bash "$SCRIPT"
  assert_refused "a referrer manifest is not a bundle of its subject"
}

@test "refuses a referrer manifest whose subject is another digest" {
  jq --arg s "sha256:$(hex 7)" '.subject.digest = $s' "$FIX/m_$(hex a)" > "$FIX/x" && mv "$FIX/x" "$FIX/m_$(hex a)"
  run bash "$SCRIPT"
  assert_refused "a referrer manifest is not a bundle of its subject"
}

@test "refuses a referrer manifest with two layers" {
  jq '.layers += .layers' "$FIX/m_$(hex c)" > "$FIX/x" && mv "$FIX/x" "$FIX/m_$(hex c)"
  run bash "$SCRIPT"
  assert_refused "a referrer manifest is not a bundle of its subject"
}

@test "refuses a referrer manifest whose layer is not a bundle" {
  jq '.layers[0].mediaType = "application/octet-stream"' "$FIX/m_$(hex b)" > "$FIX/x" && mv "$FIX/x" "$FIX/m_$(hex b)"
  run bash "$SCRIPT"
  assert_refused "a referrer manifest is not a bundle of its subject"
}

@test "checks every referrer of a subject, not only the first" {
  local rd2; rd2="$(hex 8)"
  jq -nc --arg t "$BT" --arg a "sha256:$(hex a)" --arg b "sha256:$rd2" \
    '{referrers:[{artifactType:$t,digest:$a},{artifactType:$t,digest:$b}]}' > "$FIX/d_$PKG_HEX"
  jq '.layers[0].mediaType = "application/octet-stream"' "$FIX/m_$(hex a)" > "$FIX/m_$rd2"
  run bash "$SCRIPT"
  assert_refused "a referrer manifest is not a bundle of its subject"
}

@test "refuses a bundle with the wrong mediaType" {
  BMT=application/vnd.other+json bundle_json "$GAME_HEX" > "$FIX/b_$(hex e)"
  run bash "$SCRIPT"
  assert_refused "a bundle has the wrong mediaType"
}

@test "refuses a bundle with another predicateType" {
  PRED=https://slsa.dev/provenance/v1 bundle_json "$GAME_HEX" > "$FIX/b_$(hex e)"
  run bash "$SCRIPT"
  assert_refused "a bundle has the wrong predicateType"
}

@test "refuses a bundle whose statement names another digest" {
  bundle_json "$AD_HEX" > "$FIX/b_$(hex e)"
  run bash "$SCRIPT"
  assert_refused "a bundle statement does not name its subject"
}

@test "refuses a bundle without a timestamp or with two" {
  local n
  for n in 0 2; do
    TS=$n bundle_json "$GAME_HEX" > "$FIX/b_$(hex e)"
    run bash "$SCRIPT"
    assert_refused "a bundle must carry exactly one RFC 3161 timestamp"
  done
}

@test "keyless refuses a bundle without a transparency log entry" {
  TL=0 bundle_json "$AD_HEX" > "$FIX/b_$(hex f)"
  run bash "$SCRIPT"
  assert_refused "a bundle has the wrong number of transparency log entries for keyless"
}

@test "key refuses a bundle with a transparency log entry" {
  use_key_mode
  TL=1 bundle_json "$PKG_HEX" > "$FIX/b_$(hex d)"
  run bash "$SCRIPT"
  assert_refused "a bundle has the wrong number of transparency log entries for key"
}

# --- Eingaben ---------------------------------------------------------------------------

@test "refuses an unknown package API" {
  PACKAGE_API=2 run bash "$SCRIPT"
  assert_refused "PACKAGE_API must be 1"
  [ ! -s "$ARGLOG" ]
}

@test "refuses an unknown mode" {
  MODE=other run bash "$SCRIPT"
  assert_refused "MODE must be keyless or key"
}

@test "refuses an output that is not ref@digest" {
  GAME_IMAGE='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  GAME_IMAGE='ghcr.io/x/game:v1' run bash "$SCRIPT"
  assert_refused "the package outputs must be ref@sha256:<64 hex>; signing did not succeed"
  [ ! -s "$ARGLOG" ]
}

@test "keyless refuses a signer ref that is not a ref" {
  SIGNER_REF='main$(x)' run bash "$SCRIPT"
  assert_refused "SIGNER_REF must be a ref like refs/pull/1/merge"
}

@test "key refuses a missing public key file" {
  use_key_mode
  PUBLIC_KEY="$TESTDIR/none.pub" run bash "$SCRIPT"
  assert_refused "PUBLIC_KEY must be an existing file"
}

@test "refuses an ORAS_IMAGE without a digest" {
  ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0' run bash "$SCRIPT"
  assert_refused "ORAS_IMAGE must be name:tag@sha256:<64 hex>"
}
