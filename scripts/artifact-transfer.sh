#!/usr/bin/env bash
# One regular file per object. Never extract archives or interpolate paths into code.
set -euo pipefail
umask 077
export LC_ALL=C
fail() {
  printf '::error::Artifact transfer failed (%s)\n' "$1" >&2
  printf 'Artifact transfer failed (%s)\n' "$1" >> "$GITHUB_STEP_SUMMARY"
  exit 1
}
[[ "$BACKEND" == github || "$BACKEND" == study ]] || fail backend
[[ "$OBJECT" =~ ^[a-z0-9][a-z0-9_.-]{0,80}$ ]] || fail name
[[ "$PLATFORM" == amd64 || "$PLATFORM" == arm64 ]] || fail platform
[[ "$GITHUB_RUN_ID" =~ ^[0-9]+$ && "$GITHUB_RUN_ATTEMPT" =~ ^[0-9]+$ ]] || fail run
[[ -n "$FILE_PATH" && "$FILE_PATH" != *$'\n'* && "$FILE_PATH" != *$'\r'* && ! -L "$FILE_PATH" ]] || fail path
dir=$(cd -- "$(dirname -- "$FILE_PATH")" && pwd -P) || fail parent
path="$dir/$(basename -- "$FILE_PATH")"
temp=$(cd -- "$RUNNER_TEMP" && pwd -P)
workspace=$(cd -- "$GITHUB_WORKSPACE" && pwd -P)
[[ "$path" == "$temp"/* || "$path" == "$workspace"/* ]] || fail path
if [[ "$BACKEND" == study ]]; then
  [[ "$GITHUB_REPOSITORY" == serverkraken/homelab-study && "$GITHUB_EVENT_NAME" == workflow_dispatch &&
     "$GITHUB_WORKFLOW_REF" == serverkraken/homelab-study/.github/workflows/arc-lab.yaml@refs/heads/main &&
     "$GITHUB_REF" == refs/heads/main && "$GITHUB_REF_PROTECTED" == true ]] || fail scope
fi
endpoint=ci-transfer.study.en75.mybackbone.cc
exchange() {
  local method=$1 token aud response
  local options=()
  [[ "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" =~ ^https://[a-zA-Z0-9.-]+\.actions\.githubusercontent\.com/ &&
     -n "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ]] || fail oidc
  aud="urn:serverkraken:ci-artifacts:$method:$PLATFORM:$OBJECT"
  token=$(printf 'Authorization: bearer %s\n' "$ACTIONS_ID_TOKEN_REQUEST_TOKEN" |
    curl -q --silent --fail --max-time 15 --proto '=https' -H @- -G \
      --data-urlencode "audience=$aud" "$ACTIONS_ID_TOKEN_REQUEST_URL" |
    jq -er '.value | select(test("^[a-zA-Z0-9._-]+$"))') || fail oidc
  if [[ "$method" == PUT ]]; then
    options=(--upload-file "$STAGE/payload" -H "X-Content-SHA256: $sha" -H 'Content-Type: application/octet-stream' -H 'Expect:' -o /dev/null)
  else
    options=(--max-filesize 1073741824 --output "$STAGE/payload")
  fi
  response=$(printf 'Authorization: Bearer %s\n' "$token" |
    curl -q --silent --show-error --noproxy '*' --proto '=https' -H @- --connect-timeout 8 --max-time 170 \
      --connect-to "$endpoint:443:ci-artifacts.ci-artifacts.svc.cluster.local:8443" \
      "${options[@]}" -w '%{http_code}' "https://$endpoint/transfer/v1/$PLATFORM/$OBJECT") || fail network
  [[ "$response" == 200 ]] || fail "HTTP $response"
}

if [[ "$1" != upload ]]; then
  [[ "${EXPECTED:-}" =~ ^[a-f0-9]{64}$ ]] || fail digest
  [[ ! -e "$path" && -d "$(dirname "$path")" ]] || fail destination
fi
if [[ "$1" != finish ]]; then
  STAGE=$(mktemp -d "$RUNNER_TEMP/ci-file.XXXXXXXX")
  printf 'stage=%s\nname=ci-%s-%s-%s-%s\n' "$STAGE" "$GITHUB_RUN_ID" "$GITHUB_RUN_ATTEMPT" "$PLATFORM" "$OBJECT" >> "$GITHUB_OUTPUT"
  date +%s > "$STAGE/.start"
else
  [[ "$STAGE" == "$RUNNER_TEMP"/ci-file.???????? && -d "$STAGE" && ! -L "$STAGE" ]] || fail stage
fi
case "$1" in
  upload)
    [[ -s "$path" && -f "$path" ]] || fail source
    cp -- "$path" "$STAGE/payload"
    sha=$(sha256sum < "$STAGE/payload" | cut -d ' ' -f1)
    if [[ "$BACKEND" == study ]]; then exchange PUT; fi
    printf 'sha256=%s\n' "$sha" >> "$GITHUB_OUTPUT" ;;
  download)
    if [[ "$BACKEND" == study ]]; then exchange GET; fi
    exit 0 ;;
  finish)
    [[ -f "$STAGE/payload" && -s "$STAGE/payload" && ! -L "$STAGE/payload" ]] || fail payload
    output=$(mktemp "$(dirname "$path")/.verified.XXXXXXXX")
    trap 'rm -f -- "$output"' EXIT
    cp -- "$STAGE/payload" "$output"
    sha=$(sha256sum < "$output" | cut -d ' ' -f1)
    [[ "$sha" == "$EXPECTED" ]] || fail digest
    if [[ "$OSTYPE" == darwin* ]]; then
      ln -h "$output" "$path" || fail destination
    else
      ln -T -- "$output" "$path" || fail destination
    fi ;;
  *) fail operation ;;
esac
start=$(head -1 "$STAGE/.start")
[[ "$start" =~ ^[0-9]{1,12}$ ]] || fail timestamp
printf 'Artifact · %s · %s · %s · %s bytes · %ss (local step)\n' \
  "$BACKEND" "$OBJECT" "$PLATFORM" "$(wc -c < "$STAGE/payload")" "$(( $(date +%s) - start ))" >> "$GITHUB_STEP_SUMMARY"
