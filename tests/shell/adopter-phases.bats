#!/usr/bin/env bats

# Exercise rendered scripts with a real merge tree. The API fixture represents
# the prior push, never a PR check of the candidate.
setup() {
  export GITHUB_REPOSITORY=serverkraken/werft-api BRANCH=main
  export GITHUB_EVENT_NAME=pull_request DRAFT=false
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out" GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary"
  export PATH="$BATS_TEST_TMPDIR:$PATH"
  scripts/onboard-detect.sh --profile-json tests/fixtures/onboard/service-with-helm |
    jq '.ci.integration_task="journey"' > "$BATS_TEST_TMPDIR/profile"
  bash scripts/onboard-render.sh "$PWD" "$BATS_TEST_TMPDIR" "$BATS_TEST_TMPDIR/profile" v5
  cd "$BATS_TEST_TMPDIR"
  file=.github/workflows/ci.yml
  yq -r '.jobs.scope.steps[1].run' "$file" > scope.py
  yq -r '.jobs.summary.steps[0].run' "$file" > check
  EXPECTED=$(yq -r '.jobs.summary.steps[0].env.EXPECTED' "$file")
  export EXPECTED
  cat > gh <<'STUB'
#!/usr/bin/env bash
case "$2" in
  */workflows/*) echo "{\"total_count\":1,\"workflow_runs\":[{\"id\":1,\"path\":\".github/workflows/ci.yml\",\"event\":\"push\",\"head_branch\":\"main\",\"head_repository\":{\"full_name\":\"$GITHUB_REPOSITORY\"},\"head_sha\":\"${PROOF:-$BASE}\",\"status\":\"completed\",\"conclusion\":\"success\"}]}" ;;
  */jobs*) echo "{\"total_count\":2,\"jobs\":[{\"name\":\"mise-integration / run\",\"conclusion\":\"${RESULT:-success}\"},{\"name\":\"ci / summary\",\"conclusion\":\"success\"}]}" ;;
  --method) echo "$*" >> status ;;
  *) exit 1 ;;
esac
STUB
  chmod +x gh
  git init -q
  git config user.name test
  git config user.email test@example.org
  git config commit.gpgsign false
  echo '{".":"0.11.0"}' > .release-please-manifest.json
  printf '# Changelog\n\n## [0.11.0]\n\nPrevious\n' > CHANGELOG.md
  touch Cargo.lock
  git add CHANGELOG.md .release-please-manifest.json Cargo.lock
  git commit -qm base
  BASE=$(git rev-parse HEAD)
  export BASE
  echo '{".":"0.11.1"}' > .release-please-manifest.json
  printf '# Changelog\n\n## [0.11.1](https://github.com/serverkraken/werft-api/compare/v0.11.0...v0.11.1) (2026-12-22)\n\nChanges\n\n## [0.11.0]\n\nPrevious\n' > CHANGELOG.md
  git commit -qam version
}

select_scope() {
  python3 scope.py
  [ "$(tail -1 "$GITHUB_OUTPUT")" = "scope=$1" ]
}

@test "only a complete matching successful baseline can shorten ready integration" {
  select_scope metadata-v1
  RESULT=skipped select_scope full-v1
  RESULT=failure select_scope full-v1
  PROOF=foreign select_scope full-v1
  DRAFT=true select_scope draft-v1
  GITHUB_EVENT_NAME=push select_scope full-v1
  echo 'change' >> Cargo.lock
  git commit --amend -qam mixed
  select_scope full-v1
}

@test "version keys, old changelog and tree paths are checked before reducing integration" {
  echo '{".":"0.11.1","other":"1.0.0"}' > .release-please-manifest.json
  git commit --amend -qam extra
  select_scope full-v1
  echo '{".":"0.11.1"}' > .release-please-manifest.json
  echo 'changed history' >> CHANGELOG.md
  git commit --amend -qam modified
  select_scope full-v1
  git mv CHANGELOG.md release.md
  git commit --amend -qm renamed
  select_scope full-v1
}

@test "draft, ready, red and main never accept missing or unexpected jobs" {
  export SHA=abc GITHUB_SERVER_URL=https://github.com GITHUB_RUN_ID=123
  RESULTS=$(jq -cn --arg jobs "$EXPECTED" '$jobs|split(",")|map({key:.,value:{result:"success"}})|from_entries')
  export RESULTS
  SCOPE=full-v1 bash check
  [[ "$(tail -1 status)" == *state=success* ]]
  RESULTS=$(jq -c '."mise-integration".result="skipped"' <<< "$RESULTS")
  DRAFT=true SCOPE=draft-v1 bash check
  [ "$(wc -l < status)" -eq 1 ]
  SCOPE=metadata-v1 bash check
  run env SCOPE=full-v1 bash check
  [ "$status" -ne 0 ]
  [[ "$(tail -1 status)" == *state=failure* ]]
  run env SCOPE=metadata-v1 GITHUB_EVENT_NAME=push bash check
  [ "$status" -ne 0 ]
  RESULTS=$(jq -c 'del(."secret-scan")' <<< "$RESULTS")
  run env SCOPE=metadata-v1 bash check
  [ "$status" -ne 0 ]
}
