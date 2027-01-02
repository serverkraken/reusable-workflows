#!/usr/bin/env bash
# Internal requests are single-use and never follow redirects.
set -euo pipefail
umask 077
dir=$1 name=$2 version=$3 sha=$4 url=$5
[[ "$name" =~ ^[a-z]+$ && "$sha" =~ ^[a-f0-9]{64}$ ]] || exit 1
case "$url" in
  https://github.com/*/releases/download/*) out=$dir/$name ;;
  https://files.pythonhosted.org/packages/*/*.whl) out=$dir/${url##*/} ;;
  *) exit 1 ;;
esac
[[ ! -e "$out" && ! -L "$out" ]] || exit 1
tmp=$(mktemp -d "$dir/download.XXXXXXXX")
start=$SECONDS
source_name=error
bytes=0
report() {
  printf '| %s %s | %s | %s | %ss |\n' "$name" "$version" "$source_name" "$bytes" "$((SECONDS-start))" >> "$GITHUB_STEP_SUMMARY"
  rm -f -- "$tmp/data" "$tmp/reply"
  rmdir "$tmp"
}
trap report EXIT
fail() {
  echo "::error::Tool cache $name ($1)" >&2
  exit 1
}
endpoint=ci-transfer.study.en75.mybackbone.cc
request() {
  local method=$1 token status attempt
  local opts=(--output "$tmp/data")
  if [[ "$method" == PUT ]]; then
    opts=(--upload-file "$tmp/data" --output "$tmp/reply" -H "Content-Type: application/octet-stream" -H 'Expect:')
  fi
  [[ "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" =~ ^https://[a-zA-Z0-9.-]+\.actions\.githubusercontent\.com/ &&
     -n "${ACTIONS_ID_TOKEN_REQUEST_TOKEN:-}" ]] || fail oidc
  for attempt in 1 2 3; do
    token=$(printf 'Authorization: bearer %s\n' "$ACTIONS_ID_TOKEN_REQUEST_TOKEN" |
      curl -q --silent --fail --max-time 15 --proto '=https' -H @- -G \
        --data-urlencode "audience=urn:serverkraken:ci-artifacts:tools:v1:$method:amd64:$sha" "$ACTIONS_ID_TOKEN_REQUEST_URL" |
      jq -er '.value | select(test("^[a-zA-Z0-9._-]+$"))') || fail oidc
    status=$(printf 'Authorization: Bearer %s\n' "$token" |
      curl -q --silent --show-error --noproxy '*' --proto '=https' -H @- --connect-timeout 8 --max-time 120 \
        --max-filesize 1073741824 --connect-to "$endpoint:443:ci-artifacts.ci-artifacts.svc.cluster.local:8443" \
        "${opts[@]}" -w '%{http_code}' "https://$endpoint/transfer/v1/tools/amd64/$sha") || fail network
    [[ "$status" == 429 || ( "$method" == GET && "$status" == 409 ) ]] || break
    if (( attempt < 3 )); then sleep 5; fi
  done
  printf '%s' "$status"
}
verify() {
  [[ -s "$tmp/data" && "$(sha256sum < "$tmp/data" | cut -d ' ' -f1)" == "$sha" ]] || fail checksum
}
status=$(request GET)
case "$status" in
  200) verify; source_name=hit ;;
  404)
    jq -e '.reason=="not_found" and .status==404' "$tmp/data" >/dev/null || fail response
    curl -q --silent --show-error --fail --location --proto '=https' --proto-redir '=https' \
      --max-filesize 1073741824 --retry 2 --max-time 120 -o "$tmp/data" "$url" || fail upstream
    verify
    status=$(request PUT)
    if [[ "$status" == 409 ]]; then
      # A competing writer won. Use only a verified read of its committed bytes.
      status=$(request GET)
      [[ "$status" == 200 ]] || fail "conflict $status"
      verify
    elif [[ "$status" != 200 ]]; then
      fail "publish $status"
    fi
    source_name=miss ;;
  *) fail "retrieve $status" ;;
esac
bytes=$(wc -c < "$tmp/data")
if [[ "$OSTYPE" == darwin* ]]; then
  ln -h "$tmp/data" "$out" || fail destination
else
  ln -T -- "$tmp/data" "$out" || fail destination
fi
printf 'ARC tool %s · %s · %s bytes · %ss\n' "$name" "$source_name" "$bytes" "$((SECONDS-start))"
