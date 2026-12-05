#!/usr/bin/env bats

load 'lib/assertions'
# Unit tests for scripts/osm-extract-fetch.sh. `curl` und `docker` sind Stubs:
# kein Netz, kein Container. Die Stubs protokollieren jeden Aufruf in $ARGLOG.

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"
  mkdir -p "$BINDIR"
  ARGLOG="$TESTDIR/arglog"; : > "$ARGLOG"

  # sha256sum/md5sum fehlen auf aelteren macOS: dann aus shasum/md5 nachbauen.
  if ! command -v sha256sum > /dev/null; then
    printf '#!/usr/bin/env bash\nexec shasum -a 256 "$@"\n' > "$BINDIR/sha256sum"
    chmod +x "$BINDIR/sha256sum"
  fi
  if ! command -v md5sum > /dev/null; then
    printf '#!/usr/bin/env bash\nmd5 -r "$@"\n' > "$BINDIR/md5sum"
    chmod +x "$BINDIR/md5sum"
  fi

  # curl: PBF-Abruf legt eine Datei an; der .md5-Abruf schreibt $MD5_BODY in die
  # Datei und gibt (wie `-w '%{http_code}'`) den Status auf stdout aus.
  cat > "$BINDIR/curl" <<'EOF'
#!/usr/bin/env bash
echo "curl $*" >> "$ARGLOG"
all="$*"
out=""; url=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    -o) out="$2"; shift 2 ;;
    -w) shift 2 ;;
    --max-filesize|--retry|--retry-delay|--speed-limit|--speed-time|--proto|--proto-redir) shift 2 ;;
    -*) shift ;;
    *) url="$1"; shift ;;
  esac
done
if [[ "$all" == *"--head"* ]]; then
  printf '%s' "${HEAD_CODE:-200}"
  exit "${CURL_HEAD_EXIT:-0}"
fi
if [[ "$url" == *.md5 ]]; then
  printf '%s\n' "${MD5_BODY:-}" > "$out"
  printf '%s' "${MD5_CODE:-200}"
  exit "${CURL_MD5_EXIT:-0}"
fi
if [[ "${CURL_PBF_EXIT:-0}" -ne 0 ]]; then exit "$CURL_PBF_EXIT"; fi
printf 'fake-pbf-bytes' > "$out"
EOF
  cat > "$BINDIR/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
printf '%s\n' "${TS_OUT-2026-01-01T21:21:30Z}"
exit "${DOCKER_EXIT:-0}"
EOF
  chmod +x "$BINDIR/curl" "$BINDIR/docker"
  export PATH="$BINDIR:$PATH" ARGLOG

  PBF_SHA256="$(printf 'fake-pbf-bytes' | sha256sum | cut -d' ' -f1)"
  PBF_MD5="$(printf 'fake-pbf-bytes' | md5sum | cut -d' ' -f1)"
  export MD5_BODY="$PBF_MD5  monaco-260101.osm.pbf"

  export WORK_DIR="$TESTDIR/work"
  export GITHUB_OUTPUT="$TESTDIR/out"; : > "$GITHUB_OUTPUT"
  export URL='https://download.geofabrik.de/europe/monaco-260101.osm.pbf'
  export SOURCE_PATH=''
  export SOURCE_SHA256=''
  export OSMIUM_IMAGE='ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0@sha256:a49865d9fd605e9577da69b2a74dff92349b28493d17fb611017d7d5fed6b128'
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/osm-extract-fetch.sh"
}
teardown() { rm -rf "$TESTDIR"; }

out_has() { grep -qxF "$1" "$GITHUB_OUTPUT"; }

@test "download writes sha256 and timestamp" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ -f "$WORK_DIR/source.osm.pbf" ]
  out_has "source_sha256=$PBF_SHA256"
  out_has 'data_timestamp=2026-01-01T21:21:30Z'
}

@test "download uses a bounded, https-only, retrying curl" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q -- "--proto =https" "$ARGLOG"
  grep -q -- "--proto-redir =https" "$ARGLOG"
  dl="$(grep '^curl' "$ARGLOG" | grep -v -e '\.md5' -e '--head')"
  [[ "$dl" == *" --max-filesize 4294967296 "* ]]
  [[ "$dl" == *" --retry-all-errors "* ]]
  [[ "$dl" == *" --retry 5 "* ]]
  [[ "$dl" == *" --globoff "* ]]
  grep -q -- "--speed-limit 10240" "$ARGLOG"
  grep -q -- "$URL" "$ARGLOG"
}

@test "does not follow a redirect to http" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  # alle drei Abrufe (HEAD, PBF, .md5) tragen die Sperre
  [ "$(grep -c -- "--proto-redir =https" "$ARGLOG")" -eq 3 ]
}

@test "repository file is copied without any network call" {
  printf 'repo-bytes' > "$TESTDIR/in.osm.pbf"
  URL='' SOURCE_PATH="$TESTDIR/in.osm.pbf" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK_DIR/source.osm.pbf")" = "repo-bytes" ]
  refute_grep -q '^curl' "$ARGLOG"
  out_has "source_sha256=$(printf 'repo-bytes' | sha256sum | cut -d' ' -f1)"
}

@test "404 names the yearly snapshots" {
  CURL_PBF_EXIT=22 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"not found"* ]]
  [[ "$output" == *"YY0101"* ]]
  [[ "$output" == *"$URL"* ]]
}

@test "oversized source fails" {
  CURL_PBF_EXIT=63 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"size limit"* ]]
}

@test "any other download failure keeps its curl exit code in the message" {
  CURL_PBF_EXIT=28 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"download failed (curl exit 28)"* ]]
}

@test "md5 mismatch fails" {
  MD5_BODY="$(printf '0%.0s' {1..32})  monaco-260101.osm.pbf" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"md5 mismatch"* ]]
}

@test "malformed md5 file fails" {
  MD5_BODY='<html>not a checksum</html>' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"md5"* ]]
}

@test "missing md5 file is a notice, not an error" {
  MD5_CODE=404 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::notice::"* ]]
}

@test "md5 fetch error other than 404 fails" {
  MD5_CODE=500 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"500"* ]]
}

@test "md5 transport failure fails" {
  CURL_MD5_EXIT=28 MD5_CODE=000 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
}

@test "matching source_sha256 passes" {
  SOURCE_SHA256="$PBF_SHA256" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "source_sha256 mismatch fails" {
  SOURCE_SHA256="$(printf '0%.0s' {1..64})" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"sha256 mismatch"* ]]
  [[ "$output" == *"$PBF_SHA256"* ]]
  [[ "$output" == *"$(printf '0%.0s' {1..64})"* ]]
}

@test "source_sha256 mismatch fails for a repository file too" {
  printf 'repo-bytes' > "$TESTDIR/in.osm.pbf"
  URL='' SOURCE_PATH="$TESTDIR/in.osm.pbf" SOURCE_SHA256="$(printf '0%.0s' {1..64})" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"sha256 mismatch"* ]]
}

@test "source_sha256 match passes for a repository file" {
  printf 'repo-bytes' > "$TESTDIR/in.osm.pbf"
  sum="$(printf 'repo-bytes' | sha256sum | cut -d' ' -f1)"
  URL='' SOURCE_PATH="$TESTDIR/in.osm.pbf" SOURCE_SHA256="$sum" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "a failed check leaves no output behind" {
  SOURCE_SHA256="$(printf '0%.0s' {1..64})" run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "empty replication timestamp fails" {
  TS_OUT='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source has no osmosis_replication_timestamp"* ]]
}

@test "timestamp must be RFC 3339" {
  TS_OUT='gestern' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"unexpected timestamp"* ]]
}

@test "a failing osmium call fails the script" {
  DOCKER_EXIT=3 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not read the header"* ]]
}

@test "osmium runs as the calling user, read-only on the source" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q -- "docker run --rm --network none --cap-drop ALL --security-opt no-new-privileges --user $(id -u):$(id -g) --entrypoint osmium -v $WORK_DIR:/in:ro $OSMIUM_IMAGE fileinfo -g header.option.osmosis_replication_timestamp /in/source.osm.pbf" "$ARGLOG"
}

@test "a 404 on the HEAD probe fails at once, before any download or retry" {
  HEAD_CODE=404 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"source not found"* ]]
  [[ "$output" == *"YY0101"* ]]
  refute_grep -q -e '--retry' "$ARGLOG"
  [ ! -e "$WORK_DIR/source.osm.pbf" ]
}

@test "a non-404 HEAD answer does not block the download" {
  HEAD_CODE=405 run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "every curl call turns off URL globbing" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^curl' "$ARGLOG")" -eq 3 ]
  [ "$(grep '^curl' "$ARGLOG" | grep -c -- '--globoff')" -eq 3 ]
}

@test "the md5 request is bounded in size and time" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  md5="$(grep '^curl' "$ARGLOG" | grep '\.md5')"
  [[ "$md5" == *" --max-filesize 4096 "* ]]
  [[ "$md5" == *" --max-time 60 "* ]]
}

@test "without source_sha256 the notice says only the server's own md5 was checked" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"::notice::"*"only the md5 from the same server"* ]]
}

@test "with source_sha256 there is no such notice" {
  SOURCE_SHA256="$PBF_SHA256" run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"only the md5 from the same server"* ]]
}

@test "osmium runs without network, capabilities or privilege escalation" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  d="$(grep '^docker' "$ARGLOG")"
  [[ "$d" == *"--network none"* ]]
  [[ "$d" == *"--cap-drop ALL"* ]]
  [[ "$d" == *"--security-opt no-new-privileges"* ]]
}

@test "a source_path starting with a dash is copied as a file, not as an option" {
  mkdir -p "$TESTDIR/d" && cd "$TESTDIR/d" && printf 'dash' > ./-x.osm.pbf
  URL='' SOURCE_PATH=-x.osm.pbf run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(cat "$WORK_DIR/source.osm.pbf")" = "dash" ]
}
