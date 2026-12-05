#!/usr/bin/env bash
# scripts/osm-extract-fetch.sh — Schritt "Fetch source" in osm-extract.yml
#
# Holt die Quell-PBF (Download oder Datei aus dem Repo), prueft Pruefsummen und
# liest den Datenstand (osmosis_replication_timestamp) aus dem Header.
#
# Eingabe (Umgebung):
#   URL            aufgeloeste Download-URL; leer bei SOURCE_PATH
#   SOURCE_PATH    PBF im Repo (vom plan-Schritt bereits geprueft)
#   SOURCE_SHA256  erwartete sha256 der Quelle; darf leer sein
#   OSMIUM_IMAGE   Image mit osmium (name:tag@sha256:...)
#   WORK_DIR       Arbeitsverzeichnis; die Quelle landet in $WORK_DIR/source.osm.pbf
#   GITHUB_OUTPUT  Ausgabedatei
# Ausgabe: source_sha256, data_timestamp
# Tests:   tests/shell/osm-extract-fetch.bats
#
# Die sha256 gilt fuer BEIDE Quellformen. Eine Datei aus dem Repo ist nicht
# vertrauenswuerdiger als ein Download: wer sie austauscht, aendert, was das
# Atom veroeffentlicht.
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

URL="${URL:-}"
SOURCE_PATH="${SOURCE_PATH:-}"
SOURCE_SHA256="${SOURCE_SHA256:-}"
: "${OSMIUM_IMAGE:?OSMIUM_IMAGE is required}"
: "${WORK_DIR:?WORK_DIR is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

mkdir -p "$WORK_DIR"
SRC="$WORK_DIR/source.osm.pbf"

if [[ -n "$URL" ]]; then
  # Obergrenze 4 GiB (Deutschland ist rund 4 GB; ein groesserer Bestand ist ein
  # Fehler, kein Auftrag). Haengt der Transfer, bricht --speed-limit ab; die
  # Wiederholung schluckt kurze Ausfaelle des Spiegels. Umleitungen nur auf https.
  # Vorab-Probe: ein abgelaufener Stand scheitert sofort und klar, statt erst
  # nach den Wiederholungen von --retry-all-errors (die auch 404 erneut versuchen).
  head_code="$(curl -sSIL --head --globoff --proto '=https' --proto-redir '=https' \
    --max-time 60 -o /dev/null -w '%{http_code}' "$URL" || true)"
  if [[ "$head_code" == "404" ]]; then
    fail "source not found: ${URL} — Geofabrik keeps monthly snapshots for about three months; yearly snapshots (YY0101) stay"
  fi

  rc=0
  curl -fSL --globoff --proto '=https' --proto-redir '=https' \
    --max-filesize 4294967296 \
    --retry 5 --retry-all-errors --retry-delay 15 \
    --speed-limit 10240 --speed-time 120 \
    -o "$SRC" "$URL" || rc=$?
  case "$rc" in
    0) ;;
    22) fail "source not found: ${URL} — Geofabrik keeps monthly snapshots for about three months; yearly snapshots (YY0101) stay" ;;
    63) fail "source exceeds the size limit of 4 GiB: ${URL}" ;;
    *) fail "download failed (curl exit ${rc}): ${URL}" ;;
  esac

  # .md5 gibt es bei Geofabrik erst fuer Dateien ab 2026; 404 ist daher kein Fehler.
  code="$(curl -sSL --globoff --proto '=https' --proto-redir '=https' \
    --max-filesize 4096 --max-time 60 \
    -o "$WORK_DIR/source.md5" -w '%{http_code}' "${URL}.md5")" \
    || fail "could not fetch ${URL}.md5"
  case "$code" in
    200)
      want_md5="$(awk 'NR == 1 { print $1 }' "$WORK_DIR/source.md5")"
      if [[ ! "$want_md5" =~ ^[0-9a-f]{32}$ ]]; then
        fail "md5 file ${URL}.md5 is not a checksum"
      fi
      got_md5="$(md5sum "$SRC" | awk '{ print $1 }')"
      if [[ "$got_md5" != "$want_md5" ]]; then
        fail "md5 mismatch for ${URL}: expected ${want_md5}, got ${got_md5}"
      fi
      echo "md5 verified: ${got_md5}"
      ;;
    404)
      echo "::notice::no ${URL}.md5 published (Geofabrik has them only for files from 2026 on); skipping md5 check"
      ;;
    *)
      fail "fetching ${URL}.md5 failed: HTTP ${code}"
      ;;
  esac
else
  cp -- "$SOURCE_PATH" "$SRC"
fi

if [[ -n "$URL" && -z "$SOURCE_SHA256" ]]; then
  echo "::notice::source_sha256 not set: only the md5 from the same server was checked (no independent pin)"
fi

got_sha="$(sha256sum "$SRC" | awk '{ print $1 }')"
if [[ -n "$SOURCE_SHA256" && "$got_sha" != "$SOURCE_SHA256" ]]; then
  fail "sha256 mismatch: expected ${SOURCE_SHA256}, got ${got_sha}"
fi
echo "source sha256: ${got_sha}"

# Datenstand aus dem Header. osmium laeuft als Container unter dem Benutzer des
# Runners, die Quelle ist nur lesend eingehaengt.
ts="$(docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges \
  --user "$(id -u):$(id -g)" --entrypoint osmium \
  -v "$WORK_DIR:/in:ro" "$OSMIUM_IMAGE" \
  fileinfo -g header.option.osmosis_replication_timestamp /in/source.osm.pbf)" \
  || fail "could not read the header of the source with osmium"
ts="${ts//[[:space:]]/}"
[[ -n "$ts" ]] || fail "source has no osmosis_replication_timestamp in its header — not a Geofabrik snapshot?"
if [[ ! "$ts" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]]; then
  fail "unexpected timestamp in source header: ${ts}"
fi
echo "data timestamp: ${ts}"

{
  echo "source_sha256=${got_sha}"
  echo "data_timestamp=${ts}"
} >> "$GITHUB_OUTPUT"
