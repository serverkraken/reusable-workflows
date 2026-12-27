#!/usr/bin/env bats

load 'lib/assertions'
# Unit tests for scripts/osm-extract-plan.sh. Kein Netz, kein Docker: das
# Skript prueft nur Eingaben und leitet Datum, URL und Ziel ab. Einzig `date`
# wird gestubbt, damit der Jahreswechsel kein Testfaktor ist.

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"
  mkdir -p "$BINDIR" "$TESTDIR/repo/fx"
  cat > "$BINDIR/date" <<'EOF'
#!/usr/bin/env bash
if [[ "$*" == "-u +%y" ]]; then echo "${FAKE_YEAR:-26}"; exit 0; fi
echo "date stub: unexpected args: $*" >&2
exit 99
EOF
  chmod +x "$BINDIR/date"
  export PATH="$BINDIR:$PATH"

  cd "$TESTDIR/repo"
  : > fx/a.osm.pbf
  : > fx/a.txt

  export GITHUB_OUTPUT="$TESTDIR/out"; : > "$GITHUB_OUTPUT"
  export SOURCE_URL='https://download.geofabrik.de/europe/monaco-{date}.osm.pbf'
  export SOURCE_PATH=''
  export DATA_DATE='260101'
  export SOURCE_SHA256=''
  export BBOX='6.6610,50.9059,6.6896,50.9240'
  export ARTIFACT_NAME='gen/osm-kerpen-sindorf'
  export OSMIUM_IMAGE='ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0@sha256:a49865d9fd605e9577da69b2a74dff92349b28493d17fb611017d7d5fed6b128'
  export ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0@sha256:5fabb4e523de1781443c227fca62782a51aeacd044413c07f54dc64935d7f013'
  export REPO_OWNER='serverkraken'
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/osm-extract-plan.sh"
}
teardown() { cd /; rm -rf "$TESTDIR"; }

out_has() { grep -qxF "$1" "$GITHUB_OUTPUT"; }

@test "native ORAS needs no image override and still requires a pinned osmium" {
  ORAS_IMAGE='' run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  ORAS_IMAGE='' OSMIUM_IMAGE=unverified run bash "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *osmium_image* ]]
}

@test "resolves date placeholder" {
  SOURCE_URL='https://h/x-{date}.osm.pbf' DATA_DATE=261101 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  out_has 'url=https://h/x-261101.osm.pbf'
  out_has 'date=261101'
  out_has 'tag=261101'
  out_has 'source_label=https://h/x-261101.osm.pbf'
}

@test "empty date is the yearly snapshot of the current year" {
  DATA_DATE='' FAKE_YEAR=27 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  out_has 'date=270101'
  out_has 'tag=270101'
}

@test "rejects both sources" {
  SOURCE_PATH=fx/a.osm.pbf run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"exactly one of source_url and source_path"* ]]
}

@test "rejects no source" {
  SOURCE_URL='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"exactly one of source_url and source_path"* ]]
}

@test "rejects non-https url" {
  SOURCE_URL='http://h/x-{date}.osm.pbf' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source_url must start with https://"* ]]
}

@test "rejects url without placeholder" {
  SOURCE_URL='https://h/x.osm.pbf' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must contain {date}"* ]]
}

@test "accepts a file in the repository" {
  SOURCE_URL='' SOURCE_PATH=fx/a.osm.pbf run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  out_has 'url='
  out_has 'source_label=repo:fx/a.osm.pbf'
}

@test "rejects a path outside the repository" {
  for p in ../a.osm.pbf /etc/a.osm.pbf fx/../../a.osm.pbf; do
    SOURCE_URL='' SOURCE_PATH="$p" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"source_path must stay inside the repository"* ]]
  done
}

@test "rejects a symlinked source_path" {
  mkdir -p "$TESTDIR/outside"
  : > "$TESTDIR/outside/b.osm.pbf"
  ln -s "$TESTDIR/outside/b.osm.pbf" fx/link.osm.pbf
  SOURCE_URL='' SOURCE_PATH=fx/link.osm.pbf run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source_path must stay inside the repository"* ]]
}

@test "rejects a path whose directory is a symlink out of the repository" {
  mkdir -p "$TESTDIR/outside"
  : > "$TESTDIR/outside/b.osm.pbf"
  ln -s "$TESTDIR/outside" fxlink
  SOURCE_URL='' SOURCE_PATH=fxlink/b.osm.pbf run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source_path must stay inside the repository"* ]]
}

@test "rejects a missing file" {
  SOURCE_URL='' SOURCE_PATH=fx/fehlt.osm.pbf run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source_path not found"* ]]
}

@test "rejects a path that is not a pbf" {
  SOURCE_URL='' SOURCE_PATH=fx/a.txt run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must end in .osm.pbf"* ]]
}

@test "rejects malformed date" {
  for d in 2026-01-01 261301 260132 26011; do
    DATA_DATE="$d" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"data_date must be YYMMDD"* ]]
  done
}

@test "rejects malformed source_sha256" {
  for s in abc "$(printf '0%.0s' {1..63})" "$(printf 'A%.0s' {1..64})" "$(printf 'g%.0s' {1..64})"; do
    SOURCE_SHA256="$s" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"source_sha256 must be 64 lowercase hex"* ]]
  done
}

@test "accepts a well-formed source_sha256" {
  SOURCE_SHA256="$(printf 'a%.0s' {1..64})" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "rejects bbox with wrong order" {
  BBOX='6.6896,50.9059,6.6610,50.9240' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"west must be less than east"* ]]
}

@test "rejects bbox with south not less than north" {
  BBOX='6.66,50.95,6.68,50.90' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"south must be less than north"* ]]
}

@test "rejects bbox with three values" {
  BBOX='6.66,50.90,6.68' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"bbox must be W,S,E,N"* ]]
}

@test "rejects bbox with a non-number" {
  BBOX='6.66,50.90,abc,50.95' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"bbox must be W,S,E,N"* ]]
}

@test "rejects bbox out of range" {
  BBOX='6.66,50.90,6.68,91' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"latitude out of range"* ]]
  BBOX='6.66,50.90,181,51' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"longitude out of range"* ]]
}

@test "derives image and lowercases the owner" {
  REPO_OWNER=ServerKraken run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  out_has 'image=ghcr.io/serverkraken/gen/osm-kerpen-sindorf'
}

@test "rejects artifact name with uppercase or leading slash" {
  for n in Gen/x /x x//y; do
    ARTIFACT_NAME="$n" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"artifact_name"* ]]
  done
}

@test "rejects osmium image without digest" {
  OSMIUM_IMAGE='ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must be pinned as name:tag@sha256:<64 hex>"* ]]
}

@test "rejects oras image without digest" {
  ORAS_IMAGE='ghcr.io/oras-project/oras:v1.4.0' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must be pinned as name:tag@sha256:<64 hex>"* ]]
}

@test "rejects an image pinned by digest only (no tag)" {
  ORAS_IMAGE='ghcr.io/oras-project/oras@sha256:5fabb4e523de1781443c227fca62782a51aeacd044413c07f54dc64935d7f013' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"must be pinned as name:tag@sha256:<64 hex>"* ]]
}

@test "a failed check writes nothing to GITHUB_OUTPUT" {
  BBOX='6.6896,50.9059,6.6610,50.9240' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "rejects a source_path with a newline that would inject an output" {
  nl=$'fx/x\nimage=evil\n.osm.pbf'
  mkdir -p fx
  : > "$nl"
  SOURCE_URL='' SOURCE_PATH="$nl" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source_path"* ]]
  refute_grep -q 'image=evil' "$GITHUB_OUTPUT"
}

@test "rejects a source_path with spaces or shell metacharacters" {
  for n in 'fx/a b.osm.pbf' 'fx/a;b.osm.pbf' 'fx/$x.osm.pbf'; do
    : > "$n"
    SOURCE_URL='' SOURCE_PATH="$n" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"source_path"* ]]
  done
}

@test "rejects a source_path that starts with a dash" {
  : > ./-x.osm.pbf
  SOURCE_URL='' SOURCE_PATH=-x.osm.pbf run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source_path"* ]]
}

@test "rejects a bbox with a trailing separator, five values or a newline" {
  for b in '7,43,8,44,' '7,43,8,44,5' $'6.66,50.90,6.68,50.95\nimage=evil' '7.4,43.7,7.5,43.8 ' '6,66,50.9,6.68,x'; do
    BBOX="$b" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"bbox must be W,S,E,N"* ]]
  done
  refute_grep -q 'image=evil' "$GITHUB_OUTPUT"
}

@test "rejects a source_url with userinfo, brackets or braces" {
  for u in 'https://user@h/x-{date}.osm.pbf' 'https://h/[a-z]-{date}.osm.pbf' 'https://h/{a,b}-{date}.osm.pbf' 'https://h/x-{date}.osm.pbf}'; do
    SOURCE_URL="$u" run bash "$SCRIPT"
    [ "$status" -eq 1 ]
    [[ "$output" == *"source_url must not contain"* ]]
  done
}

@test "rejects a source_url with a newline" {
  SOURCE_URL=$'https://h/x-{date}.osm.pbf\nimage=evil' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  refute_grep -q 'image=evil' "$GITHUB_OUTPUT"
}
