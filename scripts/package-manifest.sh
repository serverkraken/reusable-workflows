#!/usr/bin/env bash
# scripts/package-manifest.sh — Schritte "Manifest pruefen" und "Digests einsetzen" in package.yml
#
# check: prueft das Manifest-Template gegen Tag und Paketidentitaet und schreibt
#        version=<X.Y.Z> und workload_kind=<identity.workloadKind>.
# fill:  prueft wie check, ersetzt dann die Platzhalter <GAME_DIGEST> und <ADAPTER_DIGEST>
#        textuell durch die Digests und prueft das Ergebnis. OUT entsteht erst, wenn alles stimmt.
#
# Nur auf das Template anwenden, nie auf ein bereits gefuelltes Manifest.
#
# Eingabe (Umgebung):
#   PACKAGE_API       muss 1 sein
#   MANIFEST          Pfad zu package.yaml (Template mit Platzhaltern)
#   TAG               Release-Tag vX.Y.Z
#   GAME              erwartetes identity.game
#   PREFIX            ghcr.io/<owner>/<...>, Praefix von game- und adapter-Image
#   YQ_IMAGE          Image mit yq, name:tag@sha256:<64 hex> (Eingabe yq_image aus package.yml)
#   GITHUB_OUTPUT     Ausgabedatei (nur check)
#   GAME_DIGEST, ADAPTER_DIGEST   nur fill: je sha256:<64 hex>
#   OUT               nur fill: Zieldatei
# Ausgabe: version=<X.Y.Z>, workload_kind=<Name> (check)
# Tests:   tests/shell/package-manifest.bats
#
# Das Manifest wird genau einmal per yq in JSON gewandelt; alles Weitere prueft jq.
# fill ersetzt textuell mit sed (jedes Vorkommen, Flag g). Die Nachpruefung zaehlt
# die eingesetzten Digests (je genau einmal); Escape-Schreibweisen erkennt sie nicht.
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

[[ "${PACKAGE_API:-}" == "1" ]] || fail "PACKAGE_API must be 1 (got '${PACKAGE_API:-}')"

: "${MANIFEST:?MANIFEST is required}"
: "${TAG:?TAG is required}"
: "${GAME:?GAME is required}"
: "${PREFIX:?PREFIX is required}"
: "${YQ_IMAGE:?YQ_IMAGE is required}"

tag_re='^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'
digest_re='^sha256:[0-9a-f]{64}$'

# Anzahl der Vorkommen von $2 in $1 (Literal, ohne Glob-Deutung).
count_of() {
  local s="$1" n="$2" rest
  rest="${s//"$n"/}"
  echo $(( (${#s} - ${#rest}) / ${#n} ))
}

# Prueft das Manifest; setzt version.
validate() {
  [[ "$TAG" =~ $tag_re ]] || fail "TAG '$TAG' is not a plain release tag vX.Y.Z (no prerelease, no moving tag)"
  version="${TAG#v}"

  [[ -f "$MANIFEST" ]] || fail "MANIFEST '$MANIFEST' does not exist"
  local mdir mbase json game_ref adapter_ref
  mdir="$(cd "$(dirname "$MANIFEST")" && pwd)"
  mbase="$(basename "$MANIFEST")"
  # Read-only, ohne Netz, ohne Capabilities: das fremde Image liest nur diese Datei.
  json="$(docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges \
    -v "$mdir:/in:ro" -w /in "$YQ_IMAGE" -o=json '.' "$mbase")" \
    || fail "yq could not read $MANIFEST"

  [[ "$(jq -r '.identity.game' <<<"$json")" == "$GAME" ]] \
    || fail "identity.game must be '$GAME'"
  [[ "$(jq -r '.identity.version' <<<"$json")" == "$version" ]] \
    || fail "identity.version must be '$version' (the tag without v)"
  # Pflicht im Kern; die Zusammenfassung setzt den Wert in den PackageVersion-Schnipsel.
  # Hier nur die Form (ein Name in CamelCase), die erlaubten Werte prueft der Kern.
  workload_kind="$(jq -r '.identity.workloadKind | if type == "string" then . else "" end' <<<"$json")"
  [[ "$workload_kind" =~ ^[A-Z][A-Za-z]{1,62}$ ]] \
    || fail "identity.workloadKind must be set to a kind name such as GameServer"
  [[ "$(jq '.images | length' <<<"$json")" == 2 ]] \
    || fail "images must have exactly 2 entries"

  game_ref="${PREFIX}/game@<GAME_DIGEST>"
  adapter_ref="${PREFIX}/adapter@<ADAPTER_DIGEST>"
  jq -e --arg r "$game_ref" \
    '.images | any(.name == "server" and .role == "server" and .ref == $r)' <<<"$json" >/dev/null \
    || fail "images: server entry must be name=server, role=server, ref=$game_ref"
  jq -e --arg r "$adapter_ref" \
    '.images | any(.name == "adapter" and .role == "adapter" and .ref == $r)' <<<"$json" >/dev/null \
    || fail "images: adapter entry must be name=adapter, role=adapter, ref=$adapter_ref"
}

case "${1:-}" in
  check)
    : "${GITHUB_OUTPUT:?GITHUB_OUTPUT is required}"
    validate
    {
      echo "version=${version}"
      echo "workload_kind=${workload_kind}"
    } >> "$GITHUB_OUTPUT"
    ;;
  fill)
    : "${GAME_DIGEST:?GAME_DIGEST is required}"
    : "${ADAPTER_DIGEST:?ADAPTER_DIGEST is required}"
    : "${OUT:?OUT is required}"
    [[ "$GAME_DIGEST" =~ $digest_re ]] || fail "GAME_DIGEST is not sha256:<64 hex>"
    [[ "$ADAPTER_DIGEST" =~ $digest_re ]] || fail "ADAPTER_DIGEST is not sha256:<64 hex>"

    validate

    # Erst in eine Temp-Datei schreiben; OUT entsteht nur, wenn alle Pruefungen halten.
    tmp_out="${OUT}.partial.$$"
    trap 'rm -f "$tmp_out"' EXIT
    sed -e "s|<GAME_DIGEST>|${GAME_DIGEST}|g" \
        -e "s|<ADAPTER_DIGEST>|${ADAPTER_DIGEST}|g" \
        "$MANIFEST" > "$tmp_out"

    filled="$(cat "$tmp_out")"
    [[ "$(count_of "$filled" "game@${GAME_DIGEST}")" == 1 ]] \
      || fail "game digest must appear exactly once"
    [[ "$(count_of "$filled" "adapter@${ADAPTER_DIGEST}")" == 1 ]] \
      || fail "adapter digest must appear exactly once"

    mv "$tmp_out" "$OUT"
    ;;
  *)
    fail "usage: package-manifest.sh check|fill"
    ;;
esac
