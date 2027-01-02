#!/usr/bin/env bash
# Only a full checkout can cover a new branch or a push with an unavailable base.
set -euo pipefail
umask 077
[[ "$GITHUB_SHA" =~ ^[0-9a-f]{40}$ && "$(git rev-parse HEAD)" == "$GITHUB_SHA" &&
   "$(git rev-parse --is-shallow-repository)" == false ]] ||
  { echo "::error::Expected the complete history at the workflow commit"; exit 1; }
range=$GITHUB_SHA
if [[ "$GITHUB_EVENT_NAME" == push && "${BEFORE:-}" =~ ^[a-f0-9]{40}$ && "$BEFORE" != "$GITHUB_SHA" ]] &&
   git cat-file -e "$BEFORE^{commit}" 2>/dev/null; then
  range="$BEFORE..$GITHUB_SHA"
fi
report=$(mktemp "$RUNNER_TEMP/secret-report.XXXXXXXX")
trap 'rm -f -- "$report"' EXIT
"$SCANNER" git --redact=100 --no-banner --log-opts="$range" \
  --report-format sarif --report-path="$report" --exit-code 0
count=$(jq -er '
  if (.runs | type=="array" and length>0) and all(.runs[]; (.results|type)=="array")
  then [.runs[].results[]] | length else error("invalid Gitleaks report") end' "$report")
printf 'findings_count=%s\n' "$count" >> "$GITHUB_OUTPUT"
printf '\n### Gitleaks\n\n%s finding(s) · %s\n' "$count" "$range" >> "$GITHUB_STEP_SUMMARY"
[[ "$count" == 0 ]] || { echo "::error::Gitleaks found $count secret(s)"; exit 1; }
