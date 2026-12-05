#!/usr/bin/env bats

load 'lib/assertions'
# Unit tests for scripts/osm-extract-build.sh. `docker` ist ein Stub, der den
# osmium-Schritt am Argument erkennt (extract, data.count.nodes, data.count.ways,
# header.boxes, osmosis_replication_timestamp) und je Schritt steuerbar ist.

setup() {
  TESTDIR="$(mktemp -d)"
  BINDIR="$TESTDIR/bin"
  mkdir -p "$BINDIR"
  ARGLOG="$TESTDIR/arglog"; : > "$ARGLOG"

  if ! command -v sha256sum > /dev/null; then
    printf '#!/usr/bin/env bash\nexec shasum -a 256 "$@"\n' > "$BINDIR/sha256sum"
    chmod +x "$BINDIR/sha256sum"
  fi

  cat > "$BINDIR/docker" <<'EOF'
#!/usr/bin/env bash
echo "docker $*" >> "$ARGLOG"
case "$*" in
  *data.count.nodes*) printf '%s\n' "${NODES_OUT-2293}" ;;
  *data.count.ways*) printf '%s\n' "${WAYS_OUT-327}" ;;
  *header.boxes*) printf '%s\n' "${BOX_OUT-(7.421,43.7305,7.425,43.7345)}" ;;
  *header.option.osmosis_replication_timestamp*) printf '%s\n' "${TS_OUT-2026-01-01T21:21:30Z}" ;;
  *" extract "*)
    if [[ "${EXTRACT_EXIT:-0}" -ne 0 ]]; then exit "$EXTRACT_EXIT"; fi
    printf 'extract-bytes' > "$WORK_DIR/art/ausschnitt.osm.pbf"
    ;;
  *) echo "docker stub: unexpected args: $*" >&2; exit 99 ;;
esac
EOF
  chmod +x "$BINDIR/docker"
  export PATH="$BINDIR:$PATH" ARGLOG

  export WORK_DIR="$TESTDIR/work"
  mkdir -p "$WORK_DIR"
  printf 'source-bytes' > "$WORK_DIR/source.osm.pbf"
  export GITHUB_OUTPUT="$TESTDIR/out"; : > "$GITHUB_OUTPUT"
  export BBOX='7.4210,43.7305,7.4250,43.7345'
  export DATA_TIMESTAMP='2026-01-01T21:21:30Z'
  export OSMIUM_IMAGE='ghcr.io/serverkraken/openstreetmap-overpass:v0.1.0@sha256:a49865d9fd605e9577da69b2a74dff92349b28493d17fb611017d7d5fed6b128'
  SCRIPT="$BATS_TEST_DIRNAME/../../scripts/osm-extract-build.sh"
}
teardown() { rm -rf "$TESTDIR"; }

out_get() { grep "^$1=" "$GITHUB_OUTPUT" | head -1 | cut -d= -f2-; }

@test "cuts the extract and reports counts" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  [ "$(out_get nodes)" = "2293" ]
  [ "$(out_get ways)" = "327" ]
  [ "$(out_get pbf_bytes)" = "13" ]
  [ "$(out_get pbf_sha256)" = "$(printf 'extract-bytes' | sha256sum | cut -d' ' -f1)" ]
  [ -f "$WORK_DIR/art/ausschnitt.osm.pbf" ]
}

@test "extract carries bbox, strategy and timestamp header" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  grep -q -- "--bbox 7.4210,43.7305,7.4250,43.7345" "$ARGLOG"
  grep -q -- "--strategy complete_ways" "$ARGLOG"
  grep -q -- "--set-bounds" "$ARGLOG"
  grep -q -- "--output-header=osmosis_replication_timestamp=2026-01-01T21:21:30Z" "$ARGLOG"
  grep -q -- "-o /work/art/ausschnitt.osm.pbf /work/source.osm.pbf" "$ARGLOG"
}

@test "every container runs as the calling user, so nothing needs a chown" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  total="$(grep -c '^docker run' "$ARGLOG")"
  [ "$total" -eq 5 ]
  [ "$(grep -c -- "--user $(id -u):$(id -g) " "$ARGLOG")" -eq "$total" ]
  refute_grep -q chown "$ARGLOG"
}

@test "exit 137 explains the memory need" {
  EXTRACT_EXIT=137 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"osmium extract was killed (exit 137)"* ]]
  [[ "$output" == *"needs about 2 GiB"* ]]
  [[ "$output" == *"dind"* ]]
}

@test "any other extract failure keeps its exit code in the message" {
  EXTRACT_EXIT=1 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"osmium extract failed (exit 1)"* ]]
}

@test "empty extract fails: no ways" {
  WAYS_OUT=0 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"extract contains no ways — check bbox"* ]]
}

@test "empty extract fails: no nodes" {
  NODES_OUT=0 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"extract contains no nodes — check bbox"* ]]
}

@test "non-numeric count fails" {
  WAYS_OUT='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not read object counts"* ]]
}

@test "header box must equal the requested bbox" {
  BOX_OUT='(7.4,43.7,7.5,43.8)' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"extract header bbox"* ]]
  [[ "$output" == *"7.4,43.7,7.5,43.8"* ]]
  [[ "$output" == *"$BBOX"* ]]
}

@test "missing header box fails" {
  BOX_OUT='' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"extract header bbox"* ]]
}

@test "header box comparison is numeric" {
  BBOX='7.4210,43.7305,7.4250,43.7345' BOX_OUT='(7.421,43.7305,7.425,43.7345)' run bash "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "timestamp header must survive the cut" {
  TS_OUT='2025-12-31T00:00:00Z' run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [[ "$output" == *"extract lost the data timestamp"* ]]
}

@test "a failed check leaves no output behind" {
  WAYS_OUT=0 run bash "$SCRIPT"
  [ "$status" -eq 1 ]
  [ ! -s "$GITHUB_OUTPUT" ]
}

@test "every osmium container runs without network, capabilities or privilege escalation" {
  run bash "$SCRIPT"
  [ "$status" -eq 0 ]
  total="$(grep -c '^docker run' "$ARGLOG")"
  [ "$(grep -c -- '--network none' "$ARGLOG")" -eq "$total" ]
  [ "$(grep -c -- '--cap-drop ALL' "$ARGLOG")" -eq "$total" ]
  [ "$(grep -c -- '--security-opt no-new-privileges' "$ARGLOG")" -eq "$total" ]
}
