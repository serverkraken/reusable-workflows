#!/usr/bin/env bash
# The build workflow supplies an archive. A lab that also runs the image
# supplies the daemon's immutable ID. Never resolve a tag or pull on a miss.
set -euo pipefail
[[ "$TIMEOUT_MINUTES" =~ ^[1-9][0-9]*$ ]] || { echo "::error::Invalid scan timeout"; exit 1; }
case "$1" in
  archive)
    source_args=(--input "$RUNNER_TEMP/check.tar")
    ;;
  docker)
    [[ "$IMAGE_ID" =~ ^sha256:[0-9a-f]{64}$ && "$PLATFORM" =~ ^linux/(amd64|arm64)$ ]] ||
      { echo "::error::Expected a full local image ID and a supported platform"; exit 1; }
    actual=$(docker image inspect --format '{{.Id}} {{.Os}}/{{.Architecture}}' "$IMAGE_ID")
    [[ "$actual" == "$IMAGE_ID $PLATFORM" ]] ||
      { echo "::error::Local image identity or platform mismatch"; exit 1; }
    source_args=(--image-src docker "$IMAGE_ID")
    echo "Local image · $PLATFORM · $IMAGE_ID" >> "$GITHUB_STEP_SUMMARY"
    ;;
  *) exit 2 ;;
esac
# A checkout in the lab can contain unrelated scanner configuration.
trivy image --config '' --ignorefile '' --timeout "${TIMEOUT_MINUTES}m" \
  --scanners vuln,secret,misconfig --severity HIGH,CRITICAL --ignore-unfixed \
  --exit-code 1 "${source_args[@]}" 2>&1 | tee "$RUNNER_TEMP/trivy-image.log" >&2
