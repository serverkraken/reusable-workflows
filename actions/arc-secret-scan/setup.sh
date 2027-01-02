#!/usr/bin/env bash
# Study ADR 0024. Do not fetch any credential until the scope has been checked.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd -P)
[[ "$GITHUB_REPOSITORY" == serverkraken/ci-artifacts &&
   "$GITHUB_REPOSITORY_ID" == 1520961517 && "$GITHUB_REPOSITORY_OWNER_ID" == 145558702 &&
   "$GITHUB_WORKFLOW_REF" == "$GITHUB_REPOSITORY/.github/workflows/ci.yml@refs/heads/main" &&
   "$GITHUB_REF" == refs/heads/main && "$GITHUB_REF_PROTECTED" == true &&
   ( "$GITHUB_EVENT_NAME" == push || "$GITHUB_EVENT_NAME" == workflow_dispatch ) &&
   "$RUNNER_NAME" == sk-ci-low-w4-runner-* && "$RUNNER_OS" == Linux && "$RUNNER_ARCH" == X64 ]] ||
  { echo "::error::ARC secret scan scope rejected"; exit 1; }
root=$(mktemp -d "$RUNNER_TEMP/arc-scan.XXXXXXXX")
read -r _ _ name version sha url < "$here/tools.lock"
[[ "$name" == gitleaks && "$url" == "https://github.com/gitleaks/gitleaks/releases/download/$version/"* ]]
if [[ "$GITHUB_EVENT_NAME" == workflow_dispatch ]]; then
  # The manual acceptance test checks the live boundary without requesting an identity.
  endpoint=ci-transfer.study.en75.mybackbone.cc
  status=$(curl -q --silent --show-error --noproxy '*' --proto '=https' --connect-timeout 8 --max-time 15 \
    --connect-to "$endpoint:443:ci-artifacts.ci-artifacts.svc.cluster.local:8443" \
    --output /dev/null -w '%{http_code}' "https://$endpoint/transfer/v1/tools/amd64/$sha")
  [[ "$status" == 403 ]] || { echo "::error::Expected denial without credentials, received $status"; exit 1; }
  echo "Unauthenticated cache read denied (403)"
fi
printf '### ARC · stor-2\n\n| Tool | Source | Bytes | Time |\n|---|---|---:|---:|\n' >> "$GITHUB_STEP_SUMMARY"
mkdir "$root/bin"
bash "$here/../arc-tools/fetch.sh" "$root" "$name" "$version" "$sha" "$url"
tar -xzf "$root/gitleaks" -C "$root/bin" gitleaks
[[ "$("$root/bin/gitleaks" version)" == "${version#v}" ]]
printf 'scanner=%s/bin/gitleaks\n' "$root" >> "$GITHUB_OUTPUT"
