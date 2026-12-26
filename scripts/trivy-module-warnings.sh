#!/usr/bin/env bash
# Report only the rule basename and minimum version, never raw scanner output.
set -euo pipefail
for log in "$@"; do
  [[ -f "$log" ]] || continue
  sed -nE 's#.*Module will be skipped.*file_path="[^"]*/([a-zA-Z0-9._-]+[.]rego)" minimum_trivy_version="([0-9.]+)".*#- Trivy skipped \1 (requires \2)#p' "$log"
done | sort -u >> "$GITHUB_STEP_SUMMARY"
