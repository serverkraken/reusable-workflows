#!/usr/bin/env bats

# Der Schritt `clippy` in lint-rust.yml setzt die Schalter workspace, locked und
# all_targets um. Der Helfer zieht den run-Rumpf aus der Workflow-YAML und ruft
# ihn mit einem Stub-cargo auf; geprueft werden die uebergebenen Argumente und
# die Ausgabe `command=` fuer die Summary.

setup() {
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/bin"
  WORK="$(cd "$WORK" && pwd -P)"
  : > "$WORK/out"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$BATS_TEST_DIRNAME/../../.github/workflows/lint-rust.yml" clippy \
    > "$WORK/clippy.sh"

  # Stub-cargo: schreibt jedes Argument in eine eigene Zeile nach $WORK/argv.
  cat > "$WORK/bin/cargo" <<STUB
#!/usr/bin/env bash
printf '%s\n' "\$@" > "$WORK/argv"
STUB
  chmod +x "$WORK/bin/cargo"

  SK_WORKSPACE=false
  SK_LOCKED=false
  SK_ALL_TARGETS=false
  CLIPPY_ARGS='-D warnings'
}

teardown() { cd /; rm -rf "$WORK"; }

# clippy: ruft den Rumpf mit den aktuellen SK_*- und CLIPPY_ARGS-Werten auf.
clippy() {
  rm -f "$WORK/argv"
  : > "$WORK/out"
  run env PATH="$WORK/bin:$PATH" \
    SK_WORKSPACE="$SK_WORKSPACE" SK_LOCKED="$SK_LOCKED" \
    SK_ALL_TARGETS="$SK_ALL_TARGETS" CLIPPY_ARGS="$CLIPPY_ARGS" \
    GITHUB_OUTPUT="$WORK/out" bash "$WORK/clippy.sh"
}

# argv_line: die Argumente von cargo, mit Leerzeichen verbunden.
argv_line() { paste -sd' ' "$WORK/argv"; }

@test "clippy: Default unverändert" {
  clippy
  [ "$status" -eq 0 ]
  [ "$(argv_line)" = "clippy --no-deps -- -D warnings" ]
  grep -qx 'command=cargo clippy' "$WORK/out"
}

@test "clippy: alle drei" {
  SK_WORKSPACE=true SK_LOCKED=true SK_ALL_TARGETS=true clippy
  [ "$status" -eq 0 ]
  [ "$(argv_line)" = "clippy --no-deps --workspace --all-targets --locked -- -D warnings" ]
  grep -qx 'command=cargo clippy --workspace --all-targets --locked' "$WORK/out"
}

@test "clippy: nur locked" {
  SK_LOCKED=true clippy
  [ "$status" -eq 0 ]
  [ "$(argv_line)" = "clippy --no-deps --locked -- -D warnings" ]
  grep -qx 'command=cargo clippy --locked' "$WORK/out"
}

@test "clippy: nur workspace" {
  SK_WORKSPACE=true clippy
  [ "$status" -eq 0 ]
  [ "$(argv_line)" = "clippy --no-deps --workspace -- -D warnings" ]
  grep -qx 'command=cargo clippy --workspace' "$WORK/out"
}

@test "clippy: nur all_targets" {
  SK_ALL_TARGETS=true clippy
  [ "$status" -eq 0 ]
  [ "$(argv_line)" = "clippy --no-deps --all-targets -- -D warnings" ]
  grep -qx 'command=cargo clippy --all-targets' "$WORK/out"
}

@test "clippy: CLIPPY_ARGS bleibt Argument, kein Code" {
  CLIPPY_ARGS='-D warnings || true #' clippy
  [ "$(tail -n 5 "$WORK/argv")" = "$(printf '%s\n' -D warnings '||' true '#')" ]
}

# --- test-rust.yml: Schritte coverage, mise-secrets und mise-reason ----------
# Der Rumpf von `id: coverage` laeuft mit Stub-cargo und Stub-cargo-llvm-cov.
# Beide schreiben Programmname und Argumente nach $WORK/argv und legen eine
# llvm-cov.json mit 100 % Zeilenabdeckung an; so zeigt argv, WER aufgerufen wurde.

setup_test_rust() {
  RUN="$WORK/run"
  mkdir -p "$RUN"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$BATS_TEST_DIRNAME/../../.github/workflows/test-rust.yml" coverage \
    > "$WORK/coverage.sh"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$BATS_TEST_DIRNAME/../../.github/workflows/test-rust.yml" mise-secrets \
    > "$WORK/mise-secrets.sh"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$BATS_TEST_DIRNAME/../../.github/workflows/test-rust.yml" mise-reason \
    > "$WORK/mise-reason.sh"
  for prog in cargo cargo-llvm-cov; do
    cat > "$WORK/bin/$prog" <<STUB
#!/usr/bin/env bash
{ printf '%s\n' "$prog"; printf '%s\n' "\$@"; } > "$WORK/argv"
echo "$prog" >> "$WORK/calls"
printf '%s' '{"data":[{"totals":{"lines":{"covered":1,"count":1,"percent":100},"functions":{"covered":1,"count":1},"regions":{"covered":1,"count":1}}}]}' > llvm-cov.json
STUB
    chmod +x "$WORK/bin/$prog"
  done
}

# coverage: ruft den Rumpf mit SK_WORKSPACE, SK_LOCKED, SK_TOOLS_FROM_MISE auf.
coverage() {
  rm -f "$WORK/argv" "$WORK/calls" "$RUN/llvm-cov.json"
  : > "$WORK/out"
  run env -C "$RUN" PATH="$WORK/bin:$PATH" THRESHOLD=0 \
    SK_WORKSPACE="${SK_WORKSPACE:-false}" SK_LOCKED="${SK_LOCKED:-false}" \
    SK_TOOLS_FROM_MISE="${SK_TOOLS_FROM_MISE:-false}" \
    GITHUB_OUTPUT="$WORK/out" bash "$WORK/coverage.sh"
}

@test "llvm-cov: Default unverändert" {
  setup_test_rust
  coverage
  [ "$status" -eq 0 ]
  [ "$(paste -sd' ' "$WORK/argv")" = "cargo llvm-cov --json --summary-only --output-path llvm-cov.json" ]
}

@test "llvm-cov: workspace und locked" {
  setup_test_rust
  SK_WORKSPACE=true SK_LOCKED=true coverage
  [ "$status" -eq 0 ]
  [ "$(paste -sd' ' "$WORK/argv")" = "cargo llvm-cov --workspace --locked --json --summary-only --output-path llvm-cov.json" ]
}

@test "llvm-cov: tools_from_mise ruft das Programm direkt" {
  setup_test_rust
  SK_TOOLS_FROM_MISE=true coverage
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$WORK/argv")" = "cargo-llvm-cov" ]
  [ "$(sed -n 2p "$WORK/argv")" = "llvm-cov" ]
  [ "$(cat "$WORK/calls")" = "cargo-llvm-cov" ]
}

# mise_secrets: ruft den Rumpf von `id: mise-secrets` auf.
mise_secrets() {
  : > "$WORK/out"
  run env GITHUB_OUTPUT="$WORK/out" SK_TOOLS_FROM_MISE="$1" \
    CLIENT_ID="$2" PRIVATE_KEY="$3" bash "$WORK/mise-secrets.sh"
}

@test "Secrets fehlen bei tools_from_mise" {
  setup_test_rust
  mise_secrets true "" "key"
  [ "$status" -eq 1 ]
  [[ "$output" == *"tools_from_mise is set, but the secrets release_please_app_client_id and release_please_app_private_key are missing — pass them (secrets: inherit)"* ]]
  grep -qx 'failure_reason=secrets_missing' "$WORK/out"
}

@test "Secrets egal ohne tools_from_mise" {
  setup_test_rust
  mise_secrets false "" ""
  [ "$status" -eq 0 ]
}

@test "Secrets vorhanden" {
  setup_test_rust
  mise_secrets true "id" "key"
  [ "$status" -eq 0 ]
}

@test "mise-reason übernimmt den Code" {
  setup_test_rust
  : > "$WORK/out"
  mkdir -p "$WORK/tmp"
  printf 'tool_missing\n' > "$WORK/tmp/mise-tools.reason"
  run env GITHUB_OUTPUT="$WORK/out" RUNNER_TEMP="$WORK/tmp" bash "$WORK/mise-reason.sh"
  [ "$status" -eq 0 ]
  grep -qx 'failure_reason=tool_missing' "$WORK/out"
}

@test "mise-reason ohne Datei" {
  setup_test_rust
  : > "$WORK/out"
  mkdir -p "$WORK/tmp"
  run env GITHUB_OUTPUT="$WORK/out" RUNNER_TEMP="$WORK/tmp" bash "$WORK/mise-reason.sh"
  [ "$status" -eq 0 ]
  ! grep -q 'failure_reason' "$WORK/out"
}

@test "mise-reason schreibt keinen mehrzeiligen Inhalt" {
  setup_test_rust
  : > "$WORK/out"
  mkdir -p "$WORK/tmp"
  printf 'tool_missing\nevil=1\n' > "$WORK/tmp/mise-tools.reason"
  run env GITHUB_OUTPUT="$WORK/out" RUNNER_TEMP="$WORK/tmp" bash "$WORK/mise-reason.sh"
  [ "$status" -eq 0 ]
  ! grep -q 'evil' "$WORK/out"
  ! grep -q 'failure_reason' "$WORK/out"
}

@test "mise-reason verwirft ungültige Zeichen" {
  setup_test_rust
  : > "$WORK/out"
  mkdir -p "$WORK/tmp"
  printf 'Tool-Missing\n' > "$WORK/tmp/mise-tools.reason"
  run env GITHUB_OUTPUT="$WORK/out" RUNNER_TEMP="$WORK/tmp" bash "$WORK/mise-reason.sh"
  [ "$status" -eq 0 ]
  ! grep -q 'failure_reason' "$WORK/out"
}

@test "mise-reason: Rumpf in test-rust und lint-shell gleich" {
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$BATS_TEST_DIRNAME/../../.github/workflows/lint-shell.yml" mise-reason \
    > "$WORK/lint-shell.mise-reason.sh"
  setup_test_rust
  diff "$WORK/lint-shell.mise-reason.sh" "$WORK/mise-reason.sh"
}

@test "Job-Output fasst alle Gründe zusammen" {
  # Die Zeile unter jobs.test.outputs (die Workflow-Ebene hat `value:` statt der Kette).
  line="$(grep -m1 '^      failure_reason: \${{ steps\.' "$BATS_TEST_DIRNAME/../../.github/workflows/test-rust.yml")"
  [ -n "$line" ]
  for s in mise-secrets toolchain-file toolchain-check mise-reason; do
    [[ "$line" == *"steps.${s}.outputs.failure_reason"* ]]
  done
}

@test "coverage rejects stale, missing, empty and malformed reports and preserves tool failure" {
  setup_test_rust
  cat > "$WORK/bin/cargo" <<'STUB'
#!/usr/bin/env bash
if [[ "$REPORT" != none ]]; then printf '%s' "$REPORT" > llvm-cov.json; fi
exit "${RC:-0}"
STUB
  for report in none '' '{' '{}' '{"data":[{"totals":{"lines":{"count":0,"percent":100}}}]}' \
    '{"data":[{"totals":{"lines":{"count":2,"percent":"99"}}}]}'; do
    echo '{"data":[{"totals":{"lines":{"count":3,"percent":100}}}]}' > "$RUN/llvm-cov.json"
    : > "$WORK/out"
    run env -C "$RUN" PATH="$WORK/bin:$PATH" REPORT="$report" THRESHOLD=80 \
      GITHUB_OUTPUT="$WORK/out" bash "$WORK/coverage.sh"
    [ "$status" -eq 1 ]
    [[ "$output" == *"valid line coverage"* ]]
    [[ "$(<"$WORK/out")" == *coverage_pct=N/A* ]]
  done
  run env -C "$RUN" PATH="$WORK/bin:$PATH" RC=17 REPORT=none THRESHOLD=80 \
    GITHUB_OUTPUT="$WORK/out" bash "$WORK/coverage.sh"
  [ "$status" -eq 17 ]
}

@test "coverage compares full precision at the threshold" {
  setup_test_rust
  cat > "$WORK/bin/cargo" <<'STUB'
#!/usr/bin/env bash
printf '{"data":[{"totals":{"lines":{"count":100000,"percent":%s}}}]}' "$PCT" > llvm-cov.json
STUB
  for pair in 79.998:1 79.999:0 80.001:0; do
    run env -C "$RUN" PATH="$WORK/bin:$PATH" PCT="${pair%:*}" THRESHOLD=79.999 \
      GITHUB_OUTPUT="$WORK/out" bash "$WORK/coverage.sh"
    [ "$status" -eq "${pair#*:}" ]
  done
}

@test "workspace strict lint permits the same dependency coverage as cargo clippy locally" {
  export INCLUDE_DEPS=true
  SK_WORKSPACE=true SK_ALL_TARGETS=true SK_LOCKED=true clippy
  [ "$status" -eq 0 ]
  [ "$(argv_line)" = "clippy --workspace --all-targets --locked -- -D warnings" ]
}
