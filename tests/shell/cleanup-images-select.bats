#!/usr/bin/env bats

# Der Auswahl-Schritt `id: stale` aus cleanup-images.yml, gegen einen gestubbten
# `gh`. Wie in cleanup-images-probe.bats wird der AUSGELIEFERTE run-Rumpf aus der
# YAML gezogen und ausgefuehrt, nicht eine Kopie davon.
#
# Getestet wird die Fallback-Regel: ein Tag `sha256-<hex>` (auch mit `.sig`,
# `.att`, `.sbom`) gehoert zum Image `sha256:<hex>`. Solange das Image existiert,
# bleibt der Tag; erst mit dem Image (oder nach Ablauf der Altersgrenze, wenn
# das Image fehlt) wird er geloescht.
#
# Alle Versionen sind 30 Tage alt, prerelease_age_days=14. Ausnahme ist der
# junge Fall mit 3 Tagen.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"
  mkdir -p "$WORK/bin"

  # run-Rumpf des Schritts `id: stale` aus der YAML ziehen (wie in der Probe).
  python3 - "$REPO_ROOT/.github/workflows/cleanup-images.yml" > "$WORK/body.sh" <<'PY'
import sys

lines = open(sys.argv[1]).read().splitlines()
start = None
for i, line in enumerate(lines):
    if line.strip() == "id: stale":
        start = i
        break
if start is None:
    sys.exit("step with `id: stale` not found")

for i in range(start, len(lines)):
    if lines[i].strip() in ("run: |", "run: |-"):
        indent = len(lines[i]) - len(lines[i].lstrip()) + 2
        body = []
        for raw in lines[i + 1:]:
            if raw.strip() and len(raw) - len(raw.lstrip()) < indent:
                break
            body.append(raw[indent:] if len(raw) >= indent else "")
        print("\n".join(body))
        sys.exit(0)
sys.exit("no run block under `id: stale`")
PY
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
  rm -f /tmp/pkg-versions.json
}

# ago TAGE: ISO-Zeitstempel TAGE Tage in der Vergangenheit (UTC)
ago() {
  python3 -c 'import datetime as d, sys; print((d.datetime.now(d.timezone.utc) - d.timedelta(days=int(sys.argv[1]))).strftime("%Y-%m-%dT%H:%M:%SZ"))' "$1"
}

# hex ZEICHEN: 64 Hex-Zeichen (ein sha256-Digest)
hex() {
  printf "$1%.0s" {1..64}
}

# ver ID NAME TAGS_JSON ALTER_TAGE: eine Versionsobjekt-Zeile wie von der API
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
  PKG=demo DAYS=14 KEEP=10 OWNER=serverkraken GH_TOKEN=x \
  GITHUB_OUTPUT="$WORK/out" \
    bash "$WORK/body.sh"
}

ids_of() {
  sed -n 's/^ids=//p' "$WORK/out"
}

# deleted ID: die ID steht in der Loeschliste (exakter Treffer)
deleted() {
  [[ ",$(ids_of)," == *",$1,"* ]]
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
  deleted 10
  deleted 11
}

@test "deletes fallback tag of a missing subject" {
  local A
  A="$(hex a)"
  fixture \
    "$(ver 20 "sha256:$(hex b)" "[\"sha256-$A\"]" 30)"
  run run_body
  [ "$status" -eq 0 ]
  deleted 20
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
  deleted 30
}

@test "never prunes untagged referrers" {
  fixture \
    "$(ver 40 "sha256:$(hex b)" '[]' 30)"
  run run_body
  [ "$status" -eq 0 ]
  kept 40
}
