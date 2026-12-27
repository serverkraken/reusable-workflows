#!/usr/bin/env bash
# First argument is the optional local artifact directory. Pass only the
# registry password on stdin. The native CLI must not inherit signing secrets,
# the runner's registry configuration, or an executable from the caller.
set +x

oras_validate() {
  local pin='^[A-Za-z0-9][A-Za-z0-9._/:-]*:[A-Za-z0-9._-]+@sha256:[0-9a-f]{64}$'
  if [[ -n "${ORAS_IMAGE:-}" ]]; then
    [[ -z "${ORAS_BIN:-}" && "$ORAS_IMAGE" =~ $pin ]] ||
      { echo "::error::ORAS_IMAGE must be name:tag@sha256:<64 hex>" >&2; return 1; }
  elif [[ "${ORAS_BIN:-}" != /* || ! -f "$ORAS_BIN" || ! -x "$ORAS_BIN" || -L "$ORAS_BIN" ]]; then
    echo "::error::Verified ORAS executable is missing" >&2
    return 1
  fi
}

oras_auth() (
  set +x
  set -euo pipefail
  local directory="$1"
  shift
  oras_validate || return 1
  if [[ -n "${ORAS_IMAGE:-}" ]]; then
    local -a mount=()
    if [[ -n "$directory" ]]; then mount=(-v "$directory:/workspace" -w /workspace); fi
    printf '%s' "$REGISTRY_TOKEN" | env -u ACTIONS_ID_TOKEN_REQUEST_TOKEN -u COSIGN_PRIVATE_KEY \
      -u SOPS_AGE_KEY -u REGISTRY_TOKEN -u GH_TOKEN docker run --rm -i --user "$(id -u):$(id -g)" \
      "${mount[@]}" "$ORAS_IMAGE" "$@" --username "$REGISTRY_USER" --password-stdin
  else
    local home="${ORAS_BIN%/*}"
    cd -- "${directory:-$home}" || return 1
    printf '%s' "$REGISTRY_TOKEN" | env -i HOME="$home" PATH=/usr/bin:/bin \
      "$ORAS_BIN" "$@" --username "$REGISTRY_USER" --password-stdin
  fi
)
