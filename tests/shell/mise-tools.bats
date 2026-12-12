#!/usr/bin/env bats

load 'lib/assertions'
# Unit tests for scripts/mise-tools.sh. Kein Netz, kein echtes mise: ein Stub
# beantwortet trust, ls, install und which und protokolliert nach mise.log.

setup() {
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/ws" "$WORK/tmp" "$WORK/fremd" "$WORK/bin" "$WORK/inst"
  : > "$WORK/ws/mise.toml"
  : > "$WORK/fremd/mise.toml"
  : > "$WORK/mise.log"
  : > "$WORK/path"
  : > "$WORK/out"
  WORK="$(cd "$WORK" && pwd -P)"

  cat > "$WORK/bin/mise" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$WORK/mise.log"
case "$1" in
  trust) exit 0 ;;
  ls)
    n=0
    [[ -f "$WORK/ls.count" ]] && n="$(cat "$WORK/ls.count")"
    echo $((n + 1)) > "$WORK/ls.count"
    if [[ "$n" -ge 1 && -n "${MISE_LS_JSON_AFTER:-}" ]]; then
      printf '%s\n' "$MISE_LS_JSON_AFTER"
    else
      printf '%s\n' "$MISE_LS_JSON"
    fi
    ;;
  install)
    case "$2" in
      *shellcheck*) bin=shellcheck ;;
      *mvdan/sh | shfmt) bin=shfmt ;;
      *cargo-llvm-cov*) bin=cargo-llvm-cov ;;
      *) exit 0 ;;
    esac
    mkdir -p "$WORK/inst/$bin"
    case "$bin" in
      shellcheck)
        printf '#!/usr/bin/env bash\nprintf "ShellCheck - shell script analysis tool\\nversion: %s\\n"\n' "$FAKE_VERSION" > "$WORK/inst/$bin/$bin" ;;
      shfmt)
        printf '#!/usr/bin/env bash\necho "v%s"\n' "$FAKE_VERSION" > "$WORK/inst/$bin/$bin" ;;
      cargo-llvm-cov)
        printf '#!/usr/bin/env bash\necho "cargo-llvm-cov %s"\n' "$FAKE_VERSION" > "$WORK/inst/$bin/$bin" ;;
    esac
    chmod +x "$WORK/inst/$bin/$bin"
    ;;
  which)
    [[ -n "${MISE_WHICH_FAIL:-}" ]] && exit 1
    [[ -n "${MISE_WHICH_RELATIVE:-}" ]] && { echo "$2"; exit 0; }
    echo "$WORK/inst/$2/$2" ;;
  *) echo "mise stub: unexpected args: $*" >&2; exit 99 ;;
esac
STUB
  chmod +x "$WORK/bin/mise"

  export WORK
  export PATH="$WORK/bin:$PATH"
  export GITHUB_WORKSPACE="$WORK/ws"
  export RUNNER_TEMP="$WORK/tmp"
  export GITHUB_PATH="$WORK/path"
  export GITHUB_OUTPUT="$WORK/out"
  unset MISE_LS_JSON_AFTER
  export MISE_LS_JSON='{}'
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/mise-tools.sh"
  cd "$WORK/ws" || return 1
}
teardown() { cd /; rm -rf "$WORK"; }

# ls_entry <key> <version> <path> [<type>]
ls_entry() {
  jq -n --arg k "$1" --arg v "$2" --arg p "$3" --arg t "${4:-mise.toml}" \
    '{($k): [{version: $v, requested_version: $v, installed: false, source: {type: $t, path: $p}}]}'
}
# ls_merge <json>...
ls_merge() { jq -s 'add' <<< "$(printf '%s\n' "$@")"; }

@test "ein Treffer installiert und setzt PATH" {
  MISE_LS_JSON="$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" cargo-llvm-cov
  [ "$status" -eq 0 ]
  grep -qxF 'install aqua:taiki-e/cargo-llvm-cov' "$WORK/mise.log"
  grep -qxF "$WORK/inst/cargo-llvm-cov" "$GITHUB_PATH"
  grep -qxF 'summary=cargo-llvm-cov 0.9.1 (mise.toml: aqua:taiki-e/cargo-llvm-cov)' "$GITHUB_OUTPUT"
}

@test "kein Treffer: tool_missing nennt die Zeile" {
  run "$SCRIPT" cargo-llvm-cov
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_missing* ]]
  [[ "$output" == *'"aqua:taiki-e/cargo-llvm-cov" = '* ]]
  refute_grep -q '^install' "$WORK/mise.log"
}

@test "zwei Treffer: tool_ambiguous" {
  MISE_LS_JSON="$(ls_merge "$(ls_entry shellcheck 0.12.0 "$WORK/ws/mise.toml")" "$(ls_entry aqua:koalaman/shellcheck 0.12.0 "$WORK/ws/mise.toml")")" \
    run "$SCRIPT" shellcheck
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_ambiguous* ]]
  refute_grep -q '^install' "$WORK/mise.log"
}

@test "Quelle außerhalb des Checkouts" {
  MISE_LS_JSON="$(ls_entry shellcheck 0.12.0 "$WORK/fremd/mise.toml")" run "$SCRIPT" shellcheck
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_source_outside_repo* ]]
  refute_grep -q '^install' "$WORK/mise.log"
}

@test "Quelle mit .. hinaus" {
  MISE_LS_JSON="$(ls_entry shellcheck 0.12.0 "$WORK/ws/../fremd/mise.toml")" run "$SCRIPT" shellcheck
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_source_outside_repo* ]]
}

@test "Quelle per Symlink hinaus" {
  ln -s "$WORK/fremd" "$WORK/ws/link"
  MISE_LS_JSON="$(ls_entry shellcheck 0.12.0 "$WORK/ws/link/mise.toml")" run "$SCRIPT" shellcheck
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_source_outside_repo* ]]
}

@test "Versionsprobe weicht ab" {
  MISE_LS_JSON="$(ls_entry shellcheck 0.12.0 "$WORK/ws/mise.toml")" FAKE_VERSION=0.10.0 run "$SCRIPT" shellcheck
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_version_mismatch* ]]
  [ ! -s "$GITHUB_PATH" ]
}

@test "shfmt meldet v3.15.0 bei 3.15.0" {
  MISE_LS_JSON="$(ls_entry aqua:mvdan/sh 3.15.0 "$WORK/ws/mise.toml")" FAKE_VERSION=3.15.0 run "$SCRIPT" shfmt
  [ "$status" -eq 0 ]
  grep -qxF 'summary=shfmt 3.15.0 (mise.toml: aqua:mvdan/sh)' "$GITHUB_OUTPUT"
}

@test "rust aus mise.toml mit --check-rust-source" {
  MISE_LS_JSON="$(ls_merge "$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" "$(ls_entry rust 1.90.0 "$WORK/ws/mise.toml")")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" --check-rust-source cargo-llvm-cov
  [ "$status" -eq 1 ]
  [[ "$output" == *rust_not_from_toolchain_file* ]]
  refute_grep -q '^install' "$WORK/mise.log"
}

@test "rust aus mise.toml ohne Schalter" {
  MISE_LS_JSON="$(ls_merge "$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" "$(ls_entry rust 1.90.0 "$WORK/ws/mise.toml")")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" cargo-llvm-cov
  [ "$status" -eq 0 ]
}

@test "rust aus rust-toolchain.toml mit Schalter" {
  MISE_LS_JSON="$(ls_merge "$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" "$(ls_entry rust 1.90.0 "$WORK/ws/rust-toolchain.toml" idiomatic-version-file)")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" --check-rust-source cargo-llvm-cov
  [ "$status" -eq 0 ]
}

@test "rust fehlt mit Schalter" {
  MISE_LS_JSON="$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" --check-rust-source cargo-llvm-cov
  [ "$status" -eq 0 ]
}

@test "unbekanntes Binary" {
  run "$SCRIPT" node
  [ "$status" -eq 1 ]
  [[ "$output" == *unknown_tool* ]]
  refute_grep -q '^ls' "$WORK/mise.log"
}

@test "zwei Binaries, erstes fehlt" {
  MISE_LS_JSON="$(ls_entry shfmt 3.15.0 "$WORK/ws/mise.toml")" FAKE_VERSION=3.15.0 run "$SCRIPT" shellcheck shfmt
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_missing* ]]
  [[ "$output" == *shellcheck* ]]
  refute_grep -q '^install' "$WORK/mise.log"
}

@test "zwei Binaries erfolgreich: beide im PATH" {
  MISE_LS_JSON="$(ls_merge "$(ls_entry shellcheck 0.12.0 "$WORK/ws/mise.toml")" "$(ls_entry shfmt 0.12.0 "$WORK/ws/mise.toml")")" FAKE_VERSION=0.12.0 \
    run "$SCRIPT" shellcheck shfmt
  [ "$status" -eq 0 ]
  grep -qxF "$WORK/inst/shellcheck" "$GITHUB_PATH"
  grep -qxF "$WORK/inst/shfmt" "$GITHUB_PATH"
  grep -qxF 'summary=shellcheck 0.12.0 (mise.toml: shellcheck), shfmt 0.12.0 (mise.toml: shfmt)' "$GITHUB_OUTPUT"
}

@test "Soll-Version nach der Installation" {
  MISE_LS_JSON="$(ls_entry shellcheck 0.12 "$WORK/ws/mise.toml")" \
    MISE_LS_JSON_AFTER="$(ls_entry shellcheck 0.12.0 "$WORK/ws/mise.toml")" FAKE_VERSION=0.12.0 \
    run "$SCRIPT" shellcheck
  [ "$status" -eq 0 ]
  grep -qxF 'summary=shellcheck 0.12.0 (mise.toml: shellcheck)' "$GITHUB_OUTPUT"
}

@test "failure_reason im Output und in der Datei" {
  run "$SCRIPT" cargo-llvm-cov
  [ "$status" -eq 1 ]
  grep -qxF 'failure_reason=tool_missing' "$GITHUB_OUTPUT"
  [ "$(cat "$RUNNER_TEMP/mise-tools.reason")" = "tool_missing" ]
}

@test "Erfolg räumt alte Grund-Datei weg" {
  echo tool_missing > "$RUNNER_TEMP/mise-tools.reason"
  MISE_LS_JSON="$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" cargo-llvm-cov
  [ "$status" -eq 0 ]
  [ ! -e "$RUNNER_TEMP/mise-tools.reason" ]
}

@test "mise which scheitert: tool_version_mismatch, PATH bleibt leer, kein Treffer im Arbeitsverzeichnis" {
  # Decoy mit passender Version im Arbeitsverzeichnis und im PATH: darf nie zaehlen.
  printf '#!/usr/bin/env bash\necho "cargo-llvm-cov 0.9.1"\n' > "$WORK/ws/cargo-llvm-cov"
  chmod +x "$WORK/ws/cargo-llvm-cov"
  cp "$WORK/ws/cargo-llvm-cov" "$WORK/bin/cargo-llvm-cov"
  MISE_WHICH_FAIL=1 MISE_LS_JSON="$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" cargo-llvm-cov
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_version_mismatch* ]]
  [ ! -s "$GITHUB_PATH" ]
  grep -qxF 'failure_reason=tool_version_mismatch' "$GITHUB_OUTPUT"
  [ "$(cat "$RUNNER_TEMP/mise-tools.reason")" = "tool_version_mismatch" ]
}

@test "mise which liefert keinen absoluten Pfad: tool_version_mismatch" {
  printf '#!/usr/bin/env bash\necho "cargo-llvm-cov 0.9.1"\n' > "$WORK/ws/cargo-llvm-cov"
  chmod +x "$WORK/ws/cargo-llvm-cov"
  MISE_WHICH_RELATIVE=1 MISE_LS_JSON="$(ls_entry aqua:taiki-e/cargo-llvm-cov 0.9.1 "$WORK/ws/mise.toml")" FAKE_VERSION=0.9.1 \
    run "$SCRIPT" cargo-llvm-cov
  [ "$status" -eq 1 ]
  [[ "$output" == *tool_version_mismatch* ]]
  [ ! -s "$GITHUB_PATH" ]
}
