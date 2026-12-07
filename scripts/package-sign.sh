#!/usr/bin/env bash
# scripts/package-sign.sh — Schritt "Signieren" in package.yml
#
# Signiert die drei Digests eines Pakets (SUBJECTS) mit cosign, keyless oder mit
# einem SOPS-verschluesselten Schluessel, und belegt danach je Digest, dass ein
# Sigstore-Bundle als Referrer haengt. Ohne Bundle bricht das Skript ab: ein
# Paket ohne Signatur waere endgueltig (NoBundle).
#
# Eingabe (Umgebung):
#   PACKAGE_API     muss 1 sein
#   MODE            keyless | key
#   CHECK_TOKEN     wie im Waechter (1 nur in den Jobs guard und sign-keyless)
#   VISIBILITY, PRIVATE   Waechter-Variablen, siehe package-guard.sh. ID_TOKEN_URL des
#                   Waechters leitet das Skript selbst aus ACTIONS_ID_TOKEN_REQUEST_URL ab.
#   SUBJECTS        genau drei Zeilen ref@sha256:<64 hex>
#   ORAS_IMAGE      Image mit oras, name:tag@sha256:<64 hex>
#   REGISTRY_USER, REGISTRY_TOKEN   Zugang zur Registry
#   keyless: CATALOG_SHA (needs.guard.outputs.catalog_sha),
#            ACTIONS_ID_TOKEN_REQUEST_URL, ACTIONS_ID_TOKEN_REQUEST_TOKEN
#   BUNDLE_RETRY_STEP   Sekunden je Versuch beim Bundle-Nachweis (Standard 2), fuer Tests
#   key:     KEY_FILE (SOPS-verschluesselter Schluessel), SOPS_IMAGE (name:tag@sha256:...),
#            SOPS_AGE_KEY, SIGNING_CONFIG (configs/sigstore/signing-config-key.json)
# Tests: tests/shell/package-sign.bats
#
# Die GHCR-Anmeldung fuer cosign macht der Workflow vorher.
#
# Geheimnisse: Der private Schluessel, das OIDC-Token, REGISTRY_TOKEN und SOPS_AGE_KEY
# stehen nie in Argumenten, nie in einer Ausgabe und nie in einer Datei. Der Schluessel
# wandert aus dem sops-Container in eine Variable und von dort ueber die Umgebung
# (env://) zu cosign. Das Token der Anfrage geht ueber eine curl-Konfiguration auf
# stdin, die Registry-Zugangsdaten per --password-stdin. Meldungen enthalten keine
# Rohwerte, und der Trace bleibt aus. Der Schluessel wird nach dem Signieren geleert.
#
# Umgebung der Kindprozesse: cosign bekommt im keyless-Modus Request-Token und -URL (der
# GitHub-Provider schaltet sich sonst ab, cosign wartet auf einen Device-Flow), im Schluessel-
# modus keines von beiden; REGISTRY_TOKEN und SOPS_AGE_KEY sieht cosign nie. Der Waechter,
# curl und der sops-Container sehen keine fremden Geheimnisse.
# Hier-Strings tragen nie ein Geheimnis (aeltere bash legen dafuer Dateien an).
set +x
set -euo pipefail

fail() { echo "::error::$*" >&2; exit 1; }

[[ "${PACKAGE_API:-}" == "1" ]] || fail "PACKAGE_API must be 1"

# --- Waechter: mit dem CHECK_TOKEN des Aufrufers, ohne Geheimnisse in dessen Umgebung
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
env -u REGISTRY_TOKEN -u SOPS_AGE_KEY -u ACTIONS_ID_TOKEN_REQUEST_TOKEN \
  ID_TOKEN_URL="${ACTIONS_ID_TOKEN_REQUEST_URL-}" bash "$here/package-guard.sh"

: "${ORAS_IMAGE:?ORAS_IMAGE is required}"
: "${REGISTRY_USER:?REGISTRY_USER is required}"
: "${REGISTRY_TOKEN:?REGISTRY_TOKEN is required}"

image_re='^[A-Za-z0-9][A-Za-z0-9._/:-]*:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$'
subject_re='^[a-z0-9][A-Za-z0-9._/:-]*@sha256:[0-9a-f]{64}$'
BUNDLE_TYPE="application/vnd.dev.sigstore.bundle.v0.3+json"

[[ "$ORAS_IMAGE" =~ $image_re ]] || fail "ORAS_IMAGE must be name:tag@sha256:<64 hex>"
retry_step="${BUNDLE_RETRY_STEP:-2}"
[[ "$retry_step" =~ ^[0-9]+$ ]] || fail "BUNDLE_RETRY_STEP must be a number"

# --- Subjects: genau drei, verschieden, jede ref@sha256:... ----------------------
subjects_msg="SUBJECTS must be exactly three distinct lines of ref@sha256:<64 hex>"
[[ -n "${SUBJECTS:-}" ]] || fail "$subjects_msg"
subjects=()
subjects_text="${SUBJECTS%$'\n'}"
while IFS= read -r line || [[ -n "$line" ]]; do
  subjects+=("$line")
done <<<"$subjects_text"
[[ "${#subjects[@]}" -eq 3 ]] || fail "$subjects_msg"
for s in "${subjects[@]}"; do
  [[ "$s" =~ $subject_re ]] || fail "$subjects_msg"
done
[[ "${subjects[0]}" != "${subjects[1]}" && "${subjects[0]}" != "${subjects[2]}" && "${subjects[1]}" != "${subjects[2]}" ]] \
  || fail "$subjects_msg"

# cosign sieht weder das Registry-Token noch den age-Schluessel noch ein fremdes OIDC-Token.
# keyless: Request-Token und -URL bleiben, der GitHub-Provider holt damit das Token fuer Fulcio.
cosign_keyless() { env -u REGISTRY_TOKEN -u SOPS_AGE_KEY -u SIGSTORE_ID_TOKEN cosign "$@"; }
# key: kein Weg zu Fulcio, auch wenn der Aufrufer id-token gewaehrt.
cosign_key() {
  env -u REGISTRY_TOKEN -u SOPS_AGE_KEY -u SIGSTORE_ID_TOKEN \
    -u ACTIONS_ID_TOKEN_REQUEST_TOKEN -u ACTIONS_ID_TOKEN_REQUEST_URL cosign "$@"
}

# --- keyless: OIDC-Claims pruefen, bevor cosign irgendetwas signiert --------------
# Der Token wird nur geholt, um seinen Payload lokal zu lesen (base64url, kein Netz).
# job_workflow_sha belegt, dass die Skripte vom Commit des aufgerufenen package.yml
# stammen; repository_visibility gilt zum Zeitpunkt des Laufs und nicht, wie die
# Sichtbarkeit aus der Ereignis-Nutzlast, zum Zeitpunkt des Ereignisses (Re-run).
fetch_oidc_claims() {
  local url sep resp token payload pad
  [[ "${CATALOG_SHA:-}" =~ ^[0-9a-f]{40}$ ]] || fail "CATALOG_SHA must be a 40 digit commit hash"
  url="${ACTIONS_ID_TOKEN_REQUEST_URL:-}"
  [[ "$url" == https://* ]] || fail "no https OIDC token request URL"
  [[ "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" =~ ^[A-Za-z0-9._~+/=-]+$ ]] || fail "no OIDC token request token"
  sep='?'; [[ "$url" == *\?* ]] && sep='&'
  # Der Bearer-Header kommt ueber eine curl-Konfiguration auf stdin, nicht ueber Argumente.
  resp="$(printf 'header = "Authorization: bearer %s"\n' "$ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
    | env -u REGISTRY_TOKEN curl -fsS --max-time 30 --config - "${url}${sep}audience=sigstore" 2>/dev/null)" \
    || fail "could not fetch the OIDC token"
  token="$(printf '%s' "$resp" | jq -er '.value' 2>/dev/null)" || fail "OIDC answer has no token"
  resp=''
  [[ "$token" =~ ^[A-Za-z0-9_-]+\.([A-Za-z0-9_-]+)\.[A-Za-z0-9_-]*$ ]] || fail "OIDC token is malformed"
  payload="${BASH_REMATCH[1]}"
  token=''
  payload="${payload//-/+}"; payload="${payload//_//}"
  pad=$(( (4 - ${#payload} % 4) % 4 ))
  case "$pad" in 1) payload+='=' ;; 2) payload+='==' ;; 3) fail "OIDC token is malformed" ;; esac
  claims="$(printf '%s' "$payload" | base64 -d 2>/dev/null)" || fail "OIDC token is malformed"
  printf '%s' "$claims" | jq -e 'type == "object"' >/dev/null 2>&1 || fail "OIDC token is malformed"
}

if [[ "$MODE" == keyless ]]; then
  claims=''
  fetch_oidc_claims
  visibility="$(printf '%s' "$claims" | jq -r '.repository_visibility // empty | strings')" || fail "OIDC token is malformed"
  [[ "$visibility" == "public" ]] || fail "keyless nur für öffentliche Repos (OIDC)"
  workflow_sha="$(printf '%s' "$claims" | jq -r '.job_workflow_sha // empty | strings')" || fail "OIDC token is malformed"
  [[ -n "$workflow_sha" && "$workflow_sha" == "$CATALOG_SHA" ]] \
    || fail "Skripte stammen nicht vom Commit des aufgerufenen package.yml"
  claims=''

  for s in "${subjects[@]}"; do
    cosign_keyless sign --yes "$s" || fail "cosign sign failed"
  done
else
  # --- key: Schluessel aus SOPS nur im Speicher ---------------------------------
  : "${KEY_FILE:?KEY_FILE is required}"
  : "${SOPS_IMAGE:?SOPS_IMAGE is required}"
  : "${SOPS_AGE_KEY:?SOPS_AGE_KEY is required}"
  : "${SIGNING_CONFIG:?SIGNING_CONFIG is required}"
  [[ -f "$KEY_FILE" ]] || fail "KEY_FILE does not exist"
  [[ -f "$SIGNING_CONFIG" ]] || fail "SIGNING_CONFIG does not exist"
  # Ob cosign Rekor anspricht, entscheidet allein der Inhalt der Datei.
  jq -e '.rekorTlogUrls == [] and (.tsaUrls | length) == 1' "$SIGNING_CONFIG" >/dev/null 2>&1 \
    || fail "SIGNING_CONFIG must have no Rekor and exactly one TSA"
  [[ "$SOPS_IMAGE" =~ $image_re ]] || fail "SOPS_IMAGE must be name:tag@sha256:<64 hex>"

  key_dir="$(cd "$(dirname "$KEY_FILE")" && pwd)"
  key_name="$(basename "$KEY_FILE")"
  # -e SOPS_AGE_KEY ohne Wert: der Container erbt ihn aus der Umgebung, er steht in keinem Argument.
  # stderr bleibt weg, damit auch ein Fehlerpfad von sops nichts Geheimes ausgeben kann.
  # Der Pull steht allein, damit ein Pull-Fehler nicht wie ein Entschluesselungsfehler aussieht.
  docker pull -q "$SOPS_IMAGE" >/dev/null 2>&1 </dev/null || fail "could not pull the sops image"
  # Der Dateiname geht mit ./ an sops, damit ein Name mit fuehrendem - nie als Option gilt.
  COSIGN_PRIVATE_KEY="$(env -u REGISTRY_TOKEN -u ACTIONS_ID_TOKEN_REQUEST_TOKEN \
    docker run --rm -i -e SOPS_AGE_KEY --user "$(id -u):$(id -g)" \
    -v "$key_dir:/workspace:ro" -w /workspace "$SOPS_IMAGE" \
    decrypt --input-type json --output-type binary "./$key_name" 2>/dev/null </dev/null)" \
    || fail "could not decrypt the signing key"
  unset SOPS_AGE_KEY
  [[ -n "$COSIGN_PRIVATE_KEY" ]] || fail "decrypted signing key is empty"
  export COSIGN_PRIVATE_KEY
  export COSIGN_PASSWORD=

  for s in "${subjects[@]}"; do
    cosign_key sign --yes --key env://COSIGN_PRIVATE_KEY --signing-config "$SIGNING_CONFIG" "$s" \
      || fail "cosign sign failed"
  done
  unset COSIGN_PRIVATE_KEY COSIGN_PASSWORD
fi

# --- Bundle-Nachweis: je Subject mindestens ein Sigstore-Bundle als Referrer ---------
# oras discover liest die Referrers-API und faellt auf das Tag-Schema zurueck (GHCR
# beantwortet die API mit 404); der Typ wird zusaetzlich am Ergebnis geprueft, falls
# ein Filter nicht greift. oras v1.4 liefert `.referrers`, aeltere Fassungen `.manifests`.
# Der Tag eines frisch geschriebenen Bundles kann einen Moment nicht lesbar sein: bis zu
# fuenf Versuche mit wachsender Pause (Muster docker-build.yml, Manifest-Liste), danach
# gilt die Ablehnung. Der Nachweis belegt, dass ein Bundle haengt, nicht dass es gueltig
# ist oder aus diesem Lauf stammt; die Gueltigkeit prueft cosign verify im Test.
oras_auth() {
  printf '%s' "$REGISTRY_TOKEN" | env -u ACTIONS_ID_TOKEN_REQUEST_TOKEN -u COSIGN_PRIVATE_KEY \
    docker run --rm -i --user "$(id -u):$(id -g)" \
    "$ORAS_IMAGE" "$@" --username "$REGISTRY_USER" --password-stdin
}

for s in "${subjects[@]}"; do
  reason=""
  found_bundle=0
  for attempt in 1 2 3 4 5; do
    if found="$(oras_auth discover --artifact-type "$BUNDLE_TYPE" --format json "$s")"; then
      if printf '%s' "$found" | jq -e --arg t "$BUNDLE_TYPE" \
        '[(.referrers // .manifests // [])[] | select(.artifactType == $t)] | length >= 1' >/dev/null 2>&1; then
        found_bundle=1
        break
      fi
      reason="Bundle fehlt (NoBundle wäre endgültig)"
    else
      reason="oras discover failed"
    fi
    [[ "$attempt" -lt 5 ]] || break
    echo "::notice::bundle referrer not readable yet (attempt $attempt), retrying"
    sleep $(( attempt * retry_step ))
  done
  [[ "$found_bundle" -eq 1 ]] || fail "$reason"
done

echo "signed ${#subjects[@]} subjects (${MODE})"
