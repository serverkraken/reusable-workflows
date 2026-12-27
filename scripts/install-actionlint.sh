#!/usr/bin/env bash
# Install beside the checkout for validation and generated-workflow tests.
set -euo pipefail
case "$(uname -m)" in
  x86_64) arch=amd64 ;;
  arm64|aarch64) arch=arm64 ;;
  *) echo "::error::Unsupported actionlint architecture" >&2; exit 1 ;;
esac
version=1.7.12
url="https://github.com/rhysd/actionlint/releases/download/v$version/actionlint_${version}_linux_${arch}.tar.gz"
bash scripts/verified-download.sh "$url" "$RUNNER_TEMP/actionlint.tar.gz"
tar -xzf "$RUNNER_TEMP/actionlint.tar.gz" actionlint
