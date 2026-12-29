#!/usr/bin/env bats

setup() {
  export RUNNER_TEMP="$BATS_TEST_TMPDIR" GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out"
  for step in plan publish; do
    python3 tests/shell/lib/extract-run-body.py .github/workflows/docker-promote.yml "$step" > "$RUNNER_TEMP/$step"
  done
  for step in platforms paths; do
    python3 tests/shell/lib/extract-run-body.py .github/workflows/docker-build.yml "$step" > "$RUNNER_TEMP/$step"
  done
  export GITHUB_STEP_SUMMARY="$RUNNER_TEMP/summary"
  export SCAN_JOBS='{}'
  export COMPONENTS='{"docker-build-one":"one","docker-build-two":"two"}'
  export RESULTS
  RESULTS=$(jq -nc '
    def build($n): ("sha256:" + ("a"*64)) as $d |
      {result:"success", outputs:{image_ref:("ghcr.io/test/" + $n + "@" + $d), tag:"v1.0.0", digest:$d,built_platforms:"linux/amd64,linux/arm64"}};
    {"release-please":{result:"success",outputs:{releases:({one:{version:"1.0.0"},two:{version:"1.0.0"}}|tojson),paths_released:"[\"one\",\"two\"]"}},
     "docker-build-one":build("one"),"docker-build-two":build("two"),
     "scan-one":{result:"success"},"scan-two":{result:"success"}} |
    reduce ["one","two"][] as $id (.;
      .["scan-"+$id].outputs = {scanned_ref:.["docker-build-"+$id].outputs.image_ref,
        policy_passed:"true",findings_count:"0",scanned_platforms:"linux/amd64,linux/arm64"})')
  cat > "$RUNNER_TEMP/docker" <<'STUB'
#!/usr/bin/env bash
if [[ "$3" == inspect ]]; then
  echo "$4" >> "$RUNNER_TEMP/inspected"
  if [[ "$4" == *"test/two@"* ]]; then
    case "${SECOND:-}" in
      missing) exit 1 ;;
      swapped) printf 'sha256:%064d\n' 2; exit 0 ;;
    esac
  fi
  printf 'sha256:%064d\n' 0 | tr 0 a
else
  echo "$*" >> "$RUNNER_TEMP/calls"
fi
STUB
  cat > "$RUNNER_TEMP/gh" <<'STUB'
#!/usr/bin/env bash
if [[ "$*" == *"/container/two/"* && "${SECOND:-}" == conflict ]]; then
  EXISTING=v1.0.0 EXISTING_DIGEST=b
fi
jq -nc --arg tag "${EXISTING:-sk-scan}" --arg sha "${EXISTING_DIGEST:-a}" \
  '[[{name:("sha256:"+($sha*64)),metadata:{container:{tags:($tag|split(","))}}}]]'
STUB
  chmod +x "$RUNNER_TEMP/docker" "$RUNNER_TEMP/gh"
  export PATH="$RUNNER_TEMP:$PATH"
}

@test "matrix validates the whole list and selects only requested runners" {
  for platforms in linux/amd64 linux/arm64 linux/amd64,linux/arm64 'linux/arm64/v8, linux/amd64'; do
    : > "$GITHUB_OUTPUT"
    run env PLATFORMS="$platforms" bash "$RUNNER_TEMP/platforms"
    [ "$status" -eq 0 ]
    actual=$(sed -n 's/^matrix=//p' "$GITHUB_OUTPUT" | jq -er '
      .include | select(all(.[]; .runs_on_input == ("runs_on_" + .arch))) | map(.platform) | join(",")')
    normalized="${platforms// /}"
    [ "$actual" = "${normalized/\/v8/}" ]
  done
  for bad in '' linux/amd64, linux/amd64,linux/arm linux/amd64,linux/amd64 linux/arm64/v7 linux/arm64x linux/arm64,windows/amd64; do
    : > "$GITHUB_OUTPUT"
    run env PLATFORMS="$bad" bash "$RUNNER_TEMP/platforms"
    [ "$status" -ne 0 ]
    [ ! -s "$GITHUB_OUTPUT" ]
  done
}

@test "root and nested COPY contexts exclude catalog changes and escaping symlinks" {
  cd "$RUNNER_TEMP"
  mkdir -p source/app .catalog/tests
  echo 'COPY . /' > source/app/Dockerfile
  for context in . app; do
    : > "$GITHUB_OUTPUT"
    CONTEXT="$context" DOCKERFILE=app/Dockerfile bash paths
    root=$(sed -n 's/^context=//p' out)
    [ "$root" = "$(realpath "source/$context")" ]
    [ "$(sed -n 's/^dockerfile=//p' out)" = "$(realpath source/app/Dockerfile)" ]
    before=$(tar -cf - -C "$root" . | shasum)
    touch .catalog/tests/unrelated
    [ "$before" = "$(tar -cf - -C "$root" . | shasum)" ]
  done
  ln -s ../.catalog source/escape
  run env CONTEXT=escape DOCKERFILE=app/Dockerfile bash paths
  [ "$status" -ne 0 ]
}

@test "failed, missing, cancelled or skipped required scans block all publication" {
  for state in failure skipped cancelled null; do
    changed=$(jq -c --arg state "$state" '.["scan-two"].result = $state' <<< "$RESULTS")
    run env RESULTS="$changed" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/promote.tsv" ]
  done
  changed=$(jq -c 'del(.["scan-two"])' <<< "$RESULTS")
  run env RESULTS="$changed" bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  [ ! -s "$RUNNER_TEMP/promote.tsv" ]
}

@test "successful blocking scans promote only the captured digest" {

  bash "$RUNNER_TEMP/plan"
  bash "$RUNNER_TEMP/publish"
  [ "$(wc -l < "$RUNNER_TEMP/calls")" -eq 2 ]
  for image in one two; do
    digest=$(jq -r --arg id "docker-build-$image" '.[$id].outputs.digest' <<< "$RESULTS")
    [[ "$(<"$RUNNER_TEMP/calls")" == *"-t ghcr.io/test/$image:v1.0.0 -t ghcr.io/test/$image:latest ghcr.io/test/$image@$digest"* ]]
  done
  RESULTS=$(jq -c '.["docker-build-one"].outputs.digest="sha256:" + ("b"*64)' <<< "$RESULTS")
  run bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
}

@test "only a component outside paths_released may skip both build and scan" {
  RESULTS=$(jq -c '.["docker-build-two"].result="skipped" | .["scan-two"].result="skipped"' <<< "$RESULTS")
  run bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  RESULTS=$(jq -c '.["release-please"].outputs.paths_released="[\"one\"]"' <<< "$RESULTS")
  bash "$RUNNER_TEMP/plan"
  bash "$RUNNER_TEMP/publish"
  [ "$(wc -l < "$RUNNER_TEMP/calls")" -eq 1 ]
  [[ "$(<"$RUNNER_TEMP/calls")" != *test/two* ]]
}

@test "unsigned builds require a PR comment only for pull requests and always check OIDC" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/integration.yml assert-unsigned > "$RUNNER_TEMP/assert"
  cat > "$RUNNER_TEMP/gh" <<'STUB'
#!/usr/bin/env bash
printf '{"name":"test / %s","conclusion":"%s"}\n' \
  post-comment "$POST" "sign and publish moving tags" "$SIGN" "resolve tag" "$CHECK"
STUB
  chmod +x "$RUNNER_TEMP/gh"
  export EVENT POST SIGN=skipped CHECK=success REPO=org/project RUN_ID=1 CALLER=test
  for EVENT in push workflow_dispatch pull_request; do
    POST=skipped
    if [[ "$EVENT" == pull_request ]]; then POST=success; fi
    bash "$RUNNER_TEMP/assert"
    for wrong in POST=failure POST=cancelled SIGN=success CHECK=failure CHECK=skipped; do
      run env "$wrong" bash "$RUNNER_TEMP/assert"
      [ "$status" -ne 0 ]
    done
    if [[ "$POST" == success ]]; then POST=skipped; else POST=success; fi
    run bash "$RUNNER_TEMP/assert"
    [ "$status" -ne 0 ]
  done
}

@test "late releases retain their immutable tag and never roll latest back" {
  bash "$RUNNER_TEMP/plan"
  for tag in v2.0.0 v1.2.0 v1.0.0; do
    : > "$RUNNER_TEMP/calls"
    EXISTING="$tag" bash "$RUNNER_TEMP/publish"
    [ "$(wc -l < "$RUNNER_TEMP/calls")" -eq 2 ]
    if [[ "$tag" == v1.0.0 ]]; then
      grep -q ':latest' "$RUNNER_TEMP/calls"
    else
      ! grep -q ':latest' "$RUNNER_TEMP/calls"
    fi
  done
  : > "$RUNNER_TEMP/calls"
  run env EXISTING=v1.0.0 EXISTING_DIGEST=b bash "$RUNNER_TEMP/publish"
  [ "$status" -ne 0 ]
  [ ! -s "$RUNNER_TEMP/calls" ]
}

@test "a missing, replaced or conflicting second candidate prevents even the first write" {
  bash "$RUNNER_TEMP/plan"
  for failure in missing swapped conflict; do
    run env SECOND="$failure" bash "$RUNNER_TEMP/publish"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/calls" ]
  done
}

@test "recovery verifies existing version tags without rewriting them and can repair latest alone" {
  bash "$RUNNER_TEMP/plan"
  EXISTING='v1.0.0,latest' bash "$RUNNER_TEMP/publish"
  [ ! -s "$RUNNER_TEMP/calls" ]
  [ "$(grep -c ':v1.0.0$' "$RUNNER_TEMP/inspected")" -eq 2 ]
  [ "$(grep -c ':latest$' "$RUNNER_TEMP/inspected")" -eq 2 ]
  EXISTING=v1.0.0 bash "$RUNNER_TEMP/publish"
  [ "$(grep -c -- '--prefer-index=false .*:latest ' "$RUNNER_TEMP/calls")" -eq 2 ]
  ! grep -q ':v1.0.0' "$RUNNER_TEMP/calls"
}

@test "out-of-scope successful builds never enter the promotion plan" {
  for paths in '["one"]' '[]' '"one"' 'null'; do
    changed=$(jq -c --arg paths "$paths" '.["release-please"].outputs.paths_released=$paths' <<< "$RESULTS")
    run env RESULTS="$changed" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/promote.tsv" ]
  done
}

@test "automatic previews isolate PRs, sanitized collisions and reserved aliases" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/docker-build.yml resolve > "$RUNNER_TEMP/resolve"
  export DEFAULT_IMAGE=org/app INPUT_IMAGE='' IS_PRE=true PR_NUMBER='' INPUT_TAG='' DEFER=false
  for BRANCH in latest feat/foo feat-foo; do
    export BRANCH PRE_TAG PRE_MOVING
    tags=$(bash actions/compute-prerelease-tag/sanitize.sh "$BRANCH" 1234567)
    PRE_TAG=$(sed -n 's/^tag_with_sha=//p' <<< "$tags")
    PRE_MOVING=$(sed -n 's/^moving_tag=//p' <<< "$tags")
    bash "$RUNNER_TEMP/resolve"
  done
  [ "$(sed -n '/^moving_tag=preview-/p' "$GITHUB_OUTPUT" | sort -u | wc -l)" -eq 3 ]
  PR_NUMBER=42 bash "$RUNNER_TEMP/resolve"
  grep -qx 'moving_tag=pr-42' "$GITHUB_OUTPUT"
  grep -qx 'tag=pr-42-1234567' "$GITHUB_OUTPUT"
  for reserved in latest v2 1.2 v1.2.3 1.2.3 sk-scan-test pr-42 preview-foo; do
    run env INPUT_TAG="$reserved" bash "$RUNNER_TEMP/resolve"
    [ "$status" -ne 0 ]
  done
  INPUT_TAG=nightly PRE_MOVING='' bash "$RUNNER_TEMP/resolve"
}

@test "an explicitly empty release list cannot be bypassed by release_created" {
  export COMPONENTS='{"docker-build-one":"."}'
  RESULTS=$(jq -c 'del(.["docker-build-two"],.["scan-two"]) | .["release-please"].outputs={release_created:"true",tag_name:"v1.0.0",paths_released:"[]"}' <<< "$RESULTS")
  run bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  [ ! -s "$RUNNER_TEMP/promote.tsv" ]
  RESULTS=$(jq -c '.["release-please"].outputs.paths_released="[\".\"]"' <<< "$RESULTS")
  bash "$RUNNER_TEMP/plan"
  grep -F 'ghcr.io/test/one@' "$RUNNER_TEMP/promote.tsv"
}

@test "package fixtures retain SemVer metadata but build only isolated preview tags" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/package.yml resolve > "$RUNNER_TEMP/package"
  python3 tests/shell/lib/extract-run-body.py .github/workflows/docker-build.yml resolve > "$RUNNER_TEMP/resolve"
  export REPOSITORY=serverkraken/reusable-workflows MANIFEST=tests/fixtures/arena-package/package.yaml
  export INPUT_PREFIX=serverkraken/reusable-workflows/test-package-key GAME=example INPUT_TAG=v0.0.12345
  bash "$RUNNER_TEMP/package"
  grep -qx 'tag=v0.0.12345' "$GITHUB_OUTPUT"
  grep -qx 'image_tag=fixture-v0.0.12345' "$GITHUB_OUTPUT"
  [ "$(grep -Fxc '      tag: ${{ needs.plan.outputs.image_tag }}' .github/workflows/package.yml)" = 2 ]
  DEFAULT_IMAGE="$INPUT_PREFIX/game" INPUT_IMAGE='' IS_PRE=true PRE_MOVING='' INPUT_TAG=fixture-v0.0.12345 bash "$RUNNER_TEMP/resolve"
  grep -qx 'publish_tag=fixture-v0.0.12345' "$GITHUB_OUTPUT"
  : > "$GITHUB_OUTPUT"
  REPOSITORY=org/game bash "$RUNNER_TEMP/package"
  grep -qx 'image_tag=v0.0.12345' "$GITHUB_OUTPUT"
}

@test "missing, shared, partial, swapped and non-blocking scans prevent the first write" {
  for change in 'del(.["scan-one"].outputs)' '.["scan-two"].outputs=.["scan-one"].outputs' \
    '.["scan-two"].outputs.scanned_platforms="linux/amd64"' '.["scan-two"].outputs.policy_passed="false"' \
    '.["scan-two"].outputs.findings_count="1"'; do
    run env RESULTS="$(jq "$change" <<< "$RESULTS")" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/promote.tsv" ]
  done
  run env SCAN_JOBS='{"docker-build-two":"scan-one"}' bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  [ ! -s "$RUNNER_TEMP/promote.tsv" ]
}

@test "every staged build is mapped and its tag belongs to the released path" {
  run env COMPONENTS='{"docker-build-one":"one"}' RESULTS="$(jq '.["scan-two"].result="failure"' <<< "$RESULTS")" bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  [[ "$output" == *"unmapped"* ]]
  for mutation in '.["docker-build-one"].outputs.tag="v9.9.9"' 'del(.["release-please"].outputs.releases)'; do
    run env RESULTS="$(jq "$mutation" <<< "$RESULTS")" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/promote.tsv" ]
  done
  RESULTS=$(jq '.["release-please"].outputs.paths_released="[\"one\",\"chart\"]"' <<< "$RESULTS")
  COMPONENTS='{"docker-build-one":"one","docker-build-two":"one"}' bash "$RUNNER_TEMP/plan"
  [ "$(wc -l < "$RUNNER_TEMP/promote.tsv")" -eq 2 ]
}

@test "manual single-image recovery checks the independent expected tag" {
  export COMPONENTS='{}'
  RESULTS=$(jq '{"docker-build":.["docker-build-one"],"trivy-image":.["scan-one"]}' <<< "$RESULTS")
  run env EXPECTED_TAG=v1.0.1 bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  EXPECTED_TAG=v1.0.0 bash "$RUNNER_TEMP/plan"
  [ "$(wc -l < "$RUNNER_TEMP/promote.tsv")" -eq 1 ]
}

@test "promotion reports the actual scan policy violation without writing" {
  for reason in advisory severity scanners; do
    run env RESULTS="$(jq --arg reason "$reason" '.["scan-one"].outputs += {policy_passed:"false",policy_reason:$reason}' <<< "$RESULTS")" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/promote.tsv" ]
    case "$reason" in
      advisory) [[ "$output" == *"fail_on_findings=true"* ]] ;;
      severity) [[ "$output" == *"HIGH and CRITICAL"* ]] ;;
      scanners) [[ "$output" == *"vuln and secret"* ]] ;;
    esac
  done
}

signed_release_fixture() {
  export REQUIRE_EVIDENCE=true GITHUB_REPOSITORY=org/demo GITHUB_RUN_ID=21 GITHUB_RUN_ATTEMPT=2
  export CATALOG_SHA="$(printf 'a%.0s' {1..40})" SOURCE="$(printf 'b%.0s' {1..40})"
  RESULTS=$(jq -c '
    .["release-please"].outputs.releases |= (fromjson|map_values(.sha=env.SOURCE)|tojson) |
    reduce ["one","two"][] as $id (.;
      .["docker-build-"+$id].outputs |= (.source_sha=env.SOURCE | .signed="true" |
        .verified_release=({run:"org/demo/actions/runs/21",ref:.image_ref,source:env.SOURCE,
          catalog:env.CATALOG_SHA,tag:.tag,platforms:.built_platforms}|tojson)))' <<<"$RESULTS")
}

@test "direct release requires every signed component to match the verified push" {
  signed_release_fixture
  # The release-please output has version data, no per-component commit.
  RESULTS=$(jq -c '.["release-please"].outputs.releases |= (fromjson|map_values(del(.sha))|tojson)' <<<"$RESULTS")
  EXPECTED_SHA="$SOURCE" bash "$RUNNER_TEMP/plan"
  [ "$(wc -l < "$RUNNER_TEMP/promote.tsv")" -eq 2 ]
  for commit in "" 'invalid' "$CATALOG_SHA"; do
    run env EXPECTED_SHA="$commit" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/promote.tsv" ]
  done
  # A conflicting per-component commit or a different, internally consistent
  # signed build cannot override the verified push.
  for change in \
    '.["release-please"].outputs.releases |= (fromjson | .two.sha=env.CATALOG_SHA | tojson)' \
    '.["docker-build-two"].outputs |= (.source_sha=env.CATALOG_SHA | .verified_release |= (fromjson | .source=env.CATALOG_SHA | tojson))'; do
    run env EXPECTED_SHA="$SOURCE" RESULTS="$(jq -c "$change" <<<"$RESULTS")" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
    [ ! -s "$RUNNER_TEMP/promote.tsv" ]
  done
}

@test "retry uses this run's signed evidence for the same scan even on a later attempt" {
  signed_release_fixture
  bash "$RUNNER_TEMP/plan"
  [ "$(wc -l < "$RUNNER_TEMP/promote.tsv")" -eq 2 ]
  for mismatch in GITHUB_RUN_ID=99 GITHUB_REPOSITORY=org/other CATALOG_SHA=other; do
    run env "$mismatch" bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
  done
  for field in run ref source catalog tag platforms; do
    bad=$(jq -c --arg field "$field" '.["docker-build-two"].outputs.verified_release |=
      (fromjson | .[$field]="other" | tojson)' <<<"$RESULTS")
    RESULTS="$bad" run bash "$RUNNER_TEMP/plan"
    [ "$status" -ne 0 ]
  done
  bad=$(jq -c '.["docker-build-one"].outputs.signed="false"' <<<"$RESULTS")
  RESULTS="$bad" run bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  [ ! -s "$RUNNER_TEMP/promote.tsv" ]
}

@test "a workflow_run cannot mix source commits even when the caller omits expected_sha" {
  export VERIFIED_PUSH=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa GITHUB_EVENT_NAME=workflow_run
  RESULTS=$(jq '(.["docker-build-one"],.["docker-build-two"]).outputs.source_sha=env.VERIFIED_PUSH' <<<"$RESULTS")
  bash "$RUNNER_TEMP/plan"
  [ "$(wc -l < "$RUNNER_TEMP/promote.tsv")" -eq 2 ]
  run env RESULTS="$(jq '.["docker-build-one"].outputs.source_sha=("b"*40)' <<<"$RESULTS")" bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
  run env EXPECTED_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb bash "$RUNNER_TEMP/plan"
  [ "$status" -ne 0 ]
}

@test "prerelease tags cannot be combined with deferred release publication" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/docker-build.yml resolve > "$RUNNER_TEMP/resolve"
  run env DEFAULT_IMAGE=org/app INPUT_IMAGE='' IS_PRE=true INPUT_TAG=fixture PRE_MOVING='' DEFER=true bash "$RUNNER_TEMP/resolve"
  [ "$status" -ne 0 ]
  [[ "$output" == *"defer_publication requires a release build"* ]]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "direct releases stage first, refuse digest conflicts and verify their final tags" {
  local wf=.github/workflows/docker-build.yml
  python3 tests/shell/lib/extract-run-body.py "$wf" resolve > "$RUNNER_TEMP/resolve"
  yq -r '.jobs.merge.steps[] | select(.id=="publish") | .run' "$wf" > "$RUNNER_TEMP/direct"
  export DEFAULT_IMAGE=org/app INPUT_IMAGE='' IS_PRE=false INPUT_TAG=v1.0.0 PRE_MOVING='' GITHUB_RUN_ID=123 GITHUB_RUN_ATTEMPT=2
  bash "$RUNNER_TEMP/resolve"
  grep -q '^publish_tag=sk-scan-123-2-' "$GITHUB_OUTPUT"
  export DIGEST="sha256:$(printf 'a%.0s' {1..64})" MOVING='' OWNER_TYPE=Organization IMG=ghcr.io/test/one TAG=v1.0.0
  run env EXISTING=v1.0.0 EXISTING_DIGEST=b bash "$RUNNER_TEMP/direct"
  [ "$status" -ne 0 ]
  [ ! -s "$RUNNER_TEMP/calls" ]
  EXISTING=v1.0.0,latest bash "$RUNNER_TEMP/direct"
  [ ! -s "$RUNNER_TEMP/calls" ]
  bash "$RUNNER_TEMP/direct"
  grep -F -- "-t $IMG:$TAG -t $IMG:latest $IMG@$DIGEST" "$RUNNER_TEMP/calls"
  grep -Fx "$IMG:$TAG" "$RUNNER_TEMP/inspected"
}

@test "a replay never moves another PR revision's alias or reports a publication" {
  yq -r '.jobs.merge.steps[] | select(.id=="publish") | .run' .github/workflows/docker-build.yml > "$RUNNER_TEMP/direct"
  cat > "$RUNNER_TEMP/gh" <<'STUB'
#!/usr/bin/env bash
jq -n '{state:env.STATE,head:{sha:env.CURRENT}}'
STUB
  export GITHUB_EVENT_NAME=pull_request GITHUB_REPOSITORY=org/demo PR=7 STATE=open
  export HEAD_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa CURRENT=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  export DIGEST="sha256:$(printf 'a%.0s' {1..64})" MOVING=pr-7 IS_PRE=true IMG=ghcr.io/test/one
  touch "$GITHUB_OUTPUT"
  bash "$RUNNER_TEMP/direct"
  STATE=closed CURRENT="$HEAD_SHA" bash "$RUNNER_TEMP/direct"
  [ ! -s "$RUNNER_TEMP/calls" ]
  [ ! -s "$GITHUB_OUTPUT" ]
  CURRENT="$HEAD_SHA" bash "$RUNNER_TEMP/direct"
  grep -Fx "moving_ref=$IMG:$MOVING" "$GITHUB_OUTPUT"
}
