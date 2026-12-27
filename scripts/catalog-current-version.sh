#!/usr/bin/env bash
# Emit GitHub-output-compatible current catalog version fields.
#
# current_version is the floating major (for example v5).
# current_minor is the latest reachable patch tag (for example v5.9.0).

set -euo pipefail

if [[ -n "${CATALOG_ROOT:-}" ]]; then
  repo_root="$CATALOG_ROOT"
else
  repo_root="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
fi

# "Keine Release-Tags" und "git konnte nicht antworten" sind zwei verschiedene
# Dinge, und frueher fielen beide auf v0.0.0 (Audit I-11). Gemessen lieferten
# ein Verzeichnis ohne Repository und ein unlesbares Verzeichnis jeweils
# `current_version=v0` mit rc=0 - ununterscheidbar vom Katalog vor seinem
# ersten Release. Der Sweep leitet daraus ab, auf welchem Major die Adopter
# stehen sollten; mit v0 gilt jedes Repo als veraltet.
if ! git -C "$repo_root" rev-parse --git-dir >/dev/null 2>&1; then
  echo "::error::not a git repository: $repo_root" >&2
  exit 1
fi

# `--match` ist ein GLOB, keine Regex: `v[0-9]*.[0-9]*.[0-9]*` trifft auch
# `v1.2.3-rc1`, `v1.2.3.4` und `v1x.2y.3z` (Audit I-10). Der sed unten ist
# dagegen verankert - trifft er nicht, blieb der GANZE Tag als "Major" stehen,
# und `current_version` wurde zu `v1.2.3-rc1`. Das ist der Wert, gegen den der
# Sweep die Pins der Adopter vergleicht.
#
# Selftest-Tags in einem einzigen Durchlauf ausschliessen. Bereits 32 neuere
# v0.0.0-selftest.* konnten die alte Ausschluss-Schleife erschoepfen. describe
# bleibt zustaendig fuer den naechstgelegenen erreichbaren Patch-Tag.
tag=$(git -C "$repo_root" describe --tags --abbrev=0 \
  --match 'v[0-9]*.[0-9]*.[0-9]*' \
  --exclude '*[!v0-9.]*' --exclude 'v*v*' --exclude '*.*.*.*' 2>/dev/null) || tag=""
if [[ ! "$tag" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  if [[ "${1:-}" == --require-release ]]; then
    echo "::error::No reachable stable catalog release tag. Refusing to report drift." >&2
    exit 1
  fi
  tag=v0.0.0
fi

major=$(printf '%s\n' "$tag" | sed -E 's/^v([0-9]+)\.[0-9]+\.[0-9]+$/v\1/')

printf 'current_version=%s\n' "$major"
printf 'current_minor=%s\n' "$tag"
