#!/usr/bin/env bash
# Prüft die Eingabe private_go_repos der Go-Atome (test-go, lint-go) und bereitet sie für den Token-Schritt auf.
#
# Eingaben (Umgebung):
#   REPOS        JSON-Liste von Repo-Namen in der Org serverkraken, z. B. '["arena"]'; '[]' heißt: kein privater Zugang
#   CLIENT_ID    secrets.release_please_app_client_id
#   PRIVATE_KEY  secrets.release_please_app_private_key
#
# Ausgabe (key=value, für $GITHUB_OUTPUT):
#   enabled=true|false
#   repositories=<kommagetrennt>              für actions/create-github-app-token
#   goprivate=github.com/serverkraken/<repo>,… für GOPRIVATE, je Repo, nicht die ganze Org
set -euo pipefail

if ! jq -e 'type == "array"' >/dev/null 2>&1 <<<"${REPOS:-}"; then
  echo "::error::private_go_repos must be a JSON array of repository names, got: ${REPOS:-}" >&2
  exit 1
fi
if [[ "$(jq 'length' <<<"$REPOS")" -eq 0 ]]; then
  echo "enabled=false"
  exit 0
fi
# Nur Namen in der Org: kein Schrägstrich, kein Pfad, kein Leerzeichen. So kann das Token nie ein fremdes Repo lesen.
if ! jq -e 'all(.[]; type == "string" and test("^[A-Za-z0-9][A-Za-z0-9._-]*$"))' >/dev/null <<<"$REPOS"; then
  echo "::error::private_go_repos must list bare repository names in serverkraken (no owner, no path), got: ${REPOS}" >&2
  exit 1
fi
if [[ -z "${CLIENT_ID:-}" || -z "${PRIVATE_KEY:-}" ]]; then
  echo "::error::private_go_repos is set, but the secrets release_please_app_client_id and release_please_app_private_key are missing — pass them (secrets: inherit)" >&2
  exit 1
fi
echo "enabled=true"
echo "repositories=$(jq -r 'join(",")' <<<"$REPOS")"
echo "goprivate=$(jq -r 'map("github.com/serverkraken/" + .) | join(",")' <<<"$REPOS")"
