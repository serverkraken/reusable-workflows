#!/usr/bin/env bats

# lint-shell.yml: Schritte mise-exclusive und mise-reason sowie die Struktur
# rund um Token, Checkouts und Job-Output. Die Schritt-Rumpfe werden aus der
# Workflow-YAML gezogen und mit gesetzten Umgebungsvariablen aufgerufen.

WF="$BATS_TEST_DIRNAME/../../.github/workflows/lint-shell.yml"

setup() {
  WORK="$(mktemp -d)"
  WORK="$(cd "$WORK" && pwd -P)"
  : > "$WORK/out"
  mkdir -p "$WORK/tmp"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" "$WF" mise-exclusive > "$WORK/mise-exclusive.sh"
  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" "$WF" mise-reason > "$WORK/mise-reason.sh"
}

teardown() { cd /; rm -rf "$WORK"; }

# exclusive: ruft den Rumpf von `id: mise-exclusive` auf.
exclusive() {
  run env GITHUB_OUTPUT="$WORK/out" SK_TOOLS_FROM_MISE="$1" \
    SHELLCHECK_VERSION="$2" bash "$WORK/mise-exclusive.sh"
}

@test "beides gesetzt bricht ab" {
  exclusive true 0.10.0
  [ "$status" -eq 1 ]
  [[ "$output" == *"shellcheck_version and tools_from_mise are mutually exclusive"* ]]
  grep -qx 'failure_reason=tools_exclusive' "$WORK/out"
}

@test "nur tools_from_mise" {
  exclusive true ""
  [ "$status" -eq 0 ]
  ! grep -q 'failure_reason' "$WORK/out"
}

@test "nur shellcheck_version" {
  exclusive false 0.10.0
  [ "$status" -eq 0 ]
  ! grep -q 'failure_reason' "$WORK/out"
}

# reason: ruft den Rumpf von `id: mise-reason` mit dem Inhalt der Datei auf.
reason() {
  run env GITHUB_OUTPUT="$WORK/out" RUNNER_TEMP="$WORK/tmp" bash "$WORK/mise-reason.sh"
}

@test "mise-reason übernimmt den Code" {
  printf 'tool_missing\n' > "$WORK/tmp/mise-tools.reason"
  reason
  [ "$status" -eq 0 ]
  grep -qx 'failure_reason=tool_missing' "$WORK/out"
}

@test "mise-reason ohne Datei" {
  reason
  [ "$status" -eq 0 ]
  ! grep -q 'failure_reason' "$WORK/out"
}

@test "mise-reason schreibt keinen mehrzeiligen Inhalt" {
  printf 'tool_missing\nevil=1\n' > "$WORK/tmp/mise-tools.reason"
  reason
  [ "$status" -eq 0 ]
  ! grep -q 'evil' "$WORK/out"
  ! grep -q 'failure_reason' "$WORK/out"
}

@test "mise-reason verwirft ungültige Zeichen" {
  printf 'Tool-Missing\n' > "$WORK/tmp/mise-tools.reason"
  reason
  [ "$status" -eq 0 ]
  ! grep -q 'failure_reason' "$WORK/out"
}

# --- Struktur ---------------------------------------------------------------

@test "Mint hat permission-contents: read" {
  run python3 - "$WF" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
m = re.search(r"- name: Mint catalog-scoped App token\n(.*?)(?=\n      - name:|\Z)", text, re.S)
assert m, "Mint-Schritt fehlt"
assert re.search(r"^\s+permission-contents: read$", m.group(1), re.M), "permission-contents: read fehlt"
PY
  [ "$status" -eq 0 ]
}

@test "persist-credentials: false steht genau zweimal" {
  [ "$(grep -c 'persist-credentials: false' "$WF")" -eq 2 ]
}

@test "mise-exclusive steht vor catalog-token und hat kein if" {
  run python3 - "$WF" <<'PY'
import re, sys
text = open(sys.argv[1]).read()
a = text.index("id: mise-exclusive")
b = text.index("id: catalog-token")
assert a < b, "mise-exclusive steht nicht vor catalog-token"
start = text.rfind("      - name:", 0, a)
assert not re.search(r"^\s+if:", text[start:a], re.M), "mise-exclusive hat ein if"
PY
  [ "$status" -eq 0 ]
}

@test "Job-Output fasst beide Gründe zusammen" {
  line="$(grep -m1 '^      failure_reason: \${{ steps\.' "$WF")"
  [ -n "$line" ]
  [[ "$line" == *"steps.mise-exclusive.outputs.failure_reason"* ]]
  [[ "$line" == *"steps.mise-reason.outputs.failure_reason"* ]]
}
