#!/usr/bin/env bash
# Execute both production steps against the integration run's real GHCR fixtures.
set -euo pipefail
[[ "$GITHUB_REPOSITORY" == serverkraken/reusable-workflows ]]
for step in plan publish; do
  python3 tests/shell/lib/extract-run-body.py .github/workflows/docker-promote.yml "$step" > "$RUNNER_TEMP/$step"
done
export COMPONENTS='{"docker-build-one":"one","docker-build-two":"two"}' SCAN_JOBS='{}'
export RESULTS
tag="sk-proof-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
base="ghcr.io/$GITHUB_REPOSITORY/test-fixture"
# Only the isolated target tag is synthetic. Use both actual scan results.
verified=$(jq -ec --arg tag "$tag" '
  def stage: .outputs.tag=$tag | .outputs.image_ref=.outputs.digest_ref;
  {"release-please":{result:"success",outputs:{paths_released:(["one","two"] | tojson)}},
   "docker-build-one":(.["test-docker-build"] | stage),
   "docker-build-two":(.["test-docker-build-single-platform"] | stage),
   "scan-one":.["test-trivy-image-happy"], "scan-two":.["scan-single"]}' <<< "$EVIDENCE")
RESULTS=$(jq -c '.["scan-two"].result = "failure"' <<< "$verified")
if bash "$RUNNER_TEMP/plan" && bash "$RUNNER_TEMP/publish"; then
  echo "::error::Failed second scan was accepted"
  exit 1
fi
for img in "$base" "$base-single"; do
  if docker buildx imagetools inspect "$img:$tag" > "$RUNNER_TEMP/inspect" 2>&1; then
    echo "::error::Premature publication of $img:$tag"
    exit 1
  fi
  grep -Ei 'not found|manifest unknown' "$RUNNER_TEMP/inspect" >/dev/null
done
# Both actual scan jobs must have succeeded for this job to run.
RESULTS=$verified
bash "$RUNNER_TEMP/plan"
bash "$RUNNER_TEMP/publish"
for pair in "$base:$tag@$ONE" "$base-single:$tag@$TWO"; do
  [[ "$(docker buildx imagetools inspect "${pair%@*}" --format '{{.Manifest.Digest}}')" == "${pair#*@}" ]]
done
