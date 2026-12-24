#!/usr/bin/env bash
# Materialize the unique fixture version before both validation and filling.
set -euo pipefail
[[ "$GITHUB_RUN_ID" =~ ^[1-9][0-9]*$ && "$TAG" == "v0.0.$GITHUB_RUN_ID" ]]
sed -i "s/^  version: \"0\.0\.1\" # x-release-please-version/  version: \"0.0.$GITHUB_RUN_ID\" # x-release-please-version/" "$MANIFEST"
