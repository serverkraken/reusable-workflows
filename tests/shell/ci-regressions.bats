#!/usr/bin/env bats

setup() {
  export workflow=.github/workflows/integration.yml
  export extract=tests/shell/lib/extract-run-body.py
}

@test "negative fixtures reject empty, non-numeric and non-positive counts" {
  for i in 0 1 2; do
    python3 "$extract" "$workflow" assert_count "$i" > "$BATS_TEST_TMPDIR/check"
    for count in "" invalid 0 -1; do
      run env COUNT="$count" bash -e "$BATS_TEST_TMPDIR/check"
      [ "$status" -ne 0 ]
    done
    COUNT=1 bash -e "$BATS_TEST_TMPDIR/check"
  done
}

@test "Android verifies exactly the selected builds" {
  python3 "$extract" tests/fixtures/onboard/flutter-app/expected/.github/workflows/ci-android.yml verify > "$BATS_TEST_TMPDIR/check"
  export PATHS='["apps/a"]' JOBS='{"a":"apps/a","b":"apps/b"}'
  for results in 'skipped success' 'success failure' 'skipped cancelled' 'success success' 'success skipped'; do
    read -r a b <<< "$results"
    export RESULTS
    RESULTS=$(jq -nc --arg a "$a" --arg b "$b" '{scope:{result:"success"},a:{result:$a},b:{result:$b}}')
    run bash -e "$BATS_TEST_TMPDIR/check"
    if [[ "$results" == 'success skipped' ]]; then
      [ "$status" -eq 0 ]
    else
      [ "$status" -ne 0 ]
    fi
  done
  run env RESULTS='{"scope":{"result":"success"},"a":{"result":"success"}}' bash -e "$BATS_TEST_TMPDIR/check"
  [ "$status" -ne 0 ]
  PATHS='[]' RESULTS='{"scope":{"result":"success"},"a":{"result":"skipped"},"b":{"result":"skipped"}}' bash -e "$BATS_TEST_TMPDIR/check"
  PATHS='["apps/b","apps/a"]' RESULTS='{"scope":{"result":"success"},"a":{"result":"success"},"b":{"result":"success"}}' bash -e "$BATS_TEST_TMPDIR/check"
}

@test "a different SARIF location cannot satisfy the planted secret assertion" {
  python3 "$extract" "$workflow" assert_fixture > "$BATS_TEST_TMPDIR/check"
  cd "$BATS_TEST_TMPDIR"
  mkdir report
  for path in other aws-credentials.txt; do
    jq -nc --arg path "$path" '{runs:[{results:[{ruleId:"aws-access-key-id",locations:[{physicalLocation:{artifactLocation:{uri:$path}}}]}]}]}' > report/trivy-fs.sarif
    run bash -e check
    if [[ "$path" == other ]]; then [ "$status" != 0 ]; else [ "$status" = 0 ]; fi
  done
}

@test "platform gate follows the producing job and both effective platform sets" {
  python3 - <<'PY'
import runpy
module = runpy.run_path("tests/conventions/check-scan-covers-build.py")
defaults = {"docker-build.yml": "linux/amd64,linux/arm64", "trivy-image.yml": ""}
jobs = {"api": {"uses": "./docker-build.yml", "with": {}},
        "check": {"needs": "api", "uses": "./trivy-image.yml",
                  "with": {"image_ref": "${{ needs.api.outputs.image_ref }}"}}}
def expect(ok):
    try:
        assert module["verify"](jobs, defaults) == 1
        assert ok, jobs
    except ValueError:
        assert not ok, jobs
expect(False)
scan = jobs["check"]["with"]
scan["platforms"] = "linux/amd64"
expect(False)
scan["platforms"] = " linux/arm64/v8,linux/amd64"
expect(True)
scan["platforms"] = "${{ inputs.platforms }}"
expect(False)
jobs["api"]["with"]["platforms"] = "${{ inputs.platforms }}"
expect(True)
scan["image_ref"] = "${{ needs.worker.outputs.image_ref }}"
expect(False)
PY
}

@test "both renderers verify pinned contracts before touching caller files" {
  repo=$PWD
  scripts/onboard-detect.sh --profile-json tests/fixtures/onboard/service-with-helm > "$BATS_TEST_TMPDIR/profile"
  go build -o "$BATS_TEST_TMPDIR/cli" ./cmd/sk-workflows
  for pin in v4 v5.4.0 v5.5.0 v5 a6c4530e4b3304d71a7844a06881744549c814d4; do
    for engine in go bash; do
      target="$BATS_TEST_TMPDIR/$pin/$engine"
      mkdir -p "$target/.github/workflows"
      echo original > "$target/.github/workflows/ci.yml"
      if [[ "$engine" == go ]]; then
        run "$BATS_TEST_TMPDIR/cli" render "$repo" "$target" "$BATS_TEST_TMPDIR/profile" "$pin"
      else
        run bash scripts/onboard-render.sh "$repo" "$target" "$BATS_TEST_TMPDIR/profile" "$pin"
      fi
      case "$pin" in
        v4|v5.4.0|v5.5.0|a6c4530e4b3304d71a7844a06881744549c814d4)
          [ "$status" -ne 0 ]
          [[ "$output" == *"Incompatible catalog pin"* ]]
          if [[ "$pin" == v5.5.0 || "$pin" == a6c* ]]; then
            [[ "$output" == *"image-check.yml@"* ]]
          fi
          [ "$(<"$target/.github/workflows/ci.yml")" == original ]
          [ ! -e "$target/.github/workflows/release.yml" ]
          ;;
        *)
          [ "$status" -eq 0 ] || { echo "$output"; return 1; }
          grep -q "image-check.yml@$pin" "$target/.github/workflows/ci.yml"
          grep -q "docker-promote.yml@$pin" "$target/.github/workflows/release.yml"
          ;;
      esac
    done
  done
}

setup_release_candidate() {
  python3 "$extract" .github/workflows/semantic-release.yml candidate > "$BATS_TEST_TMPDIR/check"
  export BRANCH=main GITHUB_REPOSITORY=org/repo EXPECTED GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out"
  EXPECTED=$(git rev-parse HEAD)
  export GITHUB_EVENT_PATH="$BATS_TEST_TMPDIR/event" RUNNER_TEMP="$BATS_TEST_TMPDIR"
  cat > "$RUNNER_TEMP/gh" <<'STUB'
#!/usr/bin/env bash
if [[ "$*" == *issues* ]]; then
  echo "$ISSUES"
else
  base=main
  case "$*" in
    */pulls/8) base=other ;;
    */pulls/7) exit 22 ;;
    */pulls/6) base="" ;;
  esac
  jq -n --arg sha "$MERGE" --arg base "$base" --arg head "$HEAD_REPO" '{merged:true,merge_commit_sha:$sha,
    base:{ref:$base,repo:{full_name:"org/repo"}},head:{repo:{full_name:$head}}}'
fi
STUB
  chmod +x "$RUNNER_TEMP/gh"
  export PATH="$RUNNER_TEMP:$PATH" MERGE="$EXPECTED"
  jq -n --arg sha "$EXPECTED" '{workflow_run:{head_sha:$sha,head_branch:"main",event:"push",
    head_repository:{full_name:"org/repo"},status:"completed",conclusion:"success"}}' > "$RUNNER_TEMP/valid"
  export HEAD_REPO=org/repo ISSUES='[[{"number":9,"pull_request":{"merged_at":"today"}}]]'
  cp "$RUNNER_TEMP/valid" "$GITHUB_EVENT_PATH"
}

@test "release admission refuses delayed foreign and failed runs and mismatched merged candidates" {
  setup_release_candidate
  for expr in '.conclusion="failure"' '.conclusion="cancelled"' '.head_sha="old"' '.event="pull_request"' '.head_repository.full_name="x"' '.status="queued"'; do
    jq ".workflow_run |= ($expr)" "$RUNNER_TEMP/valid" > "$GITHUB_EVENT_PATH"
    run bash "$RUNNER_TEMP/check"
    [ "$status" -ne 0 ]
  done
  cp "$RUNNER_TEMP/valid" "$GITHUB_EVENT_PATH"
  run env HEAD_REPO=other/repo bash "$RUNNER_TEMP/check"
  [ "$status" -ne 0 ]
  run env MERGE=other bash "$RUNNER_TEMP/check"
  [ "$status" -ne 0 ]
  bash "$RUNNER_TEMP/check"
  grep -qx 'maintain=false' "$GITHUB_OUTPUT"
}

@test "only pending PRs merged into the verified branch count across pages" {
  setup_release_candidate
  export ISSUES='[[{"number":8,"pull_request":{"merged_at":"then"}},{"number":11},{"number":12,"pull_request":{"merged_at":null}}]]'
  bash "$RUNNER_TEMP/check"
  [ "$(cat "$GITHUB_OUTPUT")" = maintain=true ]
  : > "$GITHUB_OUTPUT"
  ISSUES=$(jq '. + [[{number:9,pull_request:{merged_at:"today"}}]]' <<<"$ISSUES")
  bash "$RUNNER_TEMP/check"
  [ "$(cat "$GITHUB_OUTPUT")" = maintain=false ]
}

@test "ambiguous candidates, missing branches and failed PR lookups block publication" {
  setup_release_candidate
  for number in 10 6 7; do
    run env ISSUES="$(jq --argjson n "$number" '. + [[{number:$n,pull_request:{merged_at:"today"}}]]' <<<"$ISSUES")" bash "$RUNNER_TEMP/check"
    [ "$status" -ne 0 ]
    [ ! -s "$GITHUB_OUTPUT" ]
  done
  run env ISSUES='[[]]' bash "$RUNNER_TEMP/check"
  [ "$status" -eq 0 ]
  [ "$(cat "$GITHUB_OUTPUT")" = maintain=true ]
}

@test "strict Helm lint and packaging use the same chart and values before ct and unittest" {
  python3 "$extract" .github/workflows/lint-helm.yml helm_lint > "$BATS_TEST_TMPDIR/check"
  cd "$BATS_TEST_TMPDIR"
  mkdir -p chart/ci
  touch chart/Chart.yaml chart/ci/minimal.yaml
  cat > helm <<'STUB'
#!/usr/bin/env bash
echo "$*" >> trace
if [[ "$1" == package ]]; then touch "$4/chart.tgz"; fi
STUB
  chmod +x helm
  export RUNNER_TEMP="$PWD" PATH="$PWD:$PATH" STRICT=true PACKAGE_CHECK=true CHARTS_DIR=chart LINT_VALUES=ci/minimal.yaml
  bash check
  grep -qx 'lint chart --strict -f chart/ci/minimal.yaml' trace
  [ "$(grep -c '^package chart --destination ' trace)" -eq 1 ]
  run env LINT_VALUES=missing bash check
  [ "$status" -ne 0 ]
  [ "$(wc -l < trace)" -eq 2 ]
}

@test "push B cannot publish A and late verified A remains admissible" {
  setup_release_candidate
  git init -q "$RUNNER_TEMP/model"
  cd "$RUNNER_TEMP/model"
  git -c user.email=test@example.com -c user.name=test commit -qm A --allow-empty
  MERGE=$(git rev-parse HEAD)
  git -c user.email=test@example.com -c user.name=test commit -qm B --allow-empty
  for sha in HEAD HEAD^; do
    EXPECTED=$(git rev-parse "$sha")
    jq --arg sha "$EXPECTED" '.workflow_run.head_sha=$sha' "$RUNNER_TEMP/valid" > "$GITHUB_EVENT_PATH"
    : > "$GITHUB_OUTPUT"
    bash "$RUNNER_TEMP/check"
    if [[ "$sha" == HEAD ]]; then
      [ "$(cat "$GITHUB_OUTPUT")" = skip=true ]
    else
      [ "$(cat "$GITHUB_OUTPUT")" = maintain=false ]
    fi
  done
  echo '{}' > .release-please-manifest.json
  git add .release-please-manifest.json
  git -c user.email=test@example.com -c user.name=test commit -qm C
  run bash "$RUNNER_TEMP/check"
  [ "$status" -ne 0 ]
}

@test "nightly validates the actual label and stack diagnostics with positive controls" {
  for step in probe-labels probe-stack; do
    python3 "$extract" .github/workflows/failure-paths-nightly.yml "$step" > "$BATS_TEST_TMPDIR/$step"
  done
  for dir in .github scripts tests; do ln -s "$PWD/$dir" "$BATS_TEST_TMPDIR/$dir"; done
  cd "$BATS_TEST_TMPDIR"
  bash probe-labels
  GITHUB_SHA=fixture GITHUB_OUTPUT="$PWD/out" bash probe-stack
}

@test "SDK publishing uses the verified workflow_run commit and rejects PRs and foreign pushes" {
  setup_release_candidate
  for atom in npm-publish python-wheel; do
    python3 "$extract" ".github/workflows/$atom.yml" source > "$RUNNER_TEMP/source"
    : > "$GITHUB_OUTPUT"
    cp "$RUNNER_TEMP/valid" "$GITHUB_EVENT_PATH"
    bash "$RUNNER_TEMP/source"
    [ "$(cat "$GITHUB_OUTPUT")" = "sha=$EXPECTED" ]
    for expr in '.event="pull_request"' '.head_branch="other"' '.head_repository.full_name="foreign/repo"' '.conclusion="failure"'; do
      jq ".workflow_run |= ($expr)" "$RUNNER_TEMP/valid" > "$GITHUB_EVENT_PATH"
      run bash "$RUNNER_TEMP/source"
      [ "$status" -ne 0 ]
    done
  done
}

@test "release tag must resolve to the checked merge even after a subsequent commit" {
  python3 "$extract" .github/workflows/semantic-release.yml verify-tags > "$BATS_TEST_TMPDIR/verify"
  cd "$BATS_TEST_TMPDIR"
  git init -q upstream
  git -C upstream -c user.email=test@example.com -c user.name=test commit -qm A --allow-empty
  git -C upstream tag v1.0.0
  git -C upstream -c user.email=test@example.com -c user.name=test commit -qm B --allow-empty
  git -C upstream tag v1.0.1
  git clone -q --no-tags upstream downstream
  cd downstream
  export EXPECTED RELEASES='{".":{"tag_name":"v1.0.0"}}'
  EXPECTED=$(git rev-parse HEAD^)
  bash ../verify
  run env RELEASES='{".":{"tag_name":"v1.0.1"}}' bash ../verify
  [ "$status" -ne 0 ]
  run env RELEASES='{}' bash ../verify
  [ "$status" -ne 0 ]
}
