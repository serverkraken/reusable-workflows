#!/usr/bin/env bats

# Haelt den mise-Pin von actions/setup-mise-tools gleich dem von
# .github/workflows/mise-run.yml (Entscheidung 6). Die Werte werden aus den
# Dateien gelesen, nicht fest eingetragen: ein Pin-Wechsel nur in einer der
# beiden Dateien laesst den Test rot werden.

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd -P)"
  MISE_RUN="$REPO_ROOT/.github/workflows/mise-run.yml"
  SETUP_ACTION="$REPO_ROOT/actions/setup-mise-tools/action.yml"
}

# Wert nach `MISE_VERSION:` (Zeile beginnt mit dem Schluessel, Wert in '...').
mise_version_of() {
  sed -n "s/^[[:space:]]*MISE_VERSION:[[:space:]]*'\([^']*\)'.*/\1/p" "$1" | head -n 1
}

# 40 Hex-Zeichen nach `jdx/mise-action@`.
mise_action_sha_of() {
  sed -n 's/.*jdx\/mise-action@\([0-9a-f]\{40\}\).*/\1/p' "$1" | head -n 1
}

@test "MISE_VERSION ist in mise-run und setup-mise-tools gleich" {
  [ -f "$SETUP_ACTION" ]
  local a b
  a="$(mise_version_of "$MISE_RUN")"
  b="$(mise_version_of "$SETUP_ACTION")"
  [ -n "$a" ]
  [ -n "$b" ]
  [ "$a" = "$b" ]
}

@test "jdx/mise-action hat in beiden denselben SHA" {
  [ -f "$SETUP_ACTION" ]
  local a b
  a="$(mise_action_sha_of "$MISE_RUN")"
  b="$(mise_action_sha_of "$SETUP_ACTION")"
  [ -n "$a" ]
  [ -n "$b" ]
  [ "$a" = "$b" ]
}

@test "Renovate-Marker steht direkt ueber MISE_VERSION" {
  [ -f "$SETUP_ACTION" ]
  local prev
  prev="$(awk 'index($0, "MISE_VERSION:") { print prev; exit } { prev = $0 }' "$SETUP_ACTION")"
  [[ "$prev" == *"# renovate: datasource=github-releases depName=jdx/mise"* ]]
}
