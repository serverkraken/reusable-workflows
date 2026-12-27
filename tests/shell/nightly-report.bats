#!/usr/bin/env bats

setup() {
  export RUN_ID=42 ATTEMPT=2 SOURCE=0123456789012345678901234567890123456789
  export STARTED=2026-12-27T04:13:00Z CONCLUSION=failure
  export GITHUB_REPOSITORY=org/catalog GITHUB_SERVER_URL=https://github.com
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary" RUNNER_TEMP="$BATS_TEST_TMPDIR"
  export PATH="$BATS_TEST_TMPDIR:$PATH"
  cat > "$BATS_TEST_TMPDIR/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "api repos/org/catalog/contents/.github/workflows/failure-paths-nightly.yml?ref=$SOURCE -H Accept: application/vnd.github.raw+json")
    printf 'jobs:\n  test-image: {}\n  assert-image: {}\n  report-regressions: {}\n' ;;
  "api --paginate --slurp repos/org/catalog/actions/runs/42/attempts/2/jobs?per_page=100")
    cat "$RUNNER_TEMP/jobs" ;;
  *) exit 99 ;;
esac
STUB
  chmod +x "$BATS_TEST_TMPDIR/gh"
  jq -n '
    def job($id; $name; $result):
      {id:$id, name:$name, run_id:42, run_attempt:2, head_sha:env.SOURCE,
       status:"completed", started_at:env.STARTED, conclusion:$result};
    [{total_count:3,jobs:[job(1;"test-image / scan";"failure")]},
     {total_count:3,jobs:[job(2;"assert-image";"success"), job(3;"report-regressions";"success")]}]
  ' > "$RUNNER_TEMP/base"
  python3 tests/shell/lib/extract-run-body.py .github/workflows/nightly-report.yml report > "$RUNNER_TEMP/run"
}

evaluate() {
  : > "$GITHUB_STEP_SUMMARY"
  jq "$1" "$RUNNER_TEMP/base" > "$RUNNER_TEMP/jobs"
  run bash "$RUNNER_TEMP/run"
}

@test "nightly: a red fixture with a passing assertion reports success across pages" {
  evaluate .
  [ "$status" -eq 0 ]
  grep -F '1/1 assertions passed' "$GITHUB_STEP_SUMMARY"
  grep -F 'Fixture job failures: 1' "$GITHUB_STEP_SUMMARY"
  grep -F 'https://github.com/org/catalog/actions/runs/42/attempts/2' "$GITHUB_STEP_SUMMARY"
}

@test "nightly: an unsuccessful control blocks the report and links to the failing job" {
  for result in skipped cancelled failure timed_out; do
    evaluate ".[1].jobs[0].conclusion = \"$result\""
    [ "$status" -ne 0 ]
    grep -F "assert-image" "$GITHUB_STEP_SUMMARY"
    grep -F "job/2" "$GITHUB_STEP_SUMMARY"
    grep -F "$result" "$GITHUB_STEP_SUMMARY"
  done
  evaluate '.[1].jobs[1].conclusion = "failure"'
  [ "$status" -ne 0 ]
  grep -F 'report-regressions' "$GITHUB_STEP_SUMMARY"
}

@test "nightly: reject incomplete pages, missing or duplicate controls and foreign results" {
  for change in 'del(.[1])' 'del(.[1].jobs[0]) | .[].total_count=2' \
      '.[1].jobs[0].name="test-image / build"' '.[1].jobs[1].name="assert-image"' \
      '.[1].jobs[1].id=2' '.[1].jobs[0].run_attempt=1' '.[0].jobs[0].run_id=123' \
      '.[1].jobs[0].head_sha="old"' '.[1].jobs[0].status="queued"' \
      '.[1].jobs[0].started_at="2026-12-27T04:12:59Z"' '.[0].jobs[0].conclusion="cancelled"' \
      '.[0].jobs[0].conclusion="skipped"' '.[0].jobs[0].conclusion="success"'; do
    evaluate "$change"
    [ "$status" -ne 0 ]
  done
  CONCLUSION=cancelled evaluate .
  [ "$status" -ne 0 ]
}
