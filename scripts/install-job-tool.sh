#!/usr/bin/env bash
# Install an already verified executable for this step and the remainder of this job.
# Print only the directory so the caller can prepend it to its current PATH.
set -euo pipefail
source_file=${1:?missing executable}
tool=${2:?missing tool name}
: "${GITHUB_PATH:?missing Actions path file}" "${RUNNER_TEMP:?missing runner temp}"
if [[ ! "$tool" =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*$ || ! -f "$source_file" || -L "$source_file" ||
      "$RUNNER_TEMP" != /* || "$RUNNER_TEMP" == *[:$'\r\n']* ]]; then
  echo '::error::Invalid tool, source or runner temp directory' >&2
  exit 1
fi
bin=$(mktemp -d "$RUNNER_TEMP/sk-bin.XXXXXXXX")
install -m 0755 -- "$source_file" "$bin/$tool"
printf '%s\n' "$bin" >> "$GITHUB_PATH"
printf '%s\n' "$bin"
