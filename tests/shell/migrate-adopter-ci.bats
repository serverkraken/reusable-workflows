#!/usr/bin/env bats

setup() {
  export tool="$PWD/scripts/migrate-adopter-ci.py"
  cd "$BATS_TEST_TMPDIR"
  mkdir -p .github/workflows
  export ci=.github/workflows/ci.yml release=.github/workflows/release.yml
  cat > "$ci" <<'YAML'
name: ci
on:
  pull_request:
jobs:
  lint:
    uses: serverkraken/reusable-workflows/.github/workflows/lint-shell.yml@v4
YAML
  cat > "$release" <<'YAML'
name: release
on:
  push:
    branches: [main]
jobs:
  release-please:
    uses: serverkraken/reusable-workflows/.github/workflows/semantic-release.yml@v4
    secrets: inherit
  docker-build:
    needs: [release-please]
    if: needs.release-please.outputs.release_created == 'true'
    uses: serverkraken/reusable-workflows/.github/workflows/docker-build.yml@v4
    with:
      tag: ${{ needs.release-please.outputs.tag_name }}
      image_name: test/fixture
  scan-worker:
    needs: [docker-build]
    uses: serverkraken/reusable-workflows/.github/workflows/trivy-image.yml@v4
    with:
      image_ref: ${{ needs.docker-build.outputs.image_ref }}
      fail_on_findings: false
  chart:
    needs: [release-please, docker-build]
    uses: serverkraken/reusable-workflows/.github/workflows/helm-publish.yml@v4
YAML
}

@test "migration emits one idempotent patch, with blocking scans before charts" {
  python3 "$tool" . > plan
  [ "$(yq '.on.push.branches[0]' "$release")" = main ]
  git apply --check plan
  git apply plan
  [ "$(yq '.on.push.branches[0]' "$ci")" = main ]
  [ "$(yq '.on.workflow_run.workflows[0]' "$release")" = ci ]
  [ "$(yq '.jobs.docker-build.with.defer_publication' "$release")" = true ]
  [ "$(yq '.jobs.scan-worker.with.fail_on_findings' "$release")" = true ]
  [ "$(yq 'explode(.) | .jobs.scan-worker.with.platforms' "$release")" = linux/amd64,linux/arm64 ]
  [ "$(yq '.jobs.chart.needs[-1]' "$release")" = promote ]
  [ "$(yq '.jobs.promote.with.scan_jobs' "$release" | jq -r '."docker-build"')" = scan-worker ]
  python3 "$tool" . > repeat
  [ ! -s repeat ]
}

@test "migration refuses ambiguous image, mixed platform expression or unverified immutable pin" {
  for invalid in 's/needs.docker-build.outputs.image_ref/needs.unknown.outputs.image_ref/' \
      's/image_name: test\/fixture/platforms: dynamic/' \
      's/@v4/@0123456789012345678901234567890123456789/'; do
    cp "$release" original
    sed "$invalid" original > "$release"
    run python3 "$tool" .
    [ "$status" -ne 0 ]
    [[ "$output" == *"No patch emitted"* ]]
    [[ "$output" != *"--- a/"* ]]
    cp original "$release"
  done
}

@test "adding main to a PR-only workflow keeps all main revisions independent" {
  sed '/^jobs:/i\
concurrency:\
  group: ci-${{ github.ref }}\
  cancel-in-progress: true
' "$ci" > original
  cp original "$ci"
  python3 "$tool" . > plan
  git apply plan
  [ "$(yq '.concurrency.group' "$ci")" = 'sk-ci-${{ github.event_name }}-${{ github.event.pull_request.number || github.run_id }}' ]
  [ "$(yq '.concurrency.cancel-in-progress' "$ci")" = "\${{ github.event_name == 'pull_request' }}" ]
  python3 "$tool" . > repeat
  [ ! -s repeat ]
  sed 's/ci-\$/custom-$/' original > "$ci"
  run python3 "$tool" .
  [ "$status" -ne 0 ]
  [[ "$output" == *"review custom concurrency"* ]]
  [[ "$output" != *"--- a/"* ]]
}

@test "cancel obsolete same-repository reports and decline unknown always jobs" {
  cat >> "$ci" <<'YAML'
  bericht:
    needs: [lint]
    if: ${{ always() && github.event.pull_request.head.repo.full_name == github.repository }}
    runs-on: ubuntu-latest
    steps:
      - run: echo report
YAML
  cp "$ci" original
  python3 "$tool" . > plan
  git apply plan
  [ "$(yq '.jobs.bericht.if' "$ci")" = '${{ always() && !cancelled() && github.event.pull_request.head.repo.full_name == github.repository }}' ]
  python3 "$tool" . > repeat
  [ ! -s repeat ]
  sed 's/^  bericht:/  cleanup:/' original > "$ci"
  run python3 "$tool" .
  [ "$status" -ne 0 ]
  [[ "$output" == *"review cancellation of cleanup"* ]]
  [[ "$output" != *"--- a/"* ]]
}

@test "missing direct release scan is inserted without changing the existing runner" {
  sed '/^  scan-worker:/,/^  chart:/{ /^  chart:/!d; }' "$release" > original
  cp original "$release"
  python3 "$tool" . > plan
  git apply plan
  [ "$(yq '.jobs.scan.with.image_ref' "$release")" = '${{ needs.docker-build.outputs.image_ref }}' ]
  [ "$(yq '.jobs.promote.needs[-1]' "$release")" = scan ]
  [ "$(yq '.jobs.chart.needs[-1]' "$release")" = promote ]
}

@test "upgrade the previous v5 release guard without weakening origin, branch or result" {
  python3 "$tool" . > plan
  git apply plan
  cp "$release" expected
  sed 's/github.event.workflow_run.head_branch == github.event.repository.default_branch/github.event.workflow_run.head_sha == github.sha/' expected > previous
  cp previous "$release"
  python3 "$tool" . > upgrade
  [ -s upgrade ]
  git apply upgrade
  cmp "$release" expected
  for condition in 'head_repository.full_name' 'conclusion' 'workflow_run.event'; do
    sed "/$condition/d" previous > "$release"
    run python3 "$tool" .
    [ "$status" -ne 0 ]
  done
}
