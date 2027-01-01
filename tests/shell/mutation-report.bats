#!/usr/bin/env bats

@test "all reporting jobs accept private runner labels and reject empty selections before checkout" {
  for target in weekly-mutation:mutation weekly-mutation:report report-main:report; do
    file=".github/workflows/${target%:*}.yml"
    job=${target#*:}
    [ "$(yq '.on.workflow_call.inputs.runs_on.default' "$file")" = '["ubuntu-latest"]' ]
    yq -r ".jobs.$job.steps[0].run" "$file" > "$BATS_TEST_TMPDIR/guard"
    RUNS_ON='["self-hosted","Linux","X64","low-performance"]' bash "$BATS_TEST_TMPDIR/guard"
    for bad in '[]' '[""]' '["self-hosted"," "]' 'null' '123' '["self-hosted",false]'; do
      RUNS_ON="$bad" run bash "$BATS_TEST_TMPDIR/guard"
      [ "$status" -ne 0 ]
    done
  done
}

@test "weekly mutations are advisory, survivors are tasks and malformed results fail" {
  export RUNNER_TEMP="$BATS_TEST_TMPDIR" GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary"
  file=.github/workflows/weekly-mutation.yml
  yq -o=json '.on' "$file" | jq -e 'keys == ["schedule","workflow_call","workflow_dispatch"]'
  python3 tests/shell/lib/extract-run-body.py "$file" checklist > "$RUNNER_TEMP/check"
  echo '{"schema_version":1,"files":[{"mutations":[{"status":"KILLED","id":"a"},{"status":"LIVED","id":"b"}]}]}' > "$RUNNER_TEMP/mutation.json"
  bash "$RUNNER_TEMP/check"
  [[ "$(cat "$RUNNER_TEMP/checklist.md")" == *'- [ ] `b`'* ]]
  [[ "$(cat "$GITHUB_STEP_SUMMARY")" != *'`a`'* ]]
  echo '{"schema_version":2}' > "$RUNNER_TEMP/mutation.json"
  run bash "$RUNNER_TEMP/check"
  [ "$status" -ne 0 ]
}

@test "main tracks one issue per failed workflow and closes it on recovery" {
  export PATH="$BATS_TEST_TMPDIR:$PATH" GH_REPO=org/repo CHECK_NAME=self-ci RUN_URL=run GITHUB_SHA=sha
  cat > "$BATS_TEST_TMPDIR/gh" <<'STUB'
#!/usr/bin/env bash
if [[ "$1 $2" == "issue list" ]]; then
  echo "$ISSUES"
elif [[ "$1" != api ]]; then
  echo "$1 $2 ${3:-}"
fi
STUB
  chmod +x "$BATS_TEST_TMPDIR/gh"
  export ISSUES='[{"number":1,"title":"CI auf main · validate"}]'
  RESULT=failure run bash scripts/report-regression.sh
  [[ "$output" == "issue create --label" ]]
  RESULT=success run bash scripts/report-regression.sh
  [ "$status" -eq 0 ] && [ -z "$output" ]
  export ISSUES='[{"number":2,"title":"CI auf main · self-ci"}]'
  RESULT=failure run bash scripts/report-regression.sh
  [ "$output" = "issue comment 2" ]
  RESULT=success run bash scripts/report-regression.sh
  [ "$output" = "issue close 2" ]
}
