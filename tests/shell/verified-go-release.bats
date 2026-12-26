#!/usr/bin/env bats
# Use actual commits and tags. Only the GitHub transport is replaced.
setup() {
  SCRIPT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)/scripts/verified-go-release.py"
  export RUNNER_TEMP="$BATS_TEST_TMPDIR"
  export GITHUB_OUTPUT="$RUNNER_TEMP/output" GITHUB_REPOSITORY=org/demo
  export GITHUB_EVENT_NAME=push PROJECT=demo RELEASE_REF='' SNAPSHOT=false
  export PATH="$RUNNER_TEMP:$PATH"
  cd "$RUNNER_TEMP"
  git init -q --bare origin.git
  git init -q client
  cd client
  git config user.name test
  git config user.email test@example.org
  git remote add origin "$RUNNER_TEMP/origin.git"
  echo '{".":"1.0.0"}' > .release-please-manifest.json
  git add .release-please-manifest.json
  git commit -qm before
  BEFORE="$(git rev-parse HEAD)"
  export BEFORE
  echo '{".":"1.1.0"}' > .release-please-manifest.json
  git commit -qam merge
  GITHUB_SHA="$(git rev-parse HEAD)"
  export GITHUB_SHA
  git tag -a v1.1.0 -m release
  git push -q origin v1.1.0
  mkdir dist published
  for system in darwin linux; do
    for arch in amd64 arm64; do
      echo "$system $arch" > "dist/demo_1.1.0_${system}_${arch}.tar.gz"
    done
  done

  cat > "$RUNNER_TEMP/gh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
case "$1 $2" in
  'api repos/org/demo/releases/tags/v1.1.0')
    if [[ ! -d published ]]; then echo '{"status":"404"}'; exit 1; fi
    (
      cd published
      for asset in *; do
        [[ -f "$asset" ]] || continue
        jq -n --arg name "$asset" --argjson size "$(wc -c < "$asset")" \
          '{name:$name,id:$name,state:"uploaded",size:$size}'
      done
    ) | jq -s '{tag_name:"v1.1.0",draft:false,assets:.}'
    ;;
  'api repos/org/demo/releases/assets/'*) cat "published/${2##*/}" ;;
  'release upload'|'release create')
    [[ "$3" == v1.1.0 && "$4" == --repo && "$5" == org/demo ]]
    echo "$*" >> calls
    if [[ "$2" == create ]]; then
      [[ "$6" == --verify-tag && "$7" == --generate-notes ]]
      mkdir published
      shift 2
    fi
    shift 5
    for file in "$@"; do
      [[ "$file" != --clobber ]] || continue
      if [[ -f "published/${file##*/}" && "$*" != *--clobber* ]]; then exit 2; fi
      cp "$file" published/
    done
    ;;
  *) exit 99 ;;
esac
STUB
  chmod +x "$RUNNER_TEMP/gh"
}

@test "ordinary push without a tag skips publication" {
  git commit --allow-empty -qm normal
  BEFORE="$GITHUB_SHA" GITHUB_SHA="$(git rev-parse HEAD)" python3 "$SCRIPT" plan
  grep -q '^plan=skip$' "$GITHUB_OUTPUT"
  [ ! -f calls ]
}

@test "manifest bump without a release-please result fails for absent tag or missing assets" {
  run python3 "$SCRIPT" plan
  [ "$status" -ne 0 ]
  [[ "$output" == *incomplete* ]]
  git tag -d v1.1.0
  run python3 "$SCRIPT" plan
  [ "$status" -ne 0 ]
  [ ! -f calls ]
}

@test "release merge uploads all four platforms and checksums, rerun verifies without writing" {
  export RELEASE_REF=v1.1.0
  python3 "$SCRIPT" plan
  grep -q '^plan=build$' "$GITHUB_OUTPUT"
  python3 "$SCRIPT" publish
  [ "$(wc -l < published/checksums.txt)" -eq 4 ]
  (cd published && shasum -a 256 -c checksums.txt)
  RELEASE_REF='' python3 "$SCRIPT" plan
  grep -q '^plan=complete$' "$GITHUB_OUTPUT"
  [ "$(wc -l < calls)" -eq 2 ]
  echo corrupted >> published/demo_1.1.0_linux_arm64.tar.gz
  run python3 "$SCRIPT" plan
  [ "$status" -ne 0 ]
  [[ "$output" == *checksums* ]]
  [ "$(wc -l < calls)" -eq 2 ]
}

@test "manual recovery preserves published archives and the existing tag" {
  export GITHUB_EVENT_NAME=workflow_dispatch RELEASE_REF=v1.1.0
  original="$(git ls-remote origin refs/tags/v1.1.0)"
  echo preserved > published/demo_1.1.0_linux_arm64.tar.gz
  echo stale > published/checksums.txt
  python3 "$SCRIPT" plan
  grep -q '^plan=build$' "$GITHUB_OUTPUT"
  python3 "$SCRIPT" publish
  [ "$(cat published/demo_1.1.0_linux_arm64.tar.gz)" = preserved ]
  (cd published && shasum -a 256 -c checksums.txt)
  [ "$original" = "$(git ls-remote origin refs/tags/v1.1.0)" ]
}

@test "manual run accepts an existing tag without a release but never a branch" {
  export GITHUB_EVENT_NAME=workflow_dispatch RELEASE_REF=main
  run python3 "$SCRIPT" plan
  [ "$status" -ne 0 ]
  export RELEASE_REF=v1.1.0
  rmdir published
  python3 "$SCRIPT" publish
  grep -q 'release create v1.1.0 .*--verify-tag' calls
  (cd published && shasum -a 256 -c checksums.txt)
}

@test "missing local build output and remote tag drift prevent upload" {
  export RELEASE_REF=v1.1.0
  mv dist/demo_1.1.0_linux_arm64.tar.gz .
  run python3 "$SCRIPT" publish
  [ "$status" -ne 0 ]
  [[ "$output" == *"Missing build output"* ]]
  mv demo_1.1.0_linux_arm64.tar.gz dist/
  git push -q origin :refs/tags/v1.1.0
  run python3 "$SCRIPT" publish
  [ "$status" -ne 0 ]
  [[ "$output" == *"tag changed"* ]]
  [ ! -f calls ]
}

@test "the rendered caller checks out the released tag even with a newer event commit" {
  repo="$BATS_TEST_DIRNAME/../.."
  release="$repo/tests/fixtures/onboard/cli-go-with-goreleaser/expected/.github/workflows/release.yml"
  [ "$(yq '.jobs.goreleaser.with.ref' "$release")" = '${{ needs.release-please.outputs.tag_name }}' ]
  file="$repo/.github/workflows/goreleaser.yml"
  ref=$(yq '.jobs[].steps[] | select(.uses == "actions/checkout@*") | .with.ref' "$file")
  [ "$ref" = '${{ inputs.ref || github.event.workflow_run.head_sha }}' ]
  git commit --allow-empty -qm newer-event
  event=$(git rev-parse HEAD)
  git checkout -q --detach v1.1.0
  [ "$(git rev-parse HEAD)" = "$GITHUB_SHA" ]
  [ "$(git rev-parse HEAD)" != "$event" ]
  [ ! -f calls ]
}

@test "workflow_run releases bind the tag to the successful push, not a later default branch" {
  export GITHUB_EVENT_NAME=workflow_run GITHUB_EVENT_PATH="$RUNNER_TEMP/event" RELEASE_REF=v1.1.0
  jq -n --arg sha "$GITHUB_SHA" '{workflow_run:{head_sha:$sha,event:"push",head_branch:"main",
    head_repository:{full_name:"org/demo"},conclusion:"success",status:"completed"}}' > "$GITHUB_EVENT_PATH"
  GITHUB_SHA=$BEFORE python3 "$SCRIPT" plan
  grep -Fx plan=build "$GITHUB_OUTPUT"
  for expr in '.workflow_run.head_branch="other"' '.workflow_run.conclusion="cancelled"' '.workflow_run.event="pull_request"'; do
    run env GITHUB_EVENT_PATH=bad bash -c 'jq "$1" "$2" > bad && python3 "$3" plan' _ "$expr" "$RUNNER_TEMP/event" "$SCRIPT"
    [ "$status" -ne 0 ]
  done
  git checkout -q --detach "$BEFORE"
  run python3 "$SCRIPT" plan
  [ "$status" -ne 0 ]
}
