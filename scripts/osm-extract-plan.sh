#!/usr/bin/env bash
# scripts/osm-extract-plan.sh — Schritt "Plan" in osm-extract.yml
#
# Prueft alle Eingaben und leitet Datum, URL und Ziel ab. Kein Netz, kein
# Docker: scheitert eine Eingabe, bricht der Lauf ab, BEVOR ein Byte geladen
# wird. Geschrieben wird erst am Ende, ein Abbruch hinterlaesst also nichts
# in $GITHUB_OUTPUT.
#
# Eingabe (Umgebung):
#   SOURCE_URL     HTTPS-URL mit {date}; leer bei SOURCE_PATH
#   SOURCE_PATH    PBF im aufrufenden Repo (relativ zur Wurzel = Arbeitsverzeichnis)
#   DATA_DATE      YYMMDD; leer = Jahresstand YY0101 des laufenden Jahres (UTC)
#   SOURCE_SHA256  erwartete sha256 der Quelle; leer = keine Vorgabe
#   BBOX           West,Sued,Ost,Nord in Dezimalgrad
#   ARTIFACT_NAME  Paketpfad unter ghcr.io/<owner>/
#   OSMIUM_IMAGE and optional ORAS_IMAGE must be pinned by tag and digest.
#   REPO_OWNER     Eigentuemer des aufrufenden Repos
#   GITHUB_OUTPUT  Ausgabedatei
# Ausgabe: date, tag, url, source_label, image
# Tests:   tests/shell/osm-extract-plan.bats
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

SOURCE_URL="${SOURCE_URL:-}"
SOURCE_PATH="${SOURCE_PATH:-}"
DATA_DATE="${DATA_DATE:-}"
SOURCE_SHA256="${SOURCE_SHA256:-}"
: "${BBOX:?BBOX is required}"
: "${ARTIFACT_NAME:?ARTIFACT_NAME is required}"
: "${OSMIUM_IMAGE:?OSMIUM_IMAGE is required}"
: "${REPO_OWNER:?REPO_OWNER is required}"
: "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"

# --- Quelle: genau eine von beiden --------------------------------------------
if [[ -n "$SOURCE_URL" && -n "$SOURCE_PATH" ]] || [[ -z "$SOURCE_URL" && -z "$SOURCE_PATH" ]]; then
  fail "exactly one of source_url and source_path must be set"
fi

# --- Datum --------------------------------------------------------------------
if [[ -z "$DATA_DATE" ]]; then
  DATA_DATE="$(date -u +%y)0101"
fi
if [[ ! "$DATA_DATE" =~ ^[0-9]{2}(0[1-9]|1[0-2])(0[1-9]|[12][0-9]|3[01])$ ]]; then
  fail "data_date must be YYMMDD (e.g. 260101), got: ${DATA_DATE}"
fi

# --- Quelle: URL oder Repo-Datei ------------------------------------------------
url=""
source_label=""
if [[ -n "$SOURCE_URL" ]]; then
  [[ "$SOURCE_URL" == https://* ]] || fail "source_url must start with https://"
  [[ "$SOURCE_URL" != *[[:space:]]* ]] || fail "source_url must not contain whitespace"
  [[ "$SOURCE_URL" == *"{date}"* ]] || fail "source_url must contain {date} (replaced by data_date)"
  # Ausser dem Platzhalter keine Zeichen, die curl als Glob oder Userinfo liest.
  rest="${SOURCE_URL//\{date\}/}"
  [[ "$rest" != *[@\[\]{}]* ]] || fail "source_url must not contain @, [, ], { or } (besides the {date} placeholder)"
  url="${SOURCE_URL//\{date\}/$DATA_DATE}"
  source_label="$url"
else
  # Enge Zeichenmenge: der Wert landet in $GITHUB_OUTPUT (source_label) und als
  # Argument von cp. Zeilenumbruch, Leerzeichen und fuehrender Strich scheiden aus.
  if [[ ! "$SOURCE_PATH" =~ ^[A-Za-z0-9._/-]+$ || "$SOURCE_PATH" == -* ]]; then
    fail "source_path may only contain A-Z a-z 0-9 . _ / - and must not start with -"
  fi
  # Syntaktisch: absolut oder ein ..-Segment gilt als ausserhalb.
  if [[ "$SOURCE_PATH" == /* || "$SOURCE_PATH" =~ (^|/)\.\.(/|$) ]]; then
    fail "source_path must stay inside the repository: ${SOURCE_PATH}"
  fi
  [[ "$SOURCE_PATH" == *.osm.pbf ]] || fail "source_path must end in .osm.pbf: ${SOURCE_PATH}"
  [[ -e "$SOURCE_PATH" || -L "$SOURCE_PATH" ]] || fail "source_path not found: ${SOURCE_PATH}"
  # Physisch: ein Symlink (auf die Datei oder auf ein Verzeichnis davor) kann
  # aus dem Checkout hinaus zeigen. Das Atom veroeffentlicht nichts von dort.
  root="$(pwd -P)"
  dir="$(cd "$(dirname "$SOURCE_PATH")" && pwd -P)"
  if [[ -L "$SOURCE_PATH" || "$dir/" != "$root/"* ]]; then
    fail "source_path must stay inside the repository (no symlinks): ${SOURCE_PATH}"
  fi
  [[ -f "$SOURCE_PATH" ]] || fail "source_path not found: ${SOURCE_PATH}"
  source_label="repo:${SOURCE_PATH}"
fi

# --- Pruefsumme -----------------------------------------------------------------
if [[ ! "$SOURCE_SHA256" =~ ^([0-9a-f]{64})?$ ]]; then
  fail "source_sha256 must be 64 lowercase hex characters (or empty)"
fi

# --- Bbox -----------------------------------------------------------------------
# Der GANZE Wert muss passen: `read` liest nur die erste Zeile, ein Rest nach
# einem Zeilenumbruch wuerde sonst unbemerkt in Ausgabe und Annotation landen.
n='-?[0-9]+(\.[0-9]+)?'
if [[ ! "$BBOX" =~ ^${n},${n},${n},${n}$ ]]; then
  fail "bbox must be W,S,E,N in decimal degrees, got: ${BBOX}"
fi
IFS=, read -r west south east north <<< "$BBOX"
lt() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a < b) }'; }
abs_le() { awk -v a="$1" -v b="$2" 'BEGIN { if (a < 0) a = -a; exit !(a <= b) }'; }
if ! abs_le "$south" 90 || ! abs_le "$north" 90; then
  fail "bbox latitude out of range (-90..90): ${BBOX}"
fi
if ! abs_le "$west" 180 || ! abs_le "$east" 180; then
  fail "bbox longitude out of range (-180..180): ${BBOX}"
fi
lt "$west" "$east" || fail "bbox: west must be less than east: ${BBOX}"
lt "$south" "$north" || fail "bbox: south must be less than north: ${BBOX}"

# --- Ziel -----------------------------------------------------------------------
name_part='[a-z0-9]+([._-][a-z0-9]+)*'
if [[ ! "$ARTIFACT_NAME" =~ ^${name_part}(/${name_part})*$ ]]; then
  fail "artifact_name must be lowercase path segments like 'repo/osm-name', got: ${ARTIFACT_NAME}"
fi
owner="$(printf '%s' "$REPO_OWNER" | tr '[:upper:]' '[:lower:]')"
image="ghcr.io/${owner}/${ARTIFACT_NAME}"

# --- Image-Pins -----------------------------------------------------------------
pin='^[^[:space:]@]+:[^[:space:]@:]+@sha256:[0-9a-f]{64}$'
for pair in "osmium_image:${OSMIUM_IMAGE}" "oras_image:${ORAS_IMAGE:-}"; do
  [[ "$pair" != oras_image: ]] || continue
  if [[ ! "${pair#*:}" =~ $pin ]]; then
    fail "${pair%%:*} must be pinned as name:tag@sha256:<64 hex>, got: ${pair#*:}"
  fi
done

{
  echo "date=${DATA_DATE}"
  echo "tag=${DATA_DATE}"
  echo "url=${url}"
  echo "source_label=${source_label}"
  echo "image=${image}"
} >> "$GITHUB_OUTPUT"
echo "Plan: ${source_label} -> ${image}:${DATA_DATE}"
