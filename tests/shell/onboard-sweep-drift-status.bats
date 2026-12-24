#!/usr/bin/env bats
# Tests for scripts/onboard-sweep-drift-status.sh
#
# The script clones an adopter and runs onboard-drift.sh against the clone.
# Bats uses the ONBOARD_SWEEP_TARGET_PATH env var to skip the clone and point
# the script at a pre-prepared local target — this avoids network access and
# keeps tests deterministic.

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  SCRIPT="$REPO_ROOT/scripts/onboard-sweep-drift-status.sh"
  FIX="$REPO_ROOT/tests/fixtures/onboard"
}

@test "drift-status: drift-clean fixture reports clean in test mode" {
  ONBOARD_SWEEP_TARGET_PATH="$FIX/drift-clean" \
    run "$SCRIPT" serverkraken/dummy v5
  [ "$status" -eq 0 ]
  [ "$output" = "clean" ]
}

@test "drift-status: hand-edited adopter reports modified" {
  # Copy the drift-clean fixture so we can tamper with it.
  tmp=$(mktemp -d)
  cp -R "$FIX/drift-clean/." "$tmp/"
  echo "# tampered" >> "$tmp/.github/workflows/ci.yml"
  ONBOARD_SWEEP_TARGET_PATH="$tmp" \
    run "$SCRIPT" serverkraken/dummy v5
  rm -rf "$tmp"
  [ "$status" -eq 0 ]
  [ "$output" = "modified" ]
}

@test "drift-status: adopter on old major reports behind" {
  tmp=$(mktemp -d)
  cp -R "$FIX/drift-clean/." "$tmp/"
  jq '.catalog_version = "v1"' "$tmp/.github/onboard.lock.json" \
    > "$tmp/.github/onboard.lock.json.new"
  mv "$tmp/.github/onboard.lock.json.new" "$tmp/.github/onboard.lock.json"
  ONBOARD_SWEEP_TARGET_PATH="$tmp" \
    run "$SCRIPT" serverkraken/dummy v5
  rm -rf "$tmp"
  [ "$status" -eq 0 ]
  [ "$output" = "behind" ]
}

@test "drift-status: missing args exits 1 with usage message" {
  run "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"usage"* ]]
}

@test "drift-status: missing GH_TOKEN in clone mode exits 1" {
  # No ONBOARD_SWEEP_TARGET_PATH set → script tries clone mode.
  # No GH_TOKEN → script errors out before attempting any network call.
  unset GH_TOKEN
  run "$SCRIPT" serverkraken/dummy v5
  [ "$status" -eq 1 ]
  [[ "$output" == *"GH_TOKEN"* ]]
}

# --- der Token darf nicht in argv stehen (Audit H-16) -----------------------
#
# Bisher lautete die Klon-URL
# `https://x-access-token:${GH_TOKEN}@github.com/<repo>.git`. Damit stand der
# Token im ARGV von git — auf einem self-hosted Runner ueber `ps` fuer jeden
# Prozess auf demselben Host lesbar — und zusaetzlich in der .git/config des
# Klons, also auf Platte.
#
# Der Klon-Pfad war ungetestet: alle bisherigen Faelle setzen
# ONBOARD_SWEEP_TARGET_PATH und ueberspringen ihn. Genau deshalb ist es nicht
# aufgefallen. Hier steht ein git-Stub im PATH, der argv und die relevanten
# Umgebungsvariablen protokolliert.

_git_stub() {
  STUBDIR="$BATS_TEST_TMPDIR/stub"
  mkdir -p "$STUBDIR"
  ARGV_LOG="$BATS_TEST_TMPDIR/argv.txt"
  ENV_LOG="$BATS_TEST_TMPDIR/env.txt"
  cat > "$STUBDIR/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$ARGV_LOG"
printf 'COUNT=%s KEY=%s VALUE=%s\n' "\${GIT_CONFIG_COUNT:-}" "\${GIT_CONFIG_KEY_0:-}" "\${GIT_CONFIG_VALUE_0:-}" >> "$ENV_LOG"
# Klon vortaeuschen: Zielverzeichnis anlegen, damit das Skript weiterlaeuft.
for a in "\$@"; do :; done
mkdir -p "\${@: -1}"
exit 0
EOF
  chmod +x "$STUBDIR/git"
}

@test "der Token steht nicht in den git-Argumenten" {
  _git_stub
  PATH="$STUBDIR:$PATH" GH_TOKEN="s3cr3t-token-wert" \
    run "$SCRIPT" serverkraken/dummy v4
  [ -f "$ARGV_LOG" ]
  run cat "$ARGV_LOG"
  [[ "$output" != *"s3cr3t-token-wert"* ]]
  [[ "$output" != *"x-access-token:"* ]]
  # Die URL selbst muss token-frei sein.
  [[ "$output" == *"https://github.com/serverkraken/dummy.git"* ]]
}

@test "der Token wird stattdessen ueber die Umgebung gereicht" {
  _git_stub
  PATH="$STUBDIR:$PATH" GH_TOKEN="s3cr3t-token-wert" \
    run "$SCRIPT" serverkraken/dummy v4
  run cat "$ENV_LOG"
  [[ "$output" == *"COUNT=1"* ]]
  [[ "$output" == *"KEY=http.https://github.com/.extraheader"* ]]
  # base64 von "x-access-token:s3cr3t-token-wert"
  [[ "$output" == *"AUTHORIZATION: basic "* ]]
}

# --- der Klon-Pfad bis zum VERDIKT (Audit L-15) -----------------------------
#
# Die Faelle oben decken den Klon-Pfad nur bis "Token fehlt" ab, und die beiden
# Hygiene-Tests pruefen argv und Umgebung — aber keiner prueft, was NACH einem
# erfolgreichen Klon herauskommt. Der Stub legt bisher ein LEERES Verzeichnis
# an; die Verdiktberechnung lief also nie gegen einen echten Baum.
#
# Damit waere eine falsche Verdrahtung zwischen Klon und Drift-Berechnung
# unbemerkt geblieben: ein falscher Pfad, ein falscher Pin, ein vertauschtes
# Argument. Alles Dinge, die im Sweep ueber jedes Adopter-Repo entscheiden.

# Wie _git_stub, aber der "Klon" fuellt das Zielverzeichnis mit einer echten
# Fixture — der Pfad laeuft damit bis zum Verdikt durch.
_git_stub_with_fixture() {
  local fixture="$1"
  STUBDIR="$BATS_TEST_TMPDIR/stub-fx"
  mkdir -p "$STUBDIR"
  cat > "$STUBDIR/git" <<EOF
#!/usr/bin/env bash
# Nur beim clone das Ziel befuellen; jeder andere git-Aufruf bleibt still.
if [[ "\$1" == "clone" ]]; then
  dest="\${@: -1}"
  mkdir -p "\$dest"
  cp -R "$fixture/." "\$dest/"
fi
exit 0
EOF
  chmod +x "$STUBDIR/git"
}

@test "drift-status: nach echtem Klon-Pfad wird das Verdikt berechnet (Audit L-15)" {
  _git_stub_with_fixture "$FIX/drift-clean"
  PATH="$STUBDIR:$PATH" GH_TOKEN="dummy" run "$SCRIPT" serverkraken/dummy v5
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "clean" ] || { echo "Verdikt: $output"; false; }
}

# Gegenprobe: derselbe Weg, aber ein manipulierter Baum. Ohne sie koennte der
# Test oben auch gruen bleiben, wenn das Verdikt gar nicht mehr berechnet wird
# und "clean" nur noch die Vorgabe ist.
@test "drift-status: nach echtem Klon-Pfad faellt ein manipulierter Baum auf (Audit L-15)" {
  tampered="$BATS_TEST_TMPDIR/tampered"
  cp -R "$FIX/drift-clean" "$tampered"
  echo "# von Hand geaendert" >> "$tampered/.github/workflows/ci.yml"

  _git_stub_with_fixture "$tampered"
  PATH="$STUBDIR:$PATH" GH_TOKEN="dummy" run "$SCRIPT" serverkraken/dummy v5
  [ "$status" -eq 0 ] || { echo "$output"; false; }
  [ "$output" = "modified" ] || { echo "Verdikt: $output"; false; }
}

@test "sweep propagates the chosen drift engine's result, fails closed on invalid output" {
  cat > "$BATS_TEST_TMPDIR/sk-workflows" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == drift && "$2" == --target-path && "$3" == "$ONBOARD_SWEEP_TARGET_PATH" &&
   "$4" == --catalog-path && -f "$5/go.mod" && "$6" == --current-version && "$7" == v5 ]] || exit 7
printf 'status=%s\n' "$DRIFT"
STUB
  chmod +x "$BATS_TEST_TMPDIR/sk-workflows"
  export PATH="$BATS_TEST_TMPDIR:$PATH" ONBOARD_SWEEP_TARGET_PATH="$FIX/drift-clean"
  for result in clean behind modified behind+modified stale-lock error; do
    run env USE_GO_CLI=true DRIFT="$result" "$SCRIPT" serverkraken/dummy v5
    [ "$status" -eq 0 ]
    [ "$output" = "$result" ]
  done
  run env USE_GO_CLI=true DRIFT=unknown "$SCRIPT" serverkraken/dummy v5
  [ "$status" -ne 0 ]
  run env USE_GO_CLI=false DRIFT=error "$SCRIPT" serverkraken/dummy v5
  [ "$status" -eq 0 ]
  [ "$output" = clean ]
}

@test "scheduled and default dispatch use Go, explicit false selects Bash throughout" {
  for workflow in onboard-sweep drift-check; do
    file="$REPO_ROOT/.github/workflows/$workflow.yml"
    [ "$(yq '.on.workflow_dispatch.inputs.use_go_cli.default' "$file")" = true ]
    engine="$(yq '.jobs.enumerate.steps[] | select(.id == "engine") | .env.ENABLED' "$file")"
    [[ "$engine" == *"github.event_name == 'schedule' || toJSON(inputs.use_go_cli) != 'false'"* ]]
    [ "$(yq '.jobs.enumerate.outputs.use_go_cli' "$file")" = '${{ steps.engine.outputs.enabled }}' ]
  done
  for job in update-batch fresh-batch; do
    [ "$(yq ".jobs.$job.with.use_go_cli" "$REPO_ROOT/.github/workflows/onboard-sweep.yml")" \
      = '${{ fromJSON(needs.enumerate.outputs.use_go_cli) }}' ]
  done
  [[ "$(<"$REPO_ROOT/.github/workflows/drift-check.yml")" == *'use_go_cli: ${{ fromJSON(needs.enumerate.outputs.use_go_cli) }}'* ]]
}

@test "dry sweep renders batches but publishes neither the digest nor a failure issue" {
  yq -o=json '.jobs' "$REPO_ROOT/.github/workflows/onboard-sweep.yml" | jq -e '
    (.["report-enumerate-failure"].if | contains("!inputs.dry_run")) and
    ([.summary.steps[] | select(.id == "cat-token" or (.name // "" | startswith("Post digest"))) | .if] |
      length == 2 and all(.[]; contains("!inputs.dry_run"))) and
    ([.summary.steps[] | select(.if == "inputs.dry_run") | .run] | any(contains("digest.md"))) and
    ([.["update-batch","fresh-batch"].with.dry_run] | all(.[]; contains("inputs.dry_run")))'
}
