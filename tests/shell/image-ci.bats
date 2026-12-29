#!/usr/bin/env bats

setup() {
  export RUNNER_TEMP="$BATS_TEST_TMPDIR" GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out"
  for step in select report; do
    python3 tests/shell/lib/extract-run-body.py .github/workflows/image-ci.yml "$step" > "$RUNNER_TEMP/$step"
  done
  mkdir -p "$RUNNER_TEMP/.catalog/scripts" "$RUNNER_TEMP/.catalog/internal/adapters/imagescope"
  cp scripts/verified-scope.py "$RUNNER_TEMP/.catalog/scripts/"
  cp internal/adapters/imagescope/plan.py "$RUNNER_TEMP/.catalog/internal/adapters/imagescope/"
  export CATALOG_SHA=eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
  cd "$RUNNER_TEMP"
  export PAIRS='{"first":"scan1","second":"scan2"}' EXTRA='["smoke"]' REQUIRED='["scope","lint"]'
  export GITHUB_SHA=cccccccccccccccccccccccccccccccccccccccc
  export GITHUB_EVENT_NAME=pull_request DRAFT=false PHASE=finish METADATA=true ELIGIBLE=true
  export BRANCH=main GITHUB_REPOSITORY=org/repo RESULTS
  RESULTS=$(jq -cn '
    def image($name): ("sha256:" + ("a"*64)) as $d |
      {outputs:{digest:$d,digest_ref:("ghcr.io/org/" + $name + "@" + $d),signed:"true",source_sha:("c"*40),built_platforms:"linux/amd64"}};
    {scope:{outputs:{scope:"full"}},lint:{},smoke:{},first:image("first"),second:image("second"),
     scan1:{outputs:{findings_count:"0"}},scan2:{outputs:{findings_count:"0"}}} | .[].result="success" |
     .scan1.outputs.scanned_ref=.first.outputs.digest_ref | .scan2.outputs.scanned_ref=.second.outputs.digest_ref |
     (.scan1,.scan2).outputs += {policy_passed:"true",scanned_platforms:"linux/amd64"}')
}

@test "one report includes both verified digests and rejects incomplete or failed results" {
  bash report
  for image in first second; do grep -F "ghcr.io/org/$image@sha256:" images.md; done
  for expr in '.scan2.outputs=.scan1.outputs' '.scan1.outputs.scanned_platforms="linux/arm64"' 'del(.scan2)'  '.second.result="failure"' '.smoke.result="cancelled"' '.scan2.outputs.findings_count="1"' \
      '.lint.result="skipped"' '.first.outputs.digest_ref="ghcr.io/org/test:latest"' 'del(.first.outputs.digest)' \
      '.first.outputs.digest="sha256:" + ("b"*64)' '.scope.outputs.scope="unknown"'; do
    run env RESULTS="$(jq "$expr" <<< "$RESULTS")" bash report
    [ "$status" -ne 0 ]
  done
}

@test "draft and metadata scopes require every heavy job to be skipped, never on push" {
  for scope in draft metadata; do
    DRAFT=false
    if [[ "$scope" == draft ]]; then DRAFT=true; fi
    short=$(jq --arg scope "$scope" '.scope.outputs.scope=$scope | .scope.outputs.base_run="1" | .scope.outputs.base_extra="[\"smoke\"]" |
        (.first,.second,.scan1,.scan2,.smoke).result="skipped"' <<< "$RESULTS")
    RESULTS="$short" bash report
    run env GITHUB_EVENT_NAME=push RESULTS="$short" bash report
    [ "$status" -ne 0 ]
    run env RESULTS="$(jq '.smoke.result="failure"' <<< "$short")" bash report
    [ "$status" -ne 0 ]
  done
  run env METADATA=false RESULTS="$short" bash report
  [ "$status" -ne 0 ]
}

commit_fixture() {
  git add CHANGELOG.md .release-please-manifest.json
  git -c user.email=test@example.com -c user.name=test commit -qm fixture
}

@test "only a complete two-file bump with verified parent CI may reuse image checks" {
  git init -q
  printf '# Changelog\n\n## Previous\n' > CHANGELOG.md
  echo '{".":"1.0.0"}' > .release-please-manifest.json
  commit_fixture
  export BASE
  BASE=$(git rev-parse HEAD)
  printf '# Changelog\n\n## [1.0.1](https://github.com/org/repo/compare/v1.0.0...v1.0.1) (2026-01-01)\n\n## Previous\n' > CHANGELOG.md
  echo '{".":"1.0.1"}' > .release-please-manifest.json
  commit_fixture
  cat > gh <<'GH'
#!/usr/bin/env bash
if [[ "$*" == *'/jobs?'* ]]; then
  jq -n --arg status "${STATUS:-success}" '{total_count:11,jobs:(
    ["smoke / smoke amd64","smoke / smoke arm64",
    "first / build amd64","first / build arm64","second / build amd64","second / build arm64",
    "image-summary / image-ci","first / merge manifest list","second / merge manifest list",
    "scan1 / scan","scan2 / scan"] | map({name:.,conclusion:"success"}) | .[4].conclusion=$status)}'
elif [[ "$*" == */actions/runs/1 ]]; then
  jq -n --arg sha "$CATALOG_SHA" --arg scan "${SCAN_SHA:-$CATALOG_SHA}" '
    {referenced_workflows:(["image-ci","docker-build","trivy-image"] |
      map({path:("serverkraken/reusable-workflows/.github/workflows/"+. + ".yml@v5"),sha:(if .=="trivy-image" then $scan else $sha end)}))}'
else
  jq -n --arg sha "$BASE" '{total_count:1,workflow_runs:[{id:1,head_sha:$sha,head_branch:"main",event:"push",
    path:".github/workflows/ci.yml",head_repository:{full_name:"org/repo"},status:"completed",conclusion:"success"}]}'
fi
GH
  chmod +x gh
  export PATH="$PWD:$PATH"
  python3 -I select
  grep -qx base_run=1 out
  grep -qx scope=metadata out
  for var in SCAN_SHA=other EXTRA='["other"]'  STATUS=skipped STATUS=failure ELIGIBLE=false GITHUB_EVENT_NAME=push; do
    : > out
    env "$var" python3 -I select
    [ "$(cat out)" = scope=full ]
  done
  : > out
  DRAFT=true python3 -I select
  [ "$(cat out)" = scope=draft ]
  : > out
  touch Dockerfile
  git add Dockerfile
  git -c user.email=test@example.com -c user.name=test commit -qm mixed --amend
  python3 -I select
  [ "$(cat out)" = scope=full ]
}

@test "skip only the unselected pair on a PR, never its scan alone or on main" {
  RESULTS=$(jq '.scope.outputs.selected="[\"first\"]" | (.second,.scan2).result="skipped"' <<< "$RESULTS")
  bash report
  grep -F 'ghcr.io/org/first@' images.md
  ! grep -F 'ghcr.io/org/second@' images.md
  run env RESULTS="$(jq '.scan2.result="success"' <<< "$RESULTS")" bash report
  [ "$status" -ne 0 ]
  run env GITHUB_EVENT_NAME=push bash report
  [ "$status" -ne 0 ]
}

@test "both phases require one uniform source commit belonging to the current event" {
  export PR_HEAD=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
  for PHASE in finish comment; do
    export PHASE
    for value in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa "$PR_HEAD"; do
      head=$(jq --arg sha "$value" '.first.outputs.source_sha=$sha' <<< "$RESULTS")
      run env RESULTS="$head" bash report
      [ "$status" -ne 0 ]
      head=$(jq --arg sha "$value" '.second.outputs.source_sha=$sha' <<< "$head")
      run env GITHUB_EVENT_NAME=push RESULTS="$head" bash report
      [ "$status" -ne 0 ]
      run env RESULTS="$head" bash report
      if [[ "$value" == "$PR_HEAD" ]]; then [ "$status" -eq 0 ]; else [ "$status" -ne 0 ]; fi
    done
    bash report
  done
}

@test "an existing report closes on metadata, distinguishes selection failure and ignores stale revisions" {
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" "$BATS_TEST_DIRNAME/../../.github/workflows/image-ci.yml" publish > publish
  cat > gh <<'GH'
#!/usr/bin/env bash
case "$*" in
  *--method*) printf '%s\n' "$*" > sent ;;
  *issues*) echo "${COMMENTS:-[]}" ;;
  *) jq -n --arg sha "${CURRENT:-$SHA}" '{state:"open",head:{sha:$sha}}' ;;
esac
GH
  chmod +x gh
  export PATH="$PWD:$PATH" SHA="$GITHUB_SHA" GITHUB_SERVER_URL=https://github.com PR=14 GITHUB_RUN_ID=123
  export SELECT_STATE=success REPORT=success RESULTS='{"scope":{"outputs":{"scope":"metadata","base_run":"99"}}}'
  bash publish
  [ ! -e sent ]
  export COMMENTS='[[{"user":{"login":"github-actions[bot]"},"id":2,"body":"<!-- prerelease-image-comment -->"}]]'
  CURRENT=stale bash publish
  [ ! -e sent ]
  PHASE=select bash publish
  grep -q 'pending' sent
  bash publish
  grep -q 'PATCH.*issues/comments/2' sent
  grep -q 'actions/runs/99' sent
  PHASE=select SELECT_STATE=failure bash publish
  grep -q 'selection failed' sent
}

@test "every omitted build and scanner needs a matching full baseline" {
  export BASE=b PR_HEAD=h CATALOG_SHA=c FORCE_FULL=false SCOPE_MODE=enforce
  RESULTS=$(jq --arg merge "$GITHUB_SHA" '
    .scope.outputs.selected="[]" |
    .scope.outputs.proof=({base:"b",head:"h",merge:$merge,catalog:"c",run:222,schema:1,targets:["first","second"],selected:[]}|tojson) |
    (.first,.second,.scan1,.scan2).result="skipped"' <<< "$RESULTS")
  bash report
  grep -q 'verified base run 222' images.md
  for mismatch in BASE=old FORCE_FULL=true SCOPE_MODE=observe PR_HEAD=old CATALOG_SHA=other; do
    run env "$mismatch" bash report
    [ "$status" -ne 0 ]
  done
  run env RESULTS="$(jq '.first.result="failure"' <<< "$RESULTS")" bash report
  [ "$status" -ne 0 ]
}
