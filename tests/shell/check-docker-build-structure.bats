#!/usr/bin/env bats
# Tests for tests/conventions/check-docker-build-structure.py
#
# Jede Mutation arbeitet an einer KOPIE der echten docker-build.yml und muss vom
# Check gefangen werden. Die unveraenderte Kopie muss bestehen (Gegenprobe).

setup() {
  REPO_ROOT="$(git rev-parse --show-toplevel)"
  SCRIPT="$REPO_ROOT/tests/conventions/check-docker-build-structure.py"
  WORK="$(mktemp -d)"
  COPY="$WORK/docker-build.yml"
  cp "$REPO_ROOT/.github/workflows/docker-build.yml" "$COPY"
}

teardown() {
  rm -rf "$WORK"
}

# mutate OLD NEW: ersetzt genau eine Stelle; scheitert, wenn OLD nicht genau
# einmal vorkommt (damit ein Umbau der Datei die Mutation nicht stumm laufen laesst).
mutate() {
  python3 - "$COPY" "$1" "$2" <<'PY'
import sys
p, old, new = sys.argv[1:4]
s = open(p).read()
assert s.count(old) == 1, f"{old!r} kommt {s.count(old)}x vor"
open(p, "w").write(s.replace(old, new))
PY
}

@test "the real docker-build.yml holds all rules" {
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -eq 0 ]
}

@test "merge without needs id-token-check is refused" {
  mutate "    needs: [version, build, id-token-check]" "    needs: [version, build]"
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"merge.needs fehlt: id-token-check"* ]]
}

@test "merge without needs build is refused" {
  mutate "    needs: [version, build, id-token-check]" "    needs: [version, id-token-check]"
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"merge.needs fehlt: build"* ]]
}

@test "merge with always() is refused" {
  mutate "    needs: [version, build, id-token-check]" "    needs: [version, build, id-token-check]
    if: always()"
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"always()"* ]]
}

@test "a workflow-level permissions block is refused" {
  mutate $'\njobs:\n' $'\npermissions:\n  contents: read\n\njobs:\n'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Workflow-Block"* ]]
}

@test "a permissions block on id-token-check is refused" {
  mutate "    name: check id-token" $'    name: check id-token\n    permissions:\n      contents: read'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"id-token-check traegt einen Rechteblock"* ]]
}

@test "a job-level if on id-token-check is refused" {
  mutate "    name: check id-token" $'    name: check id-token\n    if: inputs.sign'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Job-"* ]]
}

@test "a permissions block on sign is refused" {
  mutate "    name: sign and publish moving tags" $'    name: sign and publish moving tags\n    permissions:\n      id-token: write'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"sign traegt einen Rechteblock"* ]]
}

@test "sign with a narrower job condition is refused" {
  mutate $'    if: inputs.sign || inputs.attest\n    needs: [version, merge]' $'    if: inputs.sign\n    needs: [version, merge]'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"S4 sign"* ]]
}

@test "moving tags in merge without the negated condition are refused" {
  mutate "if: \${{ !(inputs.sign || inputs.attest) }}" "if: \${{ true }}"
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"S4 merge"* ]]
}

@test "a step after the moving tags in sign is refused" {
  mutate $'\n  post-comment:' $'      - name: Late\n        run: echo late\n\n  post-comment:'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"letzter Schritt"* ]]
}

@test "a checkout in sign is refused" {
  mutate "      - name: Install Cosign" $'      - uses: actions/checkout@v6\n      - name: Install Cosign'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"S6"* ]]
}

@test "a missing attest step in sign is refused" {
  mutate "      - name: Attest build provenance (cosign SLSA v0.2)" "      - name: Attest renamed"
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Attest build provenance"* ]]
}

# ---- Runde 2: gleichwertige Mutationen (N2) und Docker-Hub-Login (N1) -----------

@test "merge with any job-level if is refused" {
  mutate "    needs: [version, build, id-token-check]" $'    needs: [version, build, id-token-check]\n    if: ${{ !cancelled() }}'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"Job-"* ]]
}

@test "sign without needs merge is refused" {
  mutate $'    if: inputs.sign || inputs.attest\n    needs: [version, merge]' $'    if: inputs.sign || inputs.attest\n    needs: [version]'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"sign.needs fehlt: merge"* ]]
}

@test "imagetools create in an earlier step of sign is refused" {
  mutate "      - name: Install Cosign" $'      - name: Early tag\n        run: docker buildx imagetools create -t x/y:latest x/y@sha256:0\n      - name: Install Cosign'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"vor dem letzten Schritt"* ]]
}

@test "an if on the moving tags step of sign is refused" {
  mutate $'      - name: Publish moving tags onto the signed digest\n' $'      - name: Publish moving tags onto the signed digest\n        if: false\n'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"traegt ein `if`"* ]]
}

@test "a docker login run step in sign is refused" {
  mutate "      - name: Install Cosign" $'      - name: Hub login\n        run: echo t | docker login -u u --password-stdin\n      - name: Install Cosign'
  run python3 "$SCRIPT" "$COPY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"docker login"* ]]
}
