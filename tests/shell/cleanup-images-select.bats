#!/usr/bin/env bats

# Der Auswahl-Schritt `id: stale` aus cleanup-images.yml, gegen einen gestubbten
# `gh`. Wie in cleanup-images-probe.bats wird der AUSGELIEFERTE run-Rumpf aus der
# YAML gezogen (tests/shell/lib/extract-run-body.py) und ausgefuehrt.
#
# Getestet wird die Fallback-Regel: ein Tag `sha256-<hex>` (auch mit `.sig`,
# `.att`, `.sbom`) gehoert zum Image `sha256:<hex>`. Solange das Image existiert,
# bleibt der Tag. Er wird erst geloescht, wenn sein Subjekt im selben Lauf
# faellt, und zwar in einem eigenen Output `fallback_ids`, der nach dem
# Stable-Prune geloescht wird. Fehlt das Subjekt ganz, gilt die Altersgrenze.
#
# Alle Versionen sind 30 Tage alt, prerelease_age_days=14, KEEP=10 (Standard).
# Ausnahmen sind die jungen Faelle (3 bzw. 10 Tage).

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/bin"

  python3 "$BATS_TEST_DIRNAME/lib/extract-run-body.py" \
    "$REPO_ROOT/.github/workflows/cleanup-images.yml" stale > "$WORK/body.sh"
  [ -s "$WORK/body.sh" ]

  # gh-Stub: liefert die Versionsliste aus $VERSIONS_FIXTURE, Owner und Paket
  # existieren immer.
  cat > "$WORK/bin/gh" <<'EOF'
#!/usr/bin/env bash
ARGS="$*"
case "$ARGS" in
  *"/packages/"*"/versions"*) cat "$VERSIONS_FIXTURE"; exit 0 ;;
esac
exit 0
EOF
  chmod +x "$WORK/bin/gh"
}

teardown() {
  rm -rf "$WORK"
}

# ago TAGE: ISO-Zeitstempel TAGE Tage in der Vergangenheit (UTC)
ago() {
  python3 -c 'import datetime as d, sys; print((d.datetime.now(d.timezone.utc) - d.timedelta(days=int(sys.argv[1]))).strftime("%Y-%m-%dT%H:%M:%SZ"))' "$1"
}

# hex ZEICHEN: 64 Hex-Zeichen (ein sha256-Digest)
hex() {
  printf "$1%.0s" {1..64}
}

# ver ID NAME TAGS_JSON ALTER_TAGE: ein Versionsobjekt wie von der API
ver() {
  local ts
  ts="$(ago "$4")"
  printf '{"id":%s,"name":"%s","created_at":"%s","updated_at":"%s","metadata":{"container":{"tags":%s}}}' \
    "$1" "$2" "$ts" "$ts" "$3"
}

# fixture VERSION...: schreibt die Versionsliste als JSON-Array
fixture() {
  local IFS=,
  printf '[%s]' "$*" > "$WORK/versions.json"
}

run_body() {
  PATH="$WORK/bin:$PATH" \
  VERSIONS_FIXTURE="$WORK/versions.json" \
  PKG=demo DAYS=14 KEEP="${KEEP:-10}" OWNER=serverkraken GH_TOKEN=x \
  GITHUB_OUTPUT="$WORK/out" \
    bash "$WORK/body.sh"
}

output_of() {
  sed -n "s/^$1=//p" "$WORK/out"
}

# in_csv ID LISTE: ID steht in der komma-getrennten Liste
in_csv() {
  [[ ",$2," == *",$1,"* ]]
}

# deleted ID: ID steht in einer Loeschliste (ids oder fallback_ids)
deleted() {
  in_csv "$1" "$(output_of ids)" || in_csv "$1" "$(output_of fallback_ids)"
}

kept() {
  ! deleted "$1"
}

@test "keeps fallback tag while its subject exists" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 1 "sha256:$A" '[]' 30)" \
    "$(ver 2 "sha256:$(hex b)" "[\"sha256-$A\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  kept 2
}

@test "keeps legacy cosign tags while their subject exists" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 1 "sha256:$A" '[]' 30)" \
    "$(ver 2 "sha256:$(hex b)" "[\"sha256-$A.sig\"]" 30)" \
    "$(ver 3 "sha256:$(hex c)" "[\"sha256-$A.att\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  kept 2
  kept 3
}

@test "deletes fallback tag of a deleted subject" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 10 "sha256:$A" '["pr-42"]' 30)" \
    "$(ver 11 "sha256:$(hex b)" "[\"sha256-$A\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  in_csv 10 "$(output_of ids)"
  in_csv 11 "$(output_of fallback_ids)"
  ! in_csv 11 "$(output_of ids)"
}

@test "deletes fallback tag of a missing subject" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 20 "sha256:$(hex b)" "[\"sha256-$A\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  in_csv 20 "$(output_of fallback_ids)"
}

@test "keeps a young fallback tag of a missing subject" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 21 "sha256:$(hex b)" "[\"sha256-$A\"]" 3)"
  run run_body
  [ "$status" -eq 0 ]
  kept 21
}

@test "still deletes stale prerelease tags" {
  fixture \
    "$(ver 30 "sha256:$(hex b)" '["pr-7"]' 30)"
  run run_body
  [ "$status" -eq 0 ]
  in_csv 30 "$(output_of ids)"
}

@test "never prunes untagged referrers" {
  fixture \
    "$(ver 40 "sha256:$(hex b)" '[]' 30)"
  run run_body
  [ "$status" -eq 0 ]
  kept 40
}

@test "deletes fallback tag of a stable-pruned subject" {
  # KEEP=1: v1.0.0 (aelter) faellt im Stable-Prune, v2.0.0 bleibt.
  local A
  A="$(hex a)"
  KEEP=1
  fixture \
    "$(ver 50 "sha256:$A" '["v1.0.0"]' 30)" \
    "$(ver 60 "sha256:$(hex b)" '["v2.0.0"]' 10)" \
    "$(ver 52 "sha256:$(hex c)" "[\"sha256-$A.sig\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  in_csv 50 "$(output_of stable_ids)"
  in_csv 52 "$(output_of fallback_ids)"
  ! in_csv 52 "$(output_of ids)"
}

@test "keeps fallback tag of a kept v* release" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 50 "sha256:$A" '["v1.0.0"]' 30)" \
    "$(ver 52 "sha256:$(hex c)" "[\"sha256-$A.sig\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  ! in_csv 50 "$(output_of stable_ids)"
  kept 52
}

@test "keeps a version whose second fallback tag still has a subject" {
  local A B
  A="$(hex a)"
  B="$(hex b)"
  fixture \
    "$(ver 61 "sha256:$A" '["pr-1"]' 30)" \
    "$(ver 62 "sha256:$(hex d)" "[\"sha256-$A.sbom\",\"sha256-$B.sbom\"]" 30)" \
    "$(ver 63 "sha256:$B" '["v2.0.0"]' 10)"
  run run_body
  [ "$status" -eq 0 ]
  in_csv 61 "$(output_of ids)"
  kept 62
}

@test "deletes a version whose fallback subjects are all gone" {
  local A B
  A="$(hex a)"
  B="$(hex b)"
  fixture \
    "$(ver 71 "sha256:$A" '["pr-1"]' 30)" \
    "$(ver 70 "sha256:$(hex d)" "[\"sha256-$A.sbom\",\"sha256-$B.sbom\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  in_csv 70 "$(output_of fallback_ids)"
}

@test "keeps sbom tag while its subject exists" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 81 "sha256:$A" '[]' 30)" \
    "$(ver 80 "sha256:$(hex d)" "[\"sha256-$A.sbom\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  kept 80
}

@test "treats a malformed sha256 tag as a plain prerelease" {
  fixture \
    "$(ver 90 "sha256:$(hex b)" '["sha256-abc.foo"]' 30)"
  run run_body
  [ "$status" -eq 0 ]
  in_csv 90 "$(output_of ids)"
  ! in_csv 90 "$(output_of fallback_ids)"
}

@test "fallback tags are deleted after the stable prune" {
  # grep statt rg: auf dem CI-Runner ist nur jq fuer bats installiert.
  local wf="$REPO_ROOT/.github/workflows/cleanup-images.yml" s f if_line
  s="$(grep -n 'name: Prune oldest stable' "$wf" | cut -d: -f1)"
  f="$(grep -n 'name: Delete signature' "$wf" | cut -d: -f1)"
  [ -n "$s" ]
  [ -n "$f" ]
  [ "$f" -gt "$s" ]
  # Der Schritt laeuft nur, wenn Fallback-IDs da sind, und nie mit always().
  if_line="$(grep -A10 'name: Delete signature' "$wf" | grep -m1 'if:')"
  [[ "$if_line" == *"if: inputs.dry_run == false && steps.stale.outputs.fallback_ids != ''" ]]
}

@test "numeric retention ignores backfill time and always protects latest including fallback aliases" {
  fixture \
    "$(ver 1 "sha256:$(hex a)" '["2.10.0"]' 45)" \
    "$(ver 2 "sha256:$(hex b)" '["v2.9.0"]' 20)" \
    "$(ver 3 "sha256:$(hex c)" '["v2.0.0","latest"]' 40)"
  KEEP=1 run_body
  [ "$(output_of stable_ids)" = 2 ]
  [ -z "$(output_of ids)" ]
  : > "$WORK/out"
  fixture "$(ver 4 "sha256:$(hex d)" "[\"latest\",\"sha256-$(hex a).sig\"]" 40)"
  run_body
  kept 4
  : > "$WORK/out"
  fixture "$(ver 5 "sha256:$(hex e)" '["latest","sk-scan-x"]' 40)"
  run_body
  kept 5
}

@test "unprefixed releases, aliases and latest count objects exactly once" {
  fixture "$(ver 1 "sha256:$(hex a)" '["1.0.0"]' 40)" "$(ver 2 "sha256:$(hex b)" '["2.0.0","latest"]' 20)"
  KEEP=1 run_body
  [ "$(output_of stable_ids)" = 1 ]
  fixture "$(ver 1 "sha256:$(hex a)" '["v1.0.0","1.0.0"]' 40)" "$(ver 2 "sha256:$(hex b)" '["2.0.0"]' 20)"
  KEEP=0 run run_body
  [ "$status" -ne 0 ]
  [[ "$output" == *"ALL 2 tagged"* ]]
}

@test "preview shows protected rollback and signature digests and never enables a deletion" {
  local a
  a="$(hex a)"
  fixture "$(ver 1 "sha256:$a" '["v1.0.0"]' 30)" "$(ver 2 "sha256:$(hex b)" "[\"sha256-$a.sig\"]" 30)" "$(ver 3 "sha256:$(hex c)" '["preview-old"]' 30)"
  export PREVIEW=true GITHUB_STEP_SUMMARY="$WORK/summary"
  run_body
  grep -q 'protected | 1 |' "$WORK/summary"
  grep -q 'protected | 2 |' "$WORK/summary"
  grep -q 'candidate | 3 |' "$WORK/summary"
  python3 - "$REPO_ROOT" <<'PY'
import sys,yaml,pathlib
steps=yaml.safe_load((pathlib.Path(sys.argv[1])/".github/workflows/cleanup-images.yml").read_text())["jobs"]["cleanup"]["steps"]
deletes=[s for s in steps if "delete-package-versions@" in s.get("uses","")]
assert len(deletes)==3 and all(s["if"].startswith("inputs.dry_run == false && ") for s in deletes)
PY
}
