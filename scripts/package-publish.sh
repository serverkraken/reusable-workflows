#!/usr/bin/env bash
# scripts/package-publish.sh — Schritte "Paket-Artefakt veroeffentlichen" und
# "Sichtbarkeit vorpruefen" in package.yml
#
# Ohne Argument (oder `publish`): veroeffentlicht FILE (package.yaml) als
# Paket-Artefakt mit genau einem Manifest-Layer, liest den Digest zurueck, prueft das
# Manifest am Digest (Medientyp, artifactType, genau ein Layer des Manifest-Typs) und
# prueft die Sichtbarkeit des Pakets.
#
# `precheck` (Job plan, vor jedem Build): prueft in einem privaten Repo die
# Sichtbarkeit der drei Pakete PREFIX/game, PREFIX/adapter und PREFIX/package mit
# derselben Regel wie vor dem Push. Braucht nur PACKAGE_API, PREFIX, REPO, GH_TOKEN.
#
# Eingabe (Umgebung):
#   PACKAGE_API     muss 1 sein
#   PREFIX          nur precheck: ghcr.io/<prefix> (klein geschrieben)
#   FILE            Pfad zu package.yaml
#   REF             ghcr.io/<prefix>/package (klein geschrieben)
#   TAG             Release-Tag
#   ORAS_IMAGE      Image mit oras, name:tag@sha256:<64 hex> (kein Standardwert)
#   REGISTRY_USER, REGISTRY_TOKEN   Zugang zur Registry
#   REPO            owner/name des aufrufenden Repos
#   GH_TOKEN        fuer `gh api`
#   GITHUB_OUTPUT   Ausgabedatei
# Ausgabe: digest=sha256:<64 hex>
# Tests:   tests/shell/package-publish.bats
#
# Das Token geht nur ueber stdin (--password-stdin) an oras: nie als Argument, nie in
# eine Ausgabe. Der Container laeuft unter der Benutzer-ID des Runners; das
# Image-Entrypoint ist `oras`, der Unterbefehl steht also ohne Praefix.
# Meldungen enthalten keine Rohwerte, und der Trace bleibt aus.
set +x
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

[[ "${PACKAGE_API:-}" == "1" ]] || fail "PACKAGE_API must be 1"

mode="${1:-publish}"
[[ "$mode" == "publish" || "$mode" == "precheck" ]] || fail "usage: package-publish.sh [publish|precheck]"
: "${REPO:?REPO is required}"

# --- Sichtbarkeit ----------------------------------------------------------------
# Ein bestehendes Paket behaelt seine Sichtbarkeit beim Push. Ein oeffentliches Paket
# eines privaten Repos wird deshalb vor dem Push abgelehnt. 404 heisst: neues Paket,
# es erbt beim Anlegen die Sichtbarkeit des Repos und wird nach dem Push geprueft.
repo_private=""
read_repo_visibility() {
  repo_private="$(gh api "repos/${REPO}" --jq .private)" || fail "could not read repository visibility"
  [[ "$repo_private" == "true" || "$repo_private" == "false" ]] || fail "could not read repository visibility"
}

# API-Pfad eines Pakets. $1 = ghcr.io/<owner>/<name...>
package_api() {
  local owner_and_name="${1#ghcr.io/}"
  local owner="${owner_and_name%%/*}" pkg="${owner_and_name#*/}"
  echo "/orgs/${owner}/packages/container/${pkg//\//%2F}"
}

errf=""
# Prueft ein Paket vor einem Push, nur in privaten Repos. $1 = ghcr.io/<owner>/<name...>
check_before_push() {
  [[ "$repo_private" == "true" ]] || return 0
  local label="${1##*/}" vis
  if [[ -z "$errf" ]]; then
    errf="$(mktemp)"
    trap 'rm -f "$errf"' EXIT
  fi
  if vis="$(gh api "$(package_api "$1")" --jq .visibility 2>"$errf")"; then
    [[ "$vis" == "private" ]] || fail "package visibility is not private (${label})"
  elif grep -qF '(HTTP 404)' "$errf"; then
    : # neues Paket: wird nach dem Push geprueft
  else
    fail "could not read package visibility (${label})"
  fi
}

if [[ "$mode" == "precheck" ]]; then
  : "${PREFIX:?PREFIX is required}"
  read_repo_visibility
  for role in game adapter package; do
    check_before_push "${PREFIX}/${role}"
  done
  echo "package visibility checked: game, adapter, package"
  exit 0
fi

: "${FILE:?FILE is required}"
: "${REF:?REF is required}"
: "${TAG:?TAG is required}"
: "${ORAS_IMAGE:?ORAS_IMAGE is required}"
: "${REGISTRY_USER:?REGISTRY_USER is required}"
: "${REGISTRY_TOKEN:?REGISTRY_TOKEN is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

[[ -f "$FILE" ]] || fail "FILE does not exist"
FILE_DIR="$(cd "$(dirname "$FILE")" && pwd)"
FILE_NAME="$(basename "$FILE")"

ARTIFACT_TYPE="application/vnd.serverkraken.arena.package.v1"
LAYER_TYPE="application/vnd.serverkraken.arena.manifest.v1+yaml"
MANIFEST_TYPE="application/vnd.oci.image.manifest.v1+json"
digest_re='^sha256:[0-9a-f]{64}$'
# Obergrenze eines Manifest-Layers beim Lesen: 1 MiB abzueglich des Schluesselplatzes.
MAX_LAYER_BYTES=1048563

# Groesse und Digest der Datei vor dem Push: die Selbstpruefung vergleicht dagegen.
file_size="$(wc -c < "$FILE")"
file_size="${file_size//[[:space:]]/}"
[[ "$file_size" -le "$MAX_LAYER_BYTES" ]] || fail "FILE exceeds the manifest layer limit"
file_digest="sha256:$(shasum -a 256 "$FILE" | cut -d' ' -f1)"

oras_auth() {
  printf '%s' "$REGISTRY_TOKEN" | docker run --rm -i --user "$(id -u):$(id -g)" \
    -v "$FILE_DIR:/workspace" -w /workspace "$ORAS_IMAGE" \
    "$@" --username "$REGISTRY_USER" --password-stdin
}

# --- Sichtbarkeit vor dem Push --------------------------------------------------
read_repo_visibility
check_before_push "$REF"

# --- Push -----------------------------------------------------------------------
oras_auth push --artifact-type "$ARTIFACT_TYPE" \
  --annotation "org.opencontainers.image.source=https://github.com/${REPO}" \
  "${REF}:${TAG}" "${FILE_NAME}:${LAYER_TYPE}" \
  || fail "oras push failed"

# --- Digest ---------------------------------------------------------------------
digest="$(oras_auth resolve "${REF}:${TAG}")" || fail "oras resolve failed"
digest="${digest//[[:space:]]/}"
[[ "$digest" =~ $digest_re ]] || fail "registry returned no digest"

# --- Selbstpruefung des Manifests, am Digest geholt (nicht am Tag) --------------
manifest="$(oras_auth manifest fetch "${REF}@${digest}")" || fail "oras manifest fetch failed"
jq -e . <<<"$manifest" >/dev/null || fail "manifest is not JSON"
jq -e --arg m "$MANIFEST_TYPE" '.mediaType == $m' <<<"$manifest" >/dev/null \
  || fail "manifest has the wrong mediaType"
jq -e --arg a "$ARTIFACT_TYPE" '.artifactType == $a' <<<"$manifest" >/dev/null \
  || fail "manifest has the wrong artifactType"
jq -e --arg l "$LAYER_TYPE" '[.layers[] | select(.mediaType == $l)] | length == 1' <<<"$manifest" >/dev/null \
  || fail "manifest must have exactly one manifest layer"
jq -e --arg l "$LAYER_TYPE" --arg d "$file_digest" --argjson n "$file_size" \
  '[.layers[] | select(.mediaType == $l)][0] | .digest == $d and .size == $n' <<<"$manifest" >/dev/null \
  || fail "manifest layer does not match the file"

echo "published ${REF}:${TAG}@${digest}"

# --- Sichtbarkeit nach dem Push -------------------------------------------------
# Ein neu angelegtes Paket erbt hier die Sichtbarkeit des privaten Repos (Annotation
# image.source). Die Pruefung fängt auch einen Wettlauf zwischen Vorpruefung und Push.
if [[ "$repo_private" == "false" ]]; then
  echo "::notice::package inherits public visibility from the public repository"
else
  vis="$(gh api "$(package_api "$REF")" --jq .visibility)" || fail "could not read package visibility"
  [[ "$vis" == "private" ]] || fail "package visibility is not private (${REF##*/})"
fi

echo "digest=${digest}" >> "$GITHUB_OUTPUT"
