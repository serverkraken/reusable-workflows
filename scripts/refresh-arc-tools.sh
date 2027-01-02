#!/usr/bin/env bash
# Resolve the exact versions proposed by Renovate. Never update on a missing or ambiguous asset.
set -euo pipefail
file=${1:-actions/arc-tools/tools.lock}
case "$file" in
  actions/arc-tools/tools.lock) expected=7 ;;
  actions/arc-secret-scan/tools.lock) expected=1 ;;
  *) exit 1 ;;
esac
tmp=$(mktemp "$file.XXXXXXXX")
trap 'rm -f -- "$tmp"' EXIT
while read -r source repo name version _ _; do
  [[ "$version" =~ ^v?[0-9.]+$ && "$repo" =~ ^[a-z0-9/-]+$ ]]
  case "$name" in
    gitleaks) pattern='_linux_x64\.tar\.gz$' ;;
    hadolint) pattern='^hadolint-linux-x86_64$' ;;
    actionlint) pattern='_linux_amd64\.tar\.gz$' ;;
    python) pattern='^cpython-3\.15\.[0-9]+\+.*-x86_64-unknown-linux-gnu-install_only_stripped\.tar\.gz$' ;;
    uv) pattern='^uv-x86_64-unknown-linux-gnu\.tar\.gz$' ;;
    yamllint|pathspec) pattern='-py3-none-any\.whl$' ;;
    pyyaml) pattern='-cp315-cp315-manylinux.*x86_64\.whl$' ;;
    *) exit 1 ;;
  esac
  case "$source" in
    github-releases)
      asset=$(gh api "repos/$repo/releases/tags/$version" | jq -er --arg re "$pattern" '
        [.assets[] | select(.name|test($re))] | select(length==1) | .[0] |
        [(.digest|ltrimstr("sha256:")),.browser_download_url] | @tsv') ;;
    pypi)
      asset=$(curl -qfsS --proto '=https' "https://pypi.org/pypi/$repo/$version/json" | jq -er --arg re "$pattern" '
        [.urls[]|select(.filename|test($re))|select(.yanked==false)] | select(length==1) | .[0] |
        [.digests.sha256,.url] | @tsv') ;;
    *) exit 1 ;;
  esac
  read -r digest url <<< "$asset"
  [[ "$digest" =~ ^[0-9a-f]{64}$ && "$url" == https://* ]]
  printf '%s %s %s %s %s %s\n' "$source" "$repo" "$name" "$version" "$digest" "$url" >> "$tmp"
done < "$file"
[[ $(wc -l < "$tmp") -eq "$expected" ]]
mv "$tmp" "$file"
