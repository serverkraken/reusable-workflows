#!/usr/bin/env bash
# scripts/package-assert.sh — Nachweis eines signierten Pakets (Integrationstest in integration.yml)
#
# Prueft ein von package.yml erzeugtes Paket von aussen, wie es der Verbraucher tut:
# die Signatur jedes der drei Digests (cosign verify), das Paket-Manifest, und je
# Digest jedes Sigstore-Bundle am Referrer. Das Referrer-Manifest wird so geprueft wie
# im Kern (oci/referrers.go): artifactType, subject, genau ein Layer vom Bundle-Typ.
# Erst danach wird der Layer gelesen. Das Bundle muss RFC-3161-Zeitstempel (genau einer)
# und, je nach Modus, Transparenzlog-Eintraege (keyless mindestens einen, key keinen)
# tragen; das Statement muss den Digest des Subjects nennen.
#
# Eingabe (Umgebung):
#   PACKAGE_API     muss 1 sein
#   MODE            keyless | key
#   PACKAGE_REF, GAME_IMAGE, ADAPTER_IMAGE   je ref@sha256:<64 hex> (Ausgaben von package.yml)
#   ORAS_IMAGE      Image mit oras, name:tag@sha256:<64 hex>
#   REGISTRY_USER, REGISTRY_TOKEN   Zugang zur Registry (cosign ist vorher angemeldet)
#   keyless: SIGNER_REF   Ref im SAN, z. B. refs/pull/1/merge (github.ref des Aufrufs)
#   key:     PUBLIC_KEY   Pfad zum oeffentlichen cosign-Schluessel
# Tests: tests/shell/package-assert.bats
#
# Das Token geht nur ueber stdin an oras. Meldungen enthalten keine Rohwerte, der Trace bleibt aus.
set +x
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

[[ "${PACKAGE_API:-}" == "1" ]] || fail "PACKAGE_API must be 1"
[[ "${MODE:-}" =~ ^(keyless|key)$ ]] || fail "MODE must be keyless or key"
: "${PACKAGE_REF:?PACKAGE_REF is required}"
: "${GAME_IMAGE:?GAME_IMAGE is required}"
: "${ADAPTER_IMAGE:?ADAPTER_IMAGE is required}"
: "${ORAS_IMAGE:?ORAS_IMAGE is required}"
: "${REGISTRY_USER:?REGISTRY_USER is required}"
: "${REGISTRY_TOKEN:?REGISTRY_TOKEN is required}"

subject_re='^[a-z0-9][A-Za-z0-9._/:-]*@sha256:[0-9a-f]{64}$'
image_re='^[A-Za-z0-9][A-Za-z0-9._/:-]*:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$'
[[ "$ORAS_IMAGE" =~ $image_re ]] || fail "ORAS_IMAGE must be name:tag@sha256:<64 hex>"
subjects=("$PACKAGE_REF" "$GAME_IMAGE" "$ADAPTER_IMAGE")
for s in "${subjects[@]}"; do
  [[ "$s" =~ $subject_re ]] || fail "the package outputs must be ref@sha256:<64 hex>; signing did not succeed"
done

ARTIFACT_TYPE="application/vnd.serverkraken.arena.package.v1"
LAYER_TYPE="application/vnd.serverkraken.arena.manifest.v1+yaml"
MANIFEST_TYPE="application/vnd.oci.image.manifest.v1+json"
BUNDLE_TYPE="application/vnd.dev.sigstore.bundle.v0.3+json"

# --- Signaturen --------------------------------------------------------------------
if [[ "$MODE" == keyless ]]; then
  [[ "${SIGNER_REF:-}" =~ ^refs/[A-Za-z0-9._/-]+$ ]] || fail "SIGNER_REF must be a ref like refs/pull/1/merge"
  issuer="https://token.actions.githubusercontent.com"
  identity_base="https://github.com/serverkraken/reusable-workflows/.github/workflows"
  for s in "${subjects[@]}"; do
    cosign verify --certificate-oidc-issuer "$issuer" \
      --certificate-identity "${identity_base}/package.yml@${SIGNER_REF}" "$s" >/dev/null \
      || fail "a signature does not verify against package.yml"
  done
  # Gegenprobe: dieselbe Signatur gehoert nicht zu docker-build.yml.
  if cosign verify --certificate-oidc-issuer "$issuer" \
    --certificate-identity "${identity_base}/docker-build.yml@${SIGNER_REF}" "$GAME_IMAGE" >/dev/null 2>&1; then
    fail "the game image verifies against docker-build.yml; package.yml must be the only signer"
  fi
  tlog_ok='length >= 1'
else
  [[ -n "${PUBLIC_KEY:-}" && -f "$PUBLIC_KEY" ]] || fail "PUBLIC_KEY must be an existing file"
  for s in "${subjects[@]}"; do
    cosign verify --key "$PUBLIC_KEY" --insecure-ignore-tlog=true --use-signed-timestamps "$s" >/dev/null \
      || fail "a signature does not verify against the public key"
  done
  tlog_ok='length == 0'
fi
echo "signatures verified (${MODE})"

oras_auth() {
  printf '%s' "$REGISTRY_TOKEN" | docker run --rm -i --user "$(id -u):$(id -g)" \
    "$ORAS_IMAGE" "$@" --username "$REGISTRY_USER" --password-stdin
}

# --- Paket-Manifest ----------------------------------------------------------------
manifest="$(oras_auth manifest fetch "$PACKAGE_REF")" || fail "could not fetch the package manifest"
jq -e --arg m "$MANIFEST_TYPE" '.mediaType == $m' <<<"$manifest" >/dev/null || fail "package manifest has the wrong mediaType"
jq -e --arg a "$ARTIFACT_TYPE" '.artifactType == $a' <<<"$manifest" >/dev/null || fail "package manifest has the wrong artifactType"
jq -e --arg l "$LAYER_TYPE" '[.layers[] | select(.mediaType == $l)] | length == 1' <<<"$manifest" >/dev/null \
  || fail "package manifest must have exactly one manifest layer"
layer="$(jq -er --arg l "$LAYER_TYPE" '[.layers[] | select(.mediaType == $l)][0].digest' <<<"$manifest")" \
  || fail "package manifest layer has no digest"
content="$(oras_auth blob fetch --output - "${PACKAGE_REF%@*}@${layer}")" || fail "could not fetch the manifest layer"
for img in "$GAME_IMAGE" "$ADAPTER_IMAGE"; do
  grep -qF -- "$img" <<<"$content" || fail "the manifest layer does not name both image digests"
done
echo "package manifest ok"

# --- Bundles je Digest ---------------------------------------------------------------
for ref in "${subjects[@]}"; do
  repo="${ref%@*}"
  subject_digest="${ref#*@}"
  found="$(oras_auth discover --artifact-type "$BUNDLE_TYPE" --format json "$ref")" || fail "oras discover failed"
  referrers=()
  while IFS= read -r d; do
    [[ -z "$d" ]] || referrers+=("$d")
  done < <(jq -r --arg t "$BUNDLE_TYPE" '(.referrers // .manifests // [])[] | select(.artifactType == $t) | .digest' <<<"$found")
  [[ "${#referrers[@]}" -ge 1 ]] || fail "no sigstore bundle hangs at a subject"
  for d in "${referrers[@]}"; do
    [[ "$d" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "a referrer has no valid digest"
    bmanifest="$(oras_auth manifest fetch "${repo}@${d}")" || fail "could not fetch a referrer manifest"
    # Wie der Kern: ein Referrer, der eine Bedingung verletzt, gilt nicht als Bundle.
    jq -e --arg t "$BUNDLE_TYPE" --arg s "$subject_digest" \
      '.artifactType == $t and .subject.digest == $s and (.layers | length) == 1 and .layers[0].mediaType == $t' \
      <<<"$bmanifest" >/dev/null || fail "a referrer manifest is not a bundle of its subject"
    bdigest="$(jq -er '.layers[0].digest' <<<"$bmanifest")" || fail "a referrer layer has no digest"
    bundle="$(oras_auth blob fetch --output - "${repo}@${bdigest}")" || fail "could not fetch a bundle"
    jq -e --arg t "$BUNDLE_TYPE" '.mediaType == $t' <<<"$bundle" >/dev/null || fail "a bundle has the wrong mediaType"
    jq -e '.dsseEnvelope.payload | @base64d | fromjson | .predicateType == "https://sigstore.dev/cosign/sign/v1"' \
      <<<"$bundle" >/dev/null || fail "a bundle has the wrong predicateType"
    jq -e --arg h "${subject_digest#sha256:}" \
      '.dsseEnvelope.payload | @base64d | fromjson | any(.subject[]?; .digest.sha256 == $h)' \
      <<<"$bundle" >/dev/null || fail "a bundle statement does not name its subject"
    jq -e '.verificationMaterial.timestampVerificationData.rfc3161Timestamps | length == 1' \
      <<<"$bundle" >/dev/null || fail "a bundle must carry exactly one RFC 3161 timestamp"
    jq -e ".verificationMaterial.tlogEntries | ${tlog_ok}" <<<"$bundle" >/dev/null \
      || fail "a bundle has the wrong number of transparency log entries for ${MODE}"
  done
done
echo "bundles ok (${MODE})"
