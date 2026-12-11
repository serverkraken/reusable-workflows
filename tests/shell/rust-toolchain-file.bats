#!/usr/bin/env bats

load 'lib/assertions'
# Die Schritte `toolchain-file` und `toolchain-check` stehen inline in lint-rust
# und test-rust (die Atome checken den Katalog nicht aus). Der Helfer zieht den
# run-Rumpf aus der Workflow-YAML; getestet wird, was die Schritte tun: Exit-
# Code, $GITHUB_OUTPUT, Meldung.

setup() {
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/ws" "$WORK/bin"
  WORK="$(cd "$WORK" && pwd -P)"
  : > "$WORK/out"
  local atom step
  for atom in lint-rust test-rust; do
    for step in toolchain-file toolchain-check; do
      python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
        "$BATS_TEST_DIRNAME/../../.github/workflows/$atom.yml" "$step" \
        > "$WORK/$atom.$step.sh"
    done
  done
  cp "$WORK/lint-rust.toolchain-file.sh" "$WORK/read.sh"
  cp "$WORK/lint-rust.toolchain-check.sh" "$WORK/check.sh"

  cat > "$WORK/bin/rustc" <<'STUB'
#!/usr/bin/env bash
echo "rustc $RUSTC_V (20ddd0171 2026-11-25)"
STUB
  chmod +x "$WORK/bin/rustc"
}

teardown() { cd /; rm -rf "$WORK"; }

# read_file <wd>: Schritt toolchain-file wie auf dem Runner.
read_file() {
  local wd="${1:-.}"
  mkdir -p "$WORK/ws/$wd"
  cd "$WORK/ws/$wd"
  run env GITHUB_WORKSPACE="$WORK/ws" WD="$wd" GITHUB_OUTPUT="$WORK/out" \
    bash "$WORK/read.sh"
}

# check <channel> <rustc-version>
check() {
  cd "$WORK/ws"
  run env PATH="$WORK/bin:$PATH" CHANNEL="$1" SOURCE="rust-toolchain.toml" \
    RUSTC_V="$2" GITHUB_OUTPUT="$WORK/out" bash "$WORK/check.sh"
}

@test "Rümpfe in lint-rust und test-rust gleich" {
  diff "$WORK/lint-rust.toolchain-file.sh" "$WORK/test-rust.toolchain-file.sh"
  diff "$WORK/lint-rust.toolchain-check.sh" "$WORK/test-rust.toolchain-check.sh"
}

@test "channel und einzeilige components" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = ["rustfmt", "clippy", "llvm-tools-preview"]\nprofile = "minimal"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'channel=1.100.1' "$WORK/out"
  grep -qx 'components=rustfmt,clippy,llvm-tools-preview' "$WORK/out"
  grep -qx 'source=rust-toolchain.toml' "$WORK/out"
}

@test "ohne components" {
  printf '[toolchain]\nchannel = "stable"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'channel=stable' "$WORK/out"
  grep -qx 'components=' "$WORK/out"
}

@test "Altform als Kanalname" {
  printf '1.99.0\n' > "$WORK/ws/rust-toolchain"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'channel=1.99.0' "$WORK/out"
  grep -qx 'source=rust-toolchain' "$WORK/out"
}

@test "Altform als TOML" {
  printf '[toolchain]\nchannel = "nightly-2026-11-01"\n' > "$WORK/ws/rust-toolchain"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'channel=nightly-2026-11-01' "$WORK/out"
  grep -qx 'source=rust-toolchain' "$WORK/out"
}

@test "Datei eine Ebene höher" {
  printf '[toolchain]\nchannel = "1.100.1"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file crates/api
  [ "$status" -eq 0 ]
  grep -qx 'channel=1.100.1' "$WORK/out"
  grep -qx 'source=rust-toolchain.toml' "$WORK/out"
}

@test "keine Datei bis zur Wurzel" {
  # Falle: eine Datei ueber dem Workspace darf nicht gefunden werden.
  printf '[toolchain]\nchannel = "9.9.9"\n' > "$WORK/rust-toolchain.toml"
  read_file crates/api
  [ "$status" -eq 0 ]
  grep -qx 'channel=' "$WORK/out"
  refute_grep -q 'channel=9.9.9' "$WORK/out"
}

@test "mehrzeilige components mit Endkomma werden gelesen" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = [\n  "rustfmt",\n  "clippy", "llvm-tools-preview",\n]\nprofile = "minimal"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'components=rustfmt,clippy,llvm-tools-preview' "$WORK/out"
}

@test "mehrzeilige components ohne Endkomma, Kommentarzeile darin" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = ["rustfmt",\n  # fuer Lints\n  "clippy"]\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'components=rustfmt,clippy' "$WORK/out"
}

@test "mehrzeilige components mit schlechtem Namen" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = [\n  "rustfmt",\n  "rust fmt",\n]\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *"rust fmt"* ]]
  grep -qx 'failure_reason=unsupported_toolchain_file' "$WORK/out"
}

@test "mehrzeilige components mit Kommentar hinter dem Wert" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = [\n  "rustfmt", # fmt\n]\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "mehrzeilige components ohne schliessende Klammer" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = [\n  "rustfmt",\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "Verzeichnisname mit Zeilenumbruch wird abgewiesen" {
  printf '[toolchain]\nchannel = "1.100.1"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file "$(printf 'x\nchannel=evil')"
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
  refute_grep -q 'evil' "$WORK/out"
  [ "$(wc -l < "$WORK/out" | tr -d ' ')" -eq 1 ]
  grep -qx 'failure_reason=unsupported_toolchain_file' "$WORK/out"
}

@test "Verzeichnisname mit Doppelpunkten wird abgewiesen" {
  printf '[toolchain]\nchannel = "1.100.1"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file 'a::error::boom'
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
  [[ "$output" != *a::error::boom* ]]
  refute_grep -q 'source=' "$WORK/out"
}

@test "Altform: Kommentar und Leerzeilen vor [toolchain]" {
  printf '# Toolchain\n\n[toolchain]\nchannel = "1.99.0"\n' > "$WORK/ws/rust-toolchain"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'channel=1.99.0' "$WORK/out"
  grep -qx 'source=rust-toolchain' "$WORK/out"
}

@test "Altform: Kommentar als erste Zeile vor einem Kanalnamen" {
  printf '# Toolchain\n1.99.0\n' > "$WORK/ws/rust-toolchain"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *"first line"* ]]
  refute_grep -q '^channel=' "$WORK/out"
}

@test "path statt channel" {
  printf '[toolchain]\npath = "/opt/rust"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "kein channel" {
  printf '[toolchain]\ncomponents = ["rustfmt"]\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "Komponente mit Leerzeichen" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = ["rust fmt"]\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *"rust fmt"* ]]
}

@test "Komponente mit Semikolon" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = ["rustfmt;id"]\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "Kanal mit Dollar" {
  printf '[toolchain]\nchannel = "$(id)"\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
  refute_grep -q '^channel=' "$WORK/out"
}

@test "Kanal in der Altform mit Semikolon" {
  printf '1.99.0; id\n' > "$WORK/ws/rust-toolchain"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "einfache Anführungszeichen werden abgelehnt" {
  printf "[toolchain]\nchannel = '1.100.1'\n" > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "Kommentar hinter dem Wert wird abgelehnt" {
  printf '[toolchain]\nchannel = "1.100.1" # pinned\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "Kommentar hinter components wird abgelehnt" {
  printf '[toolchain]\nchannel = "1.100.1"\ncomponents = ["rustfmt"] # fmt\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "Kommentarzeilen und profile werden ignoriert" {
  printf '# Toolchain\n[toolchain]\n# Kanal\nchannel = "1.100.1"\nprofile = "minimal"\ntargets = ["wasm32-unknown-unknown"]\n' > "$WORK/ws/rust-toolchain.toml"
  read_file .
  [ "$status" -eq 0 ]
  grep -qx 'channel=1.100.1' "$WORK/out"
  grep -qx 'components=' "$WORK/out"
}

@test "beide Dateien in einem Verzeichnis" {
  printf '[toolchain]\nchannel = "1.100.1"\n' > "$WORK/ws/rust-toolchain.toml"
  printf '1.99.0\n' > "$WORK/ws/rust-toolchain"
  read_file .
  [ "$status" -eq 1 ]
  [[ "$output" == *unsupported_toolchain_file* ]]
}

@test "check: 1.100 passt auf 1.100.1" {
  check 1.100 1.100.1
  [ "$status" -eq 0 ]
  grep -qx 'version=1.100.1' "$WORK/out"
}

@test "check: 1.10 passt nicht auf 1.100.1" {
  check 1.10 1.100.1
  [ "$status" -eq 1 ]
  [[ "$output" == *toolchain_mismatch* ]]
  grep -qx 'failure_reason=toolchain_mismatch' "$WORK/out"
}

@test "check: exakt" {
  check 1.100.1 1.100.1
  [ "$status" -eq 0 ]
}

@test "check: stable wird nur ausgegeben" {
  check stable 1.101.0
  [ "$status" -eq 0 ]
  [[ "$output" == *1.101.0* ]]
}
