#!/usr/bin/env bash
# The runner is disposable. Only verified public downloads are shared between runs.
set -euo pipefail
umask 077
here=$(cd "$(dirname "$0")" && pwd -P)
[[ "$GITHUB_REPOSITORY" == serverkraken/actions-runner-image &&
   "$GITHUB_REPOSITORY_ID" == 1244582394 && "$GITHUB_REPOSITORY_OWNER_ID" == 145558702 &&
   "$GITHUB_WORKFLOW_REF" == "$GITHUB_REPOSITORY/.github/workflows/validate.yml@refs/heads/main" &&
   "$GITHUB_REF" == refs/heads/main && "$GITHUB_REF_PROTECTED" == true &&
   ( "$GITHUB_EVENT_NAME" == push || "$GITHUB_EVENT_NAME" == workflow_dispatch ) &&
   "$RUNNER_NAME" == sk-ci-low-w4-runner-* && "$RUNNER_OS" == Linux && "$RUNNER_ARCH" == X64 ]] ||
  { echo "::error::ARC tool cache scope rejected"; exit 1; }
root=$(mktemp -d "$RUNNER_TEMP/arc-tools.XXXXXXXX")
mkdir "$root/bin" "$root/assets"
printf '### ARC · stor-2\n\n| Tool | Source | Bytes | Time |\n|---|---|---:|---:|\n' >> "$GITHUB_STEP_SUMMARY"
# Keep one of the four service slots available for other workflows.
pids=()
finish_group() {
  local pid failed=0
  for pid in "${pids[@]}"; do wait "$pid" || failed=1; done
  pids=()
  return "$failed"
}
while read -r _ _ name version sha url; do
  [[ "$url" == *"/$version/"* || "$url" == *"-$version-"* ]] || { echo "::error::Refresh ARC tool pins"; exit 1; }
  bash "$here/fetch.sh" "$root/assets" "$name" "$version" "$sha" "$url" &
  pids+=("$!")
  if (( ${#pids[@]} == 3 )); then finish_group; fi
done < "$here/tools.lock"
if (( ${#pids[@]} )); then finish_group; fi

cd "$root"
tar -xzf assets/actionlint -C bin actionlint
install -m 755 assets/hadolint bin/hadolint
tar -xzf assets/python
tar -xzf assets/uv --strip-components=1 uv-x86_64-unknown-linux-gnu/uv
./uv --no-config --offline --no-cache --no-python-downloads pip install \
  --python "$root/python/bin/python3" --no-index --no-build --no-deps --target "$root/packages" assets/*.whl
cat > bin/yamllint <<'SH'
#!/usr/bin/env bash
set -euo pipefail
base=$(cd "$(dirname "$0")/.." && pwd -P)
exec "$base/python/bin/python3" -I -c 'import sys; sys.path.insert(0,sys.argv.pop(1)); from yamllint.cli import run; run()' "$base/packages" "$@"
SH
chmod 700 bin/yamllint
for cmd in actionlint hadolint yamllint; do "bin/$cmd" --version; done
printf 'bin=%s/bin\n' "$root" >> "$GITHUB_OUTPUT"
