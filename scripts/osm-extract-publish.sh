#!/usr/bin/env bash
# scripts/osm-extract-publish.sh — Schritt "Publish artifact" in osm-extract.yml
#
# Veroeffentlicht $WORK_DIR/art/ausschnitt.osm.pbf als OCI-Artefakt (ein Layer),
# liest den Manifest-Digest zurueck und prueft die Sichtbarkeit des Pakets.
#
# Eingabe (Umgebung):
#   WORK_DIR        enthaelt art/ausschnitt.osm.pbf
#   IMAGE           ghcr.io/<owner>/<artifact_name> (klein geschrieben)
#   TAG             YYMMDD
#   ORAS_IMAGE      Image mit oras (name:tag@sha256:...)
#   REGISTRY_USER, REGISTRY_TOKEN   Zugang zur Registry
#   SOURCE_LABEL, SOURCE_SHA256, DATA_TIMESTAMP, BBOX   Herkunft des Ausschnitts
#   REPO            owner/name des aufrufenden Repos
#   GH_TOKEN        fuer `gh api`
#   GITHUB_OUTPUT   Ausgabedatei
# Ausgabe: digest
# Tests:   tests/shell/osm-extract-publish.bats
#
# Das Token geht nur ueber stdin (--password-stdin) an oras: nie als Argument,
# nie in eine Ausgabe. Der Container laeuft unter der Benutzer-ID des Runners;
# das Image-Entrypoint ist `oras`, der Unterbefehl steht also ohne Praefix.
#
# Annotationen enthalten nichts, was zwischen Laeufen wechselt (keine Lauf-ID,
# kein Commit, keine Uhrzeit, keine Image-Digests): gleiche Eingaben ergeben
# dieselben Bytes und damit denselben Digest.
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

: "${WORK_DIR:?WORK_DIR is required}"
: "${IMAGE:?IMAGE is required}"
: "${TAG:?TAG is required}"
: "${ORAS_IMAGE:?ORAS_IMAGE is required}"
: "${REGISTRY_USER:?REGISTRY_USER is required}"
: "${REGISTRY_TOKEN:?REGISTRY_TOKEN is required}"
: "${SOURCE_LABEL:?SOURCE_LABEL is required}"
: "${SOURCE_SHA256:?SOURCE_SHA256 is required}"
: "${DATA_TIMESTAMP:?DATA_TIMESTAMP is required}"
: "${BBOX:?BBOX is required}"
: "${REPO:?REPO is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

ARTIFACT_TYPE="application/vnd.serverkraken.osm-extract.v1"
LAYER_TYPE="application/vnd.serverkraken.osm-extract.pbf"

oras() {
  printf '%s' "$REGISTRY_TOKEN" | docker run --rm -i --user "$(id -u):$(id -g)" \
    -v "$WORK_DIR/art:/workspace" -w /workspace "$ORAS_IMAGE" \
    "$1" --username "$REGISTRY_USER" --password-stdin "${@:2}"
}

# --- Push -----------------------------------------------------------------------
oras push --artifact-type "$ARTIFACT_TYPE" \
  --annotation "org.opencontainers.image.created=${DATA_TIMESTAMP}" \
  --annotation "org.opencontainers.image.source=https://github.com/${REPO}" \
  --annotation "org.opencontainers.image.licenses=ODbL-1.0" \
  --annotation "org.opencontainers.image.description=OpenStreetMap extract, © OpenStreetMap contributors" \
  --annotation "de.serverkraken.osm-extract.source.url=${SOURCE_LABEL}" \
  --annotation "de.serverkraken.osm-extract.source.sha256=${SOURCE_SHA256}" \
  --annotation "de.serverkraken.osm-extract.source.date=${TAG}" \
  --annotation "de.serverkraken.osm-extract.data.timestamp=${DATA_TIMESTAMP}" \
  --annotation "de.serverkraken.osm-extract.bbox=${BBOX}" \
  "${IMAGE}:${TAG}" "ausschnitt.osm.pbf:${LAYER_TYPE}" \
  || fail "oras push to ${IMAGE}:${TAG} failed"

# --- Digest ---------------------------------------------------------------------
digest="$(oras resolve "${IMAGE}:${TAG}")" || fail "oras resolve ${IMAGE}:${TAG} failed"
digest="${digest//[[:space:]]/}"
if [[ ! "$digest" =~ ^sha256:[0-9a-f]{64}$ ]]; then
  fail "registry returned no digest for ${IMAGE}:${TAG} (got '${digest}')"
fi
echo "published ${IMAGE}:${TAG}@${digest}"

# --- Sichtbarkeit ---------------------------------------------------------------
# Ein Paket erbt beim ersten Push die Sichtbarkeit des verknuepften Repos
# (Annotation image.source). Ein privates Repo muss ein privates Paket ergeben,
# sonst liegt eine OSM-Kopie offen, die niemand freigegeben hat. Ein oeffentliches
# Repo (z. B. der Katalog selbst) darf ein oeffentliches Paket haben.
repo_private="$(gh api "repos/${REPO}" --jq .private)" || fail "could not read repository visibility of ${REPO}"
if [[ "$repo_private" == "false" ]]; then
  echo "::notice::package inherits public visibility from the public repository ${REPO}"
elif [[ "$repo_private" == "true" ]]; then
  owner_and_name="${IMAGE#ghcr.io/}"
  owner="${owner_and_name%%/*}"
  pkg="${owner_and_name#*/}"
  enc="${pkg//\//%2F}"
  vis="$(gh api "/orgs/${owner}/packages/container/${enc}" --jq .visibility)" || fail "could not read package visibility of ${pkg}"
  if [[ "$vis" != "private" ]]; then
    fail "package ${pkg} is ${vis}, expected private"
  fi
else
  fail "could not read repository visibility of ${REPO} (got '${repo_private}')"
fi

echo "digest=${digest}" >> "$GITHUB_OUTPUT"
