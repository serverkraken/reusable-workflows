#!/usr/bin/env bats

# Schritt `tasks` aus mise-run.yml als gezogener run-Rumpf, mit falschem `mise`.
# GitHub startet run-Schritte ohne `shell:` als `bash -e {0}`; der Rumpf muss
# damit zurechtkommen: ein fehlschlagender Task setzt failure_reason=task_failed,
# beendet die Schleife (Rest = skipped) und erst danach endet der Schritt mit 1.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/bin" "$WORK/tmp"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$REPO_ROOT/.github/workflows/mise-run.yml" tasks > "$WORK/tasks.sh"
  [ -s "$WORK/tasks.sh" ]
  # Falsches mise: Task "bad" schlaegt mit 7 fehl, jeder andere laeuft durch.
  cat > "$WORK/bin/mise" <<'STUB'
#!/usr/bin/env bash
echo "mise $*" >> "$STUB_LOG"
if [[ "$2" == "bad" ]]; then echo "ERROR task failed"; exit 7; fi
exit 0
STUB
  chmod +x "$WORK/bin/mise"
  : > "$WORK/out"
  : > "$WORK/calls"
}

teardown() {
  rm -rf "$WORK"
}

# Wie der Runner: bash -e {0}.
run_tasks() {
  PATH="$WORK/bin:$PATH" STUB_LOG="$WORK/calls" TASKS="$1" RUNNER_TEMP="$WORK/tmp" \
    GITHUB_OUTPUT="$WORK/out" bash -e "$WORK/tasks.sh"
}

@test "failing task sets failure_reason=task_failed and exits 1" {
  run run_tasks '["ok1","bad"]'
  [ "$status" -eq 1 ]
  [[ "$output" == *"ERROR task failed"* ]]
  grep -qxF 'failure_reason=task_failed' "$WORK/out"
  grep -qxF 'failed_task=bad' "$WORK/out"
  grep -qxF 'passed_count=1' "$WORK/out"
}

@test "tasks after a failure are skipped, not run" {
  run run_tasks '["bad","later"]'
  [ "$status" -eq 1 ]
  if grep -qF 'later' "$WORK/calls"; then return 1; fi
  grep -qF "$(printf '2\tlater\tskipped')" "$WORK/tmp/mise-run/results.tsv"
  grep -qF "$(printf '1\tbad\tfailed')" "$WORK/tmp/mise-run/results.tsv"
}

@test "all tasks passing exits 0 without failure_reason" {
  run run_tasks '["a","b"]'
  [ "$status" -eq 0 ]
  grep -qxF 'passed_count=2' "$WORK/out"
  if grep -qF 'failure_reason' "$WORK/out"; then return 1; fi
}
