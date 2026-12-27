#!/usr/bin/env bash
# tests/fixtures/osm-extract/assert-artifact.sh — Pruefung des veroeffentlichten
# Artefakts im Selbsttest (integration.yml, Job assert-osm-extract).
#
# Holt das Manifest per Digest, prueft Typen und Annotationen, zieht die PBF und
# liest sie mit osmium nach. Bricht beim ersten Fehler mit ::error:: ab.
#
# Eingabe (Umgebung):
#   IMAGE, DIGEST            ghcr.io/<owner>/<name> und sha256:<64 hex>
#   EXPECT_BBOX              Eingabe-Bbox (Annotation de.serverkraken.osm-extract.bbox)
#   EXPECT_BBOX_BOX          Header-Box im osmium-Format, z. B. (7.421,43.7305,7.425,43.7345)
#   EXPECT_NODES, EXPECT_WAYS
#   EXPECT_TIMESTAMP         osmosis_replication_timestamp
#   EXPECT_SOURCE_SHA256     sha256 der Quelle
#   OSMIUM_IMAGE    Pinned osmium container image.
#   ORAS_BIN        Verified local CLI. ORAS_IMAGE selects the pinned container override.
#   REGISTRY_USER, REGISTRY_TOKEN   Zugang (Token nur ueber stdin)
#   WORK_DIR                 leeres Arbeitsverzeichnis; der Pull landet in $WORK_DIR/pull
set +x
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

: "${IMAGE:?IMAGE is required}"
: "${DIGEST:?DIGEST is required}"
: "${EXPECT_BBOX:?EXPECT_BBOX is required}"
: "${EXPECT_BBOX_BOX:?EXPECT_BBOX_BOX is required}"
: "${EXPECT_NODES:?EXPECT_NODES is required}"
: "${EXPECT_WAYS:?EXPECT_WAYS is required}"
: "${EXPECT_TIMESTAMP:?EXPECT_TIMESTAMP is required}"
: "${EXPECT_SOURCE_SHA256:?EXPECT_SOURCE_SHA256 is required}"
# shellcheck source=scripts/lib/oras.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../../scripts/lib/oras.sh"
oras_validate
: "${OSMIUM_IMAGE:?OSMIUM_IMAGE is required}"
: "${REGISTRY_USER:?REGISTRY_USER is required}"
: "${REGISTRY_TOKEN:?REGISTRY_TOKEN is required}"
: "${WORK_DIR:?WORK_DIR is required}"

# 1 Digest
[[ "$DIGEST" =~ ^sha256:[0-9a-f]{64}$ ]] || fail "digest is not sha256:<64 hex>: '${DIGEST}'"

mkdir -p "$WORK_DIR"

osm() {
  docker run --rm --user "$(id -u):$(id -g)" --entrypoint osmium \
    -v "$WORK_DIR:/work:ro" "$OSMIUM_IMAGE" "$@"
}

# 2 Manifest
manifest="$(oras_auth "$WORK_DIR" manifest fetch "${IMAGE}@${DIGEST}")" || fail "could not fetch the manifest of ${IMAGE}@${DIGEST}"

jq_eq() { # jq_eq <beschreibung> <erwartet> <filter>
  local got
  got="$(jq -r "$3" <<< "$manifest")"
  [[ "$got" == "$2" ]] || fail "$1: expected '$2', got '${got}'"
}
jq_eq "artifactType" "application/vnd.serverkraken.osm-extract.v1" '.artifactType // "<none>"'
jq_eq "layer count" "1" '.layers | length'
jq_eq "layer media type" "application/vnd.serverkraken.osm-extract.pbf" '.layers[0].mediaType'
jq_eq "layer title" "ausschnitt.osm.pbf" '.layers[0].annotations["org.opencontainers.image.title"] // "<none>"'
ann() { jq_eq "annotation $1" "$2" ".annotations[\"$1\"] // \"<none>\""; }
ann "de.serverkraken.osm-extract.source.sha256" "$EXPECT_SOURCE_SHA256"
ann "de.serverkraken.osm-extract.data.timestamp" "$EXPECT_TIMESTAMP"
ann "org.opencontainers.image.created" "$EXPECT_TIMESTAMP"
ann "de.serverkraken.osm-extract.bbox" "$EXPECT_BBOX"
ann "org.opencontainers.image.licenses" "ODbL-1.0"
layer_digest="$(jq -r '.layers[0].digest' <<< "$manifest")"

# 3 Pull und Layer-Digest
rm -rf "${WORK_DIR:?}/pull"
oras_auth "$WORK_DIR" pull "${IMAGE}@${DIGEST}" -o pull || fail "could not pull ${IMAGE}@${DIGEST}"
pulled="$WORK_DIR/pull/ausschnitt.osm.pbf"
[[ -f "$pulled" ]] || fail "pull did not produce ausschnitt.osm.pbf"
got_sha="sha256:$(sha256sum "$pulled" | awk '{ print $1 }')"
[[ "$got_sha" == "$layer_digest" ]] || fail "pulled file ${got_sha} does not match the layer digest ${layer_digest}"

# 4 Inhalt der PBF
got_box="$(osm fileinfo -g header.boxes /work/pull/ausschnitt.osm.pbf)"
[[ "$got_box" == "$EXPECT_BBOX_BOX" ]] || fail "header box: expected '${EXPECT_BBOX_BOX}', got '${got_box}'"
got_nodes="$(osm fileinfo -e -g data.count.nodes /work/pull/ausschnitt.osm.pbf)"
[[ "$got_nodes" == "$EXPECT_NODES" ]] || fail "nodes: expected '${EXPECT_NODES}', got '${got_nodes}'"
got_ways="$(osm fileinfo -e -g data.count.ways /work/pull/ausschnitt.osm.pbf)"
[[ "$got_ways" == "$EXPECT_WAYS" ]] || fail "ways: expected '${EXPECT_WAYS}', got '${got_ways}'"
got_ts="$(osm fileinfo -g header.option.osmosis_replication_timestamp /work/pull/ausschnitt.osm.pbf)"
[[ "$got_ts" == "$EXPECT_TIMESTAMP" ]] || fail "timestamp: expected '${EXPECT_TIMESTAMP}', got '${got_ts}'"

echo "artifact ${IMAGE}@${DIGEST} verified: ${got_nodes} nodes, ${got_ways} ways, box ${got_box}, data state ${got_ts}"
