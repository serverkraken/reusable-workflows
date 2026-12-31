#!/usr/bin/env bash
# Use a reviewed SHA for catalog defaults. An override must have exactly
# one matching release asset carrying a publisher digest. Never trust PATH.
set -euo pipefail
url=$1
destination=$2
root=$(cd "$(dirname "$0")" && pwd)
# Trivy maintains its platform pins in the action and passes the verified digest.
digest=${3-}
if [[ $# -lt 3 ]]; then
  digest=$(awk -v url="$url" '$2 == url { print $1 }' "$root/tool-downloads.sha256")
fi
if [[ $# -lt 3 && -z "$digest" ]]; then
  if [[ "$url" =~ ^https://github\.com/([a-zA-Z0-9._-]+/[a-zA-Z0-9._-]+)/releases/download/((kustomize%2F)?v[0-9]+\.[0-9]+\.[0-9]+)/([a-zA-Z0-9._-]+)$ ]]; then
    repo=${BASH_REMATCH[1]} tag=${BASH_REMATCH[2]} asset=${BASH_REMATCH[4]}
    digest=$(curl -fsSL --retry 3 "https://api.github.com/repos/$repo/releases/tags/$tag" |
      jq -er --arg file "$asset" --arg tag "${tag//%2F//}" '
        select(.tag_name == $tag) | [.assets[] | select(.name == $file)] |
        select(length == 1) | .[0].digest | capture("^sha256:(?<sha>[a-f0-9]{64})$").sha')
  elif [[ "$url" =~ ^https://dl\.k8s\.io/release/v[0-9]+\.[0-9]+\.[0-9]+/bin/linux/(arm64|amd64)/kubectl$ ]]; then
    digest=$(curl -fsSL --retry 3 "$url.sha256")
  fi
fi
[[ "$digest" =~ ^[0-9a-f]{64}$ ]] || { echo "::error::No verified SHA256 for tool" >&2; exit 1; }
cache="${RUNNER_TEMP:?}/sk-downloads"
mkdir -p "$cache"
tmp=$(mktemp "$cache/asset.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
verify() {
  printf '%s  %s\n' "$digest" "$1" | sha256sum --check --strict --status
}
if [[ ! -f "$cache/$digest" ]] || ! verify "$cache/$digest"; then
  curl --proto '=https' --proto-redir '=https' -fsSL --retry 3 "$url" -o "$tmp"
  verify "$tmp" || { echo "::error::Tool SHA256 mismatch" >&2; exit 1; }
  mv -f "$tmp" "$cache/$digest"
fi
cp "$cache/$digest" "$destination"
verify "$destination"
