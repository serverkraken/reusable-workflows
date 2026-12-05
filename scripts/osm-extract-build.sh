#!/usr/bin/env bash
# scripts/osm-extract-build.sh — Schritt "Cut extract" in osm-extract.yml
#
# Schneidet den Bbox-Ausschnitt aus $WORK_DIR/source.osm.pbf und prueft das
# Ergebnis: Objektzahlen, Bbox und Datenstand im Header des Ausschnitts.
#
# Eingabe (Umgebung):
#   WORK_DIR        enthaelt source.osm.pbf; der Ausschnitt entsteht in $WORK_DIR/art
#   BBOX            West,Sued,Ost,Nord
#   DATA_TIMESTAMP  osmosis_replication_timestamp der Quelle
#   OSMIUM_IMAGE    Image mit osmium (name:tag@sha256:...)
#   GITHUB_OUTPUT   Ausgabedatei
# Ausgabe: nodes, ways, pbf_bytes, pbf_sha256
# Tests:   tests/shell/osm-extract-build.bats
#
# Jeder Container laeuft unter der Benutzer-ID des Runners: die Dateien in
# $WORK_DIR gehoeren damit dem Aufrufer und brauchen kein chown.
#
# Reproduzierbarkeit: `--strategy complete_ways` und `--set-bounds` sind
# deterministisch; der Ausschnitt ist ueber Laeufe und ueber arm64/amd64
# bitgleich (gemessen 2026-12-05). Der Datenstand kommt per --output-header
# in den Ausschnitt, weil osmium ihn beim Schneiden sonst verliert.
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

: "${WORK_DIR:?WORK_DIR is required}"
: "${BBOX:?BBOX is required}"
: "${DATA_TIMESTAMP:?DATA_TIMESTAMP is required}"
: "${OSMIUM_IMAGE:?OSMIUM_IMAGE is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

OUT="$WORK_DIR/art/ausschnitt.osm.pbf"
mkdir -p "$WORK_DIR/art"

osm() {
  docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges \
    --user "$(id -u):$(id -g)" --entrypoint osmium \
    -v "$WORK_DIR:/work" "$OSMIUM_IMAGE" "$@"
}

# --- 1 Schnitt ------------------------------------------------------------------
rc=0
osm extract --bbox "$BBOX" --strategy complete_ways --set-bounds --overwrite \
  --output-header="osmosis_replication_timestamp=${DATA_TIMESTAMP}" \
  -o /work/art/ausschnitt.osm.pbf /work/source.osm.pbf || rc=$?
case "$rc" in
  0) ;;
  137) fail "osmium extract was killed (exit 137): it needs about 2 GiB of memory regardless of input size; a dind sidecar with less cannot run it — use a GitHub-hosted runner" ;;
  *) fail "osmium extract failed (exit ${rc})" ;;
esac
[[ -s "$OUT" ]] || fail "osmium extract produced no file"

# --- 2 Zaehlen und Header lesen -------------------------------------------------
nodes="$(osm fileinfo -e -g data.count.nodes /work/art/ausschnitt.osm.pbf)" || fail "could not read object counts"
ways="$(osm fileinfo -e -g data.count.ways /work/art/ausschnitt.osm.pbf)" || fail "could not read object counts"
nodes="${nodes//[[:space:]]/}"
ways="${ways//[[:space:]]/}"
if [[ ! "$nodes" =~ ^[0-9]+$ || ! "$ways" =~ ^[0-9]+$ ]]; then
  fail "could not read object counts (nodes='${nodes}', ways='${ways}')"
fi
# Ein leerer Ausschnitt ist ein Abbruch: eine Bbox ueber Meer oder neben der
# Quelle darf nie als gueltiges Artefakt enden.
(( nodes > 0 )) || fail "extract contains no nodes — check bbox: ${BBOX}"
(( ways > 0 )) || fail "extract contains no ways — check bbox: ${BBOX}"

box="$(osm fileinfo -g header.boxes /work/art/ausschnitt.osm.pbf)" || fail "could not read the header of the extract"
box="${box//[[:space:]()]/}"
IFS=, read -r bw bs be bn _ <<< "$box"
IFS=, read -r rw rs re rn _ <<< "$BBOX"
same() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a != "" && a + 0 == b + 0) }'; }
if ! same "$bw" "$rw" || ! same "$bs" "$rs" || ! same "$be" "$re" || ! same "$bn" "$rn"; then
  fail "extract header bbox (${box:-none}) does not match the requested bbox (${BBOX})"
fi

ts="$(osm fileinfo -g header.option.osmosis_replication_timestamp /work/art/ausschnitt.osm.pbf)" || fail "could not read the header of the extract"
ts="${ts//[[:space:]]/}"
[[ "$ts" == "$DATA_TIMESTAMP" ]] || fail "extract lost the data timestamp (header has '${ts}', expected '${DATA_TIMESTAMP}')"

bytes="$(wc -c < "$OUT" | tr -d '[:space:]')"
sha="$(sha256sum "$OUT" | awk '{ print $1 }')"
echo "extract: ${nodes} nodes, ${ways} ways, ${bytes} bytes, sha256 ${sha}"

{
  echo "nodes=${nodes}"
  echo "ways=${ways}"
  echo "pbf_bytes=${bytes}"
  echo "pbf_sha256=${sha}"
} >> "$GITHUB_OUTPUT"
