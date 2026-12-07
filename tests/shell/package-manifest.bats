#!/usr/bin/env bats

# Unit-Tests für scripts/package-manifest.sh. `docker` (yq) ist ein Stub: er
# protokolliert seine Argumente in $ARGLOG und gibt die JSON-Fassung aus, die
# $YQ_JSON nennt. So braucht der Test kein yq, und die CI hat keins.
#
# fixtures/package-manifest/valid.json muss tests/fixtures/arena-package/
# package.keyless.yaml entsprechen. Alle abweichenden Fälle entstehen per jq
# aus valid.json, damit sich die beiden Quellen nicht auseinanderentwickeln.

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"
  mkdir -p "$BINDIR"
  ARGLOG="$TESTDIR/arglog"; : > "$ARGLOG"

  cat > "$BINDIR/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
cat "$YQ_JSON"
EOF
  chmod +x "$BINDIR/docker"
  export PATH="$BINDIR:$PATH" ARGLOG

  FIXTURES="$BATS_TEST_DIRNAME/fixtures/package-manifest"
  export MANIFEST="$BATS_TEST_DIRNAME/../fixtures/arena-package/package.keyless.yaml"

  export PACKAGE_API=1
  export TAG='v0.0.1'
  export GAME='katalogtest'
  export PREFIX='ghcr.io/serverkraken/reusable-workflows/test-package-keyless'
  export YQ_IMAGE='mikefarah/yq:4.54.3@sha256:7834187596ad56fd5a81436114e0b0b9dd54c91bb43946d1f7145b2be5f9c3d2'
  export YQ_JSON="$FIXTURES/valid.json"
  export GITHUB_OUTPUT="$TESTDIR/out"; : > "$GITHUB_OUTPUT"
  export GAME_DIGEST="sha256:$(printf 'a%.0s' {1..64})"
  export ADAPTER_DIGEST="sha256:$(printf 'b%.0s' {1..64})"
  export OUT="$TESTDIR/filled.yaml"

  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/package-manifest.sh"
}

teardown() {
  rm -rf "$TESTDIR"
}

# Leitet einen Fall aus valid.json ab: $1 = Name, $2 = jq-Filter.
json_case() {
  jq "$2" "$FIXTURES/valid.json" > "$TESTDIR/$1.json"
  export YQ_JSON="$TESTDIR/$1.json"
}

@test "accepts the fixture for its tag" {
  run bash "$SCRIPT" check
  [ "$status" -eq 0 ]
  [[ "$(cat "$GITHUB_OUTPUT")" == *"version=0.0.1"* ]]
  # Genau eine yq-Umwandlung, mit dem gepinnten Image und ohne Netz.
  [ "$(wc -l < "$ARGLOG")" -eq 1 ]
  [[ "$(cat "$ARGLOG")" == *"$YQ_IMAGE"* ]]
  [[ "$(cat "$ARGLOG")" == *"--network none"* ]]
  [[ "$(cat "$ARGLOG")" == *"--cap-drop ALL"* ]]
  [[ "$(cat "$ARGLOG")" == *"no-new-privileges"* ]]
  [[ "$(cat "$ARGLOG")" == *":/in:ro"* ]]
}

@test "refuses a version that is not the tag" {
  export TAG='v0.0.2'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::identity.version must be '0.0.2'"* ]]
}

@test "refuses another game" {
  json_case other '.identity.game = "other"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::identity.game must be 'katalogtest'"* ]]
}

@test "refuses a moving tag" {
  export TAG='v4'
  json_case v4 '.identity.version = "4"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::TAG 'v4' is not a plain release tag"* ]]
  # Abbruch vor yq: die Tag-Regel läuft zuerst.
  [ ! -s "$ARGLOG" ]
}

@test "refuses a prerelease tag" {
  export TAG='v0.0.1-rc1'
  json_case rc '.identity.version = "0.0.1-rc1"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::TAG 'v0.0.1-rc1' is not a plain release tag"* ]]
  [ ! -s "$ARGLOG" ]
}

@test "refuses a foreign prefix" {
  json_case prefix '.images[0].ref = "ghcr.io/evil/x/game@<GAME_DIGEST>"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::images: server entry must be"* ]]
}

@test "refuses a third image" {
  json_case third '.images += [{"name": "mod", "ref": "ghcr.io/serverkraken/reusable-workflows/test-package-keyless/mod@<GAME_DIGEST>", "role": "mod"}]'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::images must have exactly 2 entries"* ]]
}

@test "refuses a wrong image name" {
  json_case name '.images[0].name = "game"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::images: server entry must be"* ]]
}

@test "refuses a wrong image role" {
  json_case role '.images[0].role = "adapter"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::images: server entry must be"* ]]
}

@test "refuses a wrong adapter entry" {
  json_case adapter '.images[1].ref = "ghcr.io/evil/x/adapter@<ADAPTER_DIGEST>"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::images: adapter entry must be"* ]]
}

@test "refuses an adapter with the wrong role" {
  json_case adapterrole '.images[1].role = "server"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::images: adapter entry must be"* ]]
}

@test "refuses an unknown package API" {
  export PACKAGE_API=2
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::PACKAGE_API must be 1"* ]]
}

@test "refuses a missing YQ_IMAGE" {
  unset YQ_IMAGE
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"YQ_IMAGE is required"* ]]
  [ ! -s "$ARGLOG" ]
}

@test "refuses a missing GITHUB_OUTPUT" {
  unset GITHUB_OUTPUT
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"GITHUB_OUTPUT is required"* ]]
}

@test "fill pins both digests and leaves no placeholder" {
  run bash "$SCRIPT" fill
  [ "$status" -eq 0 ]
  local content
  content="$(cat "$OUT")"
  [[ "$content" != *"<GAME_DIGEST>"* ]]
  [[ "$content" != *"<ADAPTER_DIGEST>"* ]]
  [[ "$content" == *"game@${GAME_DIGEST}"* ]]
  [[ "$content" == *"adapter@${ADAPTER_DIGEST}"* ]]
}

@test "fill refuses a malformed digest" {
  export GAME_DIGEST='sha256:not-a-digest'
  run bash "$SCRIPT" fill
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::GAME_DIGEST is not sha256:<64 hex>"* ]]
  [ ! -e "$OUT" ]
}

@test "fill refuses a malformed adapter digest" {
  export ADAPTER_DIGEST='sha256:ABCDEF'
  run bash "$SCRIPT" fill
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::ADAPTER_DIGEST is not sha256:<64 hex>"* ]]
  [ ! -e "$OUT" ]
}

@test "fill refuses an invalid manifest before it writes anything" {
  json_case other '.identity.game = "other"'
  run bash "$SCRIPT" fill
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::identity.game must be 'katalogtest'"* ]]
  [ ! -e "$OUT" ]
}

@test "fill refuses a duplicated placeholder" {
  # Eine Kommentarzeile mit dem Platzhalter wird mitersetzt: die Zählprüfung
  # muss das bemerken.
  local dup="$TESTDIR/dup.yaml"
  cp "$MANIFEST" "$dup"
  printf '# game@<GAME_DIGEST>\n' >> "$dup"
  export MANIFEST="$dup"
  run bash "$SCRIPT" fill
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::game digest must appear exactly once"* ]]
  [ ! -e "$OUT" ]
}

@test "fill refuses a duplicated adapter placeholder" {
  local dup="$TESTDIR/dup.yaml"
  cp "$MANIFEST" "$dup"
  printf '# adapter@<ADAPTER_DIGEST>\n' >> "$dup"
  export MANIFEST="$dup"
  run bash "$SCRIPT" fill
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::adapter digest must appear exactly once"* ]]
  [ ! -e "$OUT" ]
}

@test "refuses a wrong adapter name" {
  json_case adaptername '.images[1].name = "game"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::images: adapter entry must be"* ]]
}

@test "refuses a leading zero in the tag" {
  export TAG='v0.01.0'
  json_case lz '.identity.version = "0.01.0"'
  run bash "$SCRIPT" check
  [ "$status" -eq 1 ]
  [[ "$output" == *"::error::TAG 'v0.01.0' is not a plain release tag"* ]]
  [ ! -s "$ARGLOG" ]
}

@test "fill replaces every placeholder on a line" {
  # Mehrere Platzhalter in einer Zeile: ohne g-Flag bliebe einer stehen.
  local multi="$TESTDIR/multi.yaml"
  cp "$MANIFEST" "$multi"
  printf '# <GAME_DIGEST> <GAME_DIGEST> <ADAPTER_DIGEST> <ADAPTER_DIGEST>\n' >> "$multi"
  export MANIFEST="$multi"
  run bash "$SCRIPT" fill
  [ "$status" -eq 0 ]
  local content
  content="$(cat "$OUT")"
  [[ "$content" != *"<GAME_DIGEST>"* ]]
  [[ "$content" != *"<ADAPTER_DIGEST>"* ]]
}

@test "fill leaves no partial file behind on failure" {
  local dup="$TESTDIR/dup.yaml"
  cp "$MANIFEST" "$dup"
  printf '# game@<GAME_DIGEST>\n' >> "$dup"
  export MANIFEST="$dup"
  run bash "$SCRIPT" fill
  [ "$status" -eq 1 ]
  [ -z "$(compgen -G "$OUT.partial.*")" ]
}

# identity.workloadKind ist im Kern Pflicht; die Zusammenfassung setzt den Wert in
# den PackageVersion-Schnipsel. check gibt ihn deshalb aus.
@test "check writes the workload kind of the manifest" {
  run bash "$SCRIPT" check
  [ "$status" -eq 0 ]
  grep -qx "workload_kind=GameServer" "$GITHUB_OUTPUT"
}

@test "check refuses a missing or malformed workload kind" {
  for f in 'del(.identity.workloadKind)' '.identity.workloadKind = ""' \
           '.identity.workloadKind = "gameServer"' '.identity.workloadKind = "Game Server"' \
           '.identity.workloadKind = "GameServer\nx=y"' '.identity.workloadKind = 3'; do
    : > "$GITHUB_OUTPUT"
    json_case wk "$f"
    run bash "$SCRIPT" check
    [ "$status" -eq 1 ]
    [[ "$output" == *"::error::identity.workloadKind"* ]]
    [ ! -s "$GITHUB_OUTPUT" ]
  done
}
