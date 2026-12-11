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

@test "clippy: CLIPPY_ARGS bleibt Argument, kein Code" {
  CLIPPY_ARGS='-D warnings || true #' clippy
  [ "$(tail -n 5 "$WORK/argv")" = "$(printf '%s\n' -D warnings '||' true '#')" ]
}
