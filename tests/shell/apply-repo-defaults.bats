#!/usr/bin/env bats

load 'lib/assertions'
# Script-level tests for apply-repo-defaults.sh.

setup() {
  REPO_ROOT="$(cd "$(dirname "$BATS_TEST_FILENAME")/../.." && pwd)"
  SCRIPT="$REPO_ROOT/scripts/apply-repo-defaults.sh"
  STUB="$REPO_ROOT/tests/shell/lib/gh-stub.sh"
  FIX="$REPO_ROOT/tests/fixtures/repo-defaults"

  # Working dir for one test invocation
  WORK=$(mktemp -d)
  export GH_STUB_CALL_LOG="$WORK/gh-calls.log"
  : > "$GH_STUB_CALL_LOG"
}

teardown() {
  rm -rf "$WORK"
}

# Helper: prepare a target tree with a given lock fixture.
prepare_target() {
  local lock_fixture="$1"
  local tgt="$WORK/target"
  mkdir -p "$tgt/.github"
  [[ -n "$lock_fixture" ]] && cp "$FIX/locks/$lock_fixture" "$tgt/.github/onboard.lock.json"
  echo "$tgt"
}

# Helper: run the script with the stub on PATH.
run_with_stub() {
  local fixture_dir="$1"; shift
  export GH_STUB_FIXTURE_DIR="$FIX/$fixture_dir"
  # PATH-prepend a directory containing a 'gh' shim that delegates to the stub.
  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  PATH="$WORK/bin:$PATH" run "$SCRIPT" "$@"
}

@test "script: no args → usage error" {
  run "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *usage* ]]
}

@test "script: --help → exits 0 with usage" {
  run "$SCRIPT" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *usage* ]]
}

@test "script: missing target_path arg → exits non-zero" {
  run "$SCRIPT" --repo o/r
  [ "$status" -ne 0 ]
}

@test "tier_1 bp: no protection (404) → PUT full config" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-no-bp --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  # Regression: gh prints the 404 body to stdout. If the `|| echo missing`
  # fallback ran inside the substitution, BP_CURRENT would be "<body>missing",
  # fed to jq --argjson → "invalid JSON" and branch protection silently skipped.
  [[ "$output" != *"invalid JSON"* ]]
  # The stub call-log should contain a PUT to branches/main/protection
  grep -q $'^PUT\t/repos/o/r/branches/main/protection' "$GH_STUB_CALL_LOG"
}

@test "tier_1 bp: clean state → no PUT" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-clean --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  refute_grep -q $'^PUT\t/repos/o/r/branches/main/protection' "$GH_STUB_CALL_LOG"
}

@test "tier_1 bp: drift (enforce_admins flipped) → PUT" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-drifted --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  grep -q $'^PUT\t/repos/o/r/branches/main/protection' "$GH_STUB_CALL_LOG"
}

@test "tier_1 delete_branch_on_merge: drift (false) → PATCH" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-no-topics --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  # api-no-topics has delete_branch_on_merge=false → should PATCH /repos/o/r
  grep -qE $'^PATCH\t/repos/o/r\t' "$GH_STUB_CALL_LOG"
  grep -q "delete_branch_on_merge" "$GH_STUB_CALL_LOG"
}

@test "tier_1 delete_branch_on_merge: clean (already true) → no PATCH" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-clean --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  refute_grep -qE $'^PATCH\t/repos/o/r\t' "$GH_STUB_CALL_LOG"
}

@test "tier_1 topics: target absent → PUT with union" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-no-topics --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  grep -q $'^PUT\t/repos/o/r/topics' "$GH_STUB_CALL_LOG"
  grep -q "serverkraken-onboarded" "$GH_STUB_CALL_LOG"
}

@test "tier_1 topics: target already present → no PUT" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-clean --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  refute_grep -q $'^PUT\t/repos/o/r/topics' "$GH_STUB_CALL_LOG"
}

@test "tier_2: marker present → no merge_hygiene/repo_settings PATCH" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-drifted-tier2 --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  refute_grep -q "has_wiki" "$GH_STUB_CALL_LOG"
}

@test "tier_2: marker empty + drift → PATCH" {
  tgt=$(prepare_target "lock-v2-empty-marker.json")
  run_with_stub api-drifted-tier2 --repo o/r --target-path "$tgt" --prev-marker ""
  [ "$status" -eq 0 ]
  grep -q "has_wiki" "$GH_STUB_CALL_LOG"
}

@test "tier_2: no prev lock → both tiers apply" {
  tgt=$(prepare_target "")
  run_with_stub api-drifted-tier2 --repo o/r --target-path "$tgt" --prev-marker ""
  [ "$status" -eq 0 ]
  grep -q "has_wiki" "$GH_STUB_CALL_LOG"
}

@test "lock mutation: prev empty → writes now() to defaults_applied_at, bumps schema to 2" {
  tgt=$(prepare_target "lock-v1-no-marker.json")
  run_with_stub api-clean --repo o/r --target-path "$tgt" --prev-marker ""
  [ "$status" -eq 0 ]
  sv=$(jq -r '.schema_version' "$tgt/.github/onboard.lock.json")
  [ "$sv" = "2" ]
  marker=$(jq -r '.defaults_applied_at' "$tgt/.github/onboard.lock.json")
  [[ "$marker" =~ ^2[0-9]{3}- ]]
}

@test "lock mutation: prev non-empty → preserves prev marker" {
  tgt=$(prepare_target "lock-v1-no-marker.json")
  run_with_stub api-clean --repo o/r --target-path "$tgt" --prev-marker "2026-04-01T00:00:00Z"
  [ "$status" -eq 0 ]
  marker=$(jq -r '.defaults_applied_at' "$tgt/.github/onboard.lock.json")
  [ "$marker" = "2026-04-01T00:00:00Z" ]
}

@test "lock mutation: no prior lock → script still runs, writes nothing if no lock" {
  tgt=$(prepare_target "")
  run_with_stub api-clean --repo o/r --target-path "$tgt" --prev-marker ""
  [ "$status" -eq 0 ]
  [ ! -f "$tgt/.github/onboard.lock.json" ]
}

@test "dry-run: drifted state produces no mutating API calls, no lock write" {
  tgt=$(prepare_target "lock-v1-no-marker.json")
  before_sha=$(jq -S . "$tgt/.github/onboard.lock.json" | sha256sum | awk '{print $1}')
  run_with_stub api-drifted --repo o/r --target-path "$tgt" --prev-marker "" --dry-run
  [ "$status" -eq 0 ]
  refute_grep -qE $'^(PUT|PATCH|POST|DELETE)\t' "$GH_STUB_CALL_LOG"
  after_sha=$(jq -S . "$tgt/.github/onboard.lock.json" | sha256sum | awk '{print $1}')
  [ "$before_sha" = "$after_sha" ]
}

@test "dry-run: emits defaults_applied=false + would_change key" {
  tgt=$(prepare_target "lock-v1-no-marker.json")
  run_with_stub api-drifted --repo o/r --target-path "$tgt" --prev-marker "" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *defaults_applied=false* ]]
  [[ "$output" == *tier_2_applied=false* ]]
  [[ "$output" == *would_change=* ]]
  # Must NOT use the live-mode key 'modified='
  ! [[ "$output" == *modified=* ]]
}

@test "stdout regression: dry-run emits only key=value lines (no workflow commands)" {
  # The composite action redirects script stdout to $GITHUB_OUTPUT via
  # `>> "$GITHUB_OUTPUT"`. Anything other than `key=value` lines on stdout
  # breaks GHA's output-file parser. Diagnostic notices must go to stderr.
  tgt=$(prepare_target "lock-v1-no-marker.json")
  export GH_STUB_FIXTURE_DIR="$FIX/api-drifted"
  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  stdout_only=$(PATH="$WORK/bin:$PATH" "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker "" --dry-run 2>/dev/null)
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    [[ "$line" =~ ^[a-z][a-z_0-9]*= ]] || {
      echo "stdout pollution: '$line'"
      false
    }
  done <<< "$stdout_only"
}

@test "stdout regression: live mode emits only key=value lines" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  export GH_STUB_FIXTURE_DIR="$FIX/api-clean"
  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  stdout_only=$(PATH="$WORK/bin:$PATH" "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z 2>/dev/null)
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    [[ "$line" =~ ^[a-z][a-z_0-9]*= ]] || {
      echo "stdout pollution: '$line'"
      false
    }
  done <<< "$stdout_only"
}

@test "dry-run: writes markdown diff to GITHUB_STEP_SUMMARY if set" {
  tgt=$(prepare_target "lock-v1-no-marker.json")
  summary_file="$WORK/step_summary.md"
  GITHUB_STEP_SUMMARY="$summary_file" \
    run_with_stub api-drifted --repo o/r --target-path "$tgt" --prev-marker "" --dry-run
  [ "$status" -eq 0 ]
  [ -f "$summary_file" ]
  grep -q "apply-repo-defaults" "$summary_file"
  grep -q "dry-run" "$summary_file"
}

@test "fail-loud: 403 on /repos GET → exits non-zero" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  # Create a fresh fixture dir with just a 403 response for the initial GET.
  fix403="$WORK/fix-403"
  mkdir -p "$fix403"
  echo '{"message":"forbidden"}' > "$fix403/repos__o__r.403.json"
  export GH_STUB_FIXTURE_DIR="$fix403"
  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  PATH="$WORK/bin:$PATH" run "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -ne 0 ]
}

@test "fail-mid-tier-1: 500 on BP PUT → exits non-zero, lock not mutated" {
  tgt=$(prepare_target "lock-v1-no-marker.json")
  before_sha=$(jq -S . "$tgt/.github/onboard.lock.json" | sha256sum | awk '{print $1}')

  # Build a fixture dir cloned from api-no-bp but with a 500 on PUT.
  fix500="$WORK/fix-500"
  cp -R "$FIX/api-no-bp" "$fix500"
  # Replace the PUT success fixture with a 500 error.
  rm -f "$fix500/put.repos__o__r__branches__main__protection.json"
  echo '{"message":"server error"}' > "$fix500/put.repos__o__r__branches__main__protection.500.json"

  export GH_STUB_FIXTURE_DIR="$fix500"
  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  PATH="$WORK/bin:$PATH" run "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker ""
  [ "$status" -ne 0 ]

  # Lock must not have been mutated (script aborts before lock-mutation step).
  after_sha=$(jq -S . "$tgt/.github/onboard.lock.json" | sha256sum | awk '{print $1}')
  [ "$before_sha" = "$after_sha" ]
}

@test "tier_1 bp: read fails with 403 → aborts before any mutation" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  # Clone a clean fixture, then make the protection GET fail with 403.
  fixbp403="$WORK/fix-bp-403"
  cp -R "$FIX/api-clean" "$fixbp403"
  rm -f "$fixbp403/repos__o__r__branches__main__protection.json"
  echo '{"message":"forbidden"}' > "$fixbp403/repos__o__r__branches__main__protection.403.json"

  export GH_STUB_FIXTURE_DIR="$fixbp403"
  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  PATH="$WORK/bin:$PATH" run "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -ne 0 ]

  # A read failure must never be treated as "not protected": no mutating call
  # may have been issued (a PUT here would replace live protection with the
  # catalog defaults). NB: plain `! grep` is exempt from errexit mid-test, so
  # assert via explicit status checks.
  run grep -c -E $'^(PUT|PATCH)\t' "$GH_STUB_CALL_LOG"
  [ "$output" = "0" ]
}

@test "tier_1 topics: read fails with 500 → aborts, topics not replaced" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  # Clone a clean fixture, then make the topics GET fail with 500.
  fixt500="$WORK/fix-topics-500"
  cp -R "$FIX/api-clean" "$fixt500"
  rm -f "$fixt500/repos__o__r__topics.json"
  echo '{"message":"server error"}' > "$fixt500/repos__o__r__topics.500.json"

  export GH_STUB_FIXTURE_DIR="$fixt500"
  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  PATH="$WORK/bin:$PATH" run "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -ne 0 ]

  # A topics read failure treated as "no topics" would PUT only the additive
  # set and wipe every existing topic — that call must not happen.
  run grep -c $'^PUT\t/repos/o/r/topics' "$GH_STUB_CALL_LOG"
  [ "$output" = "0" ]
}

@test "invalid JSON in config: exits 1 with parse error" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  # Temporarily corrupt the config.
  cfg="$REPO_ROOT/catalog/onboard-defaults.json"
  cp "$cfg" "$cfg.bak"
  echo "not json" > "$cfg"

  mkdir -p "$WORK/bin"
  ln -sf "$STUB" "$WORK/bin/gh"
  PATH="$WORK/bin:$PATH" run "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker ""
  local rc=$status

  # Restore even if assertions fail.
  mv "$cfg.bak" "$cfg"

  [ "$rc" -eq 1 ]
  [[ "$output" == *invalid* || "$output" == *JSON* ]]
}

# --- _schema_version-Pruefung (C-1) ----------------------------------------
# Gueltiges JSON ist nicht genug: `{}` parst fehlerfrei, und jeder Lesevorgang
# darauf liefert `null` — die spaeteren jq-Ausdruecke reichen das als "Schalter
# aus" weiter. Die Go-Seite hatte dieselbe Luecke; dort ist gemessen, dass der
# resultierende PUT den Branch-Schutz abraeumt.
#
# CATALOG_ROOT leitet sich aus dem SKRIPTORT ab, nicht aus der Umgebung. Ein
# Env-Override greift also nicht — der Test legt eine ganze Katalogwurzel an.
_catalog_with_config() {
  local body="$1" root
  root="$WORK/cat"
  mkdir -p "$root/scripts/lib" "$root/catalog" "$root/tgt"
  cp "$REPO_ROOT/scripts/apply-repo-defaults.sh" "$root/scripts/"
  cp "$REPO_ROOT/scripts/lib/apply-defaults-lib.sh" "$root/scripts/lib/"
  printf '%s' "$body" > "$root/catalog/onboard-defaults.json"
  printf '%s' "$root"
}

@test "eine leere Defaults-Datei wird abgelehnt" {
  root="$(_catalog_with_config '{}')"
  run bash "$root/scripts/apply-repo-defaults.sh" --repo acme/x --target-path "$root/tgt"
  [ "$status" -ne 0 ]
  [[ "$output" == *"_schema_version ist fehlt"* ]]
}

@test "eine fremde Schemafassung wird abgelehnt" {
  root="$(_catalog_with_config '{"_schema_version": 99}')"
  run bash "$root/scripts/apply-repo-defaults.sh" --repo acme/x --target-path "$root/tgt"
  [ "$status" -ne 0 ]
  [[ "$output" == *"_schema_version ist 99"* ]]
}

@test "die ausgelieferte Konfiguration besteht die Pruefung" {
  # Sonst haette der Fix den Produktivpfad gebrochen.
  root="$(_catalog_with_config "$(cat "$REPO_ROOT/catalog/onboard-defaults.json")")"
  run bash "$root/scripts/apply-repo-defaults.sh" --repo acme/x --target-path "$root/tgt"
  [[ "$output" != *"_schema_version ist"* ]]
}

# === Bypass-Allowances (Audit H-2) ===
#
# `bypass_pull_request_allowances` faellt bei der Normalisierung weg: die
# Vergleichsform von `required_pull_request_reviews` kennt nur vier Felder.
# Wer sich also einen Bypass eintraegt, macht die erzwungenen Reviews hohl -
# und der Sweep meldet das Repo weiter als sauber, ohne je ein PUT zu senden.

@test "tier_1 bp: bypass allowances sind Drift, nicht sauber" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-bypass --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  grep -q $'^PUT\t/repos/o/r/branches/main/protection' "$GH_STUB_CALL_LOG"
}

@test "tier_1 bp: ein leerer Bypass-Block bleibt sauber" {
  # Gegenprobe: die API liefert `bypass_pull_request_allowances` auch mit
  # leeren Listen. Das ist kein Bypass und darf kein PUT ausloesen - sonst
  # schriebe der Sweep bei jedem Lauf, und niemand sieht mehr, wann sich
  # wirklich etwas geaendert hat.
  tgt=$(prepare_target "lock-v2-with-marker.json")
  run_with_stub api-bypass-empty --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  refute_grep -q $'^PUT\t/repos/o/r/branches/main/protection' "$GH_STUB_CALL_LOG"
}

# --- fehlende Lock-Datei: Tier 2 angewandt, Marker nicht festgehalten -------
#
# Audit H-15. Ohne Lock-Datei stieg das Skript kommentarlos aus
# (`if [[ -f "$LOCK_PATH" ]]`), meldete aber weiter `tier_2_applied=true`.
# Tier 2 ist zu dem Zeitpunkt bereits auf GitHub angewandt; der Marker ist
# genau das, was den naechsten Lauf davon abhaelt, es erneut zu tun.
#
# Folge ohne Hinweis: jeder weitere Sweep wendet Tier 2 wieder an und
# ueberschreibt die bewussten Aenderungen des Eigentuemers an den Komfortfeldern
# (Merge-Strategie, has_wiki, has_issues, ...). Die zugesagte Eigenschaft
# "owner overrides to comfort fields are respected after the first onboard"
# waere gebrochen, ohne dass es jemand sieht.
#
# Der Go-Zwilling (defaults.mutateLock) hatte denselben stillen Ausstieg und
# meldet jetzt denselben Wortlaut.

@test "ohne Lock-Datei: angewandtes Tier 2 ohne Marker wird gemeldet" {
  local tgt; tgt="$(prepare_target "")"   # kein Lock
  run_with_stub api-drifted-tier2 --repo o/r --target-path "$tgt"
  [ "$status" -eq 0 ]
  [[ "$output" == *"tier_2_applied=true"* ]]
  [[ "$output" == *"::warning::no .github/onboard.lock.json"* ]]
  [[ "$output" == *"could NOT be recorded"* ]]
}

@test "ohne Lock-Datei, aber Marker durchgereicht: keine Meldung" {
  # Tier 2 laeuft dann gar nicht — es gibt nichts anzuwenden und nichts zu
  # verlieren.
  local tgt; tgt="$(prepare_target "")"
  run_with_stub api-drifted --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  [[ "$output" == *"tier_2_applied=false"* ]]
  [[ "$output" != *"::warning::no .github/onboard.lock.json"* ]]
}

@test "ohne Lock-Datei im Trockenlauf: keine Meldung" {
  # Im Trockenlauf wurde nichts angewandt, also fehlt auch nichts.
  local tgt; tgt="$(prepare_target "")"
  run_with_stub api-drifted-tier2 --repo o/r --target-path "$tgt" --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"::warning::no .github/onboard.lock.json"* ]]
}

# --- tag_ruleset (Kern-ADR-0123) --------------------------------------------------
# Das Tag-Ruleset gehoert der Go-Engine. Bash kennt den Abschnitt nicht und darf
# daran weder scheitern noch GitHub nach Rulesets fragen, auch nicht in einem
# Repo mit workflows.package.
@test "tag_ruleset: Bash ignoriert den Abschnitt ohne Fehler und fasst keine Rulesets an" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  printf 'schema: 1\nworkflows:\n  package:\n    game: pakettest\n' > "$tgt/.github/onboard.yml"
  jq -e '.tag_ruleset.name == "release-tags"' "$REPO_ROOT/catalog/onboard-defaults.json" >/dev/null
  run_with_stub api-clean --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  run grep -c '/rulesets' "$GH_STUB_CALL_LOG"
  [ "$output" = "0" ]
}

@test "Owner managed checks survive both a clean rerun and unrelated drift" {
  tgt=$(prepare_target "lock-v2-with-marker.json")
  cp -R "$FIX/api-clean" "$WORK/checks"
  bp="$WORK/checks/repos__o__r__branches__main__protection.json"
  jq '.required_status_checks={url:"read-only",strict:true,contexts:["ci","lint"],checks:[{context:"ci",app_id:42},{context:"lint",app_id:null}]}' "$bp" > "$WORK/current"
  cp "$WORK/current" "$bp"
  export GH_STUB_FIXTURE_DIR="$WORK/checks"
  mkdir -p "$WORK/bin"
  ln -s "$STUB" "$WORK/bin/gh"
  export PATH="$WORK/bin:$PATH"
  for i in 1 2; do
    run "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
    [ "$status" -eq 0 ]
    refute_grep -q $'^PUT\t/repos/o/r/branches/main/protection' "$GH_STUB_CALL_LOG"
  done
  jq '.enforce_admins.enabled=true' "$WORK/current" > "$bp"
  run "$SCRIPT" --repo o/r --target-path "$tgt" --prev-marker 2026-05-26T18:00:00Z
  [ "$status" -eq 0 ]
  awk -F '\t' '$1=="PUT" && $2 ~ /protection$/ {print $4}' "$GH_STUB_CALL_LOG" |
    jq -e '.enforce_admins == false and .required_status_checks == {strict:true,checks:[{context:"ci",app_id:42},{context:"lint",app_id:-1}]}'
}
