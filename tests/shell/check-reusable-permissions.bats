#!/usr/bin/env bats
# Tests for tests/conventions/check-reusable-permissions.py
#
# The gate exists because granting a reusable-workflow job too few permissions
# does not fail the JOB — it aborts the entire RUN with `startup_failure`, no
# annotation and no log. Measured on runs 33074131069 / 33074876898.

setup() {
  REPO_ROOT="$(git rev-parse --show-toplevel)"
  SCRIPT="$REPO_ROOT/tests/conventions/check-reusable-permissions.py"
  FIXTURE_DIR="$(mktemp -d)"
  mkdir -p "$FIXTURE_DIR/.github/workflows"
  cd "$FIXTURE_DIR"
  cat > .github/workflows/atom.yml <<'YAML'
on:
  workflow_call:
permissions:
  contents: write
  packages: write
jobs:
  work:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
YAML
}

teardown() {
  rm -rf "$FIXTURE_DIR"
}

@test "accepts a caller granting exactly what the atom declares" {
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/atom.yml
    permissions:
      contents: write
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "accepts a caller granting more than the atom declares" {
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/atom.yml
    permissions:
      contents: write
      packages: write
      issues: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "flags a missing scope — the defect that aborts the whole run" {
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/atom.yml
    permissions:
      contents: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"packages: none"* ]]
  [[ "$output" == *"startup"* ]]
}

@test "flags a scope granted too weakly" {
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/atom.yml
    permissions:
      contents: read
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"contents: read"* ]]
}

# Omitting permissions entirely is a different, legitimate choice: the job
# inherits the calling workflow's defaults. The gate must not force a grant.
@test "ignores a caller that declares no permissions at all" {
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/atom.yml
    secrets: inherit
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"0 caller job(s) checked"* ]]
}

@test "ignores a call to a workflow outside the catalog" {
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: someorg/other/.github/workflows/thing.yml@v1
    permissions:
      contents: read
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

# ---- Jobblock-Rechte des Callee (R1) -----------------------------------------
# Der Bedarf eines Callee ist die Vereinigung aus seinem Workflow-Block und
# allen seinen Jobbloecken. GitHub prueft das statisch: ein Jobblock, den der
# Aufrufer nicht deckt, laesst den ganzen Lauf mit startup_failure enden, auch
# wenn der Job per `if:` uebersprungen wuerde.

@test "job-level id-token in callee requires a grant" {
  cat > .github/workflows/jobonly.yml <<'YAML'
on:
  workflow_call:
jobs:
  sign:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps:
      - run: echo hi
YAML
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/jobonly.yml
    permissions:
      contents: read
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"id-token: none"* ]]
  [[ "$output" == *"startup"* ]]
}

@test "callee without any block needs nothing" {
  cat > .github/workflows/noblock.yml <<'YAML'
on:
  workflow_call:
jobs:
  work:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
YAML
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/noblock.yml
    permissions:
      contents: read
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"1 caller job(s) checked"* ]]
}

@test "union of workflow and job blocks" {
  cat > .github/workflows/mixed.yml <<'YAML'
on:
  workflow_call:
permissions:
  contents: read
jobs:
  sign:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      id-token: write
    steps:
      - run: echo hi
YAML
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/mixed.yml
    permissions:
      contents: read
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"id-token: none"* ]]

  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/mixed.yml
    permissions:
      contents: read
      id-token: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

# ---- docker-build.yml: jeder Aufrufer traegt einen eigenen Block (R2, R3) -----

# Stufe-B-Form des Callee: ohne Workflow-Block, nur Jobbloecke ohne id-token.
write_docker_build_callee() {
  cat > .github/workflows/docker-build.yml <<'YAML'
on:
  workflow_call:
jobs:
  build:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    steps:
      - run: echo hi
YAML
}

@test "docker-build caller without block is refused" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    secrets: inherit
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"docker-build.yml"* ]]
  [[ "$output" == *"no permissions"* ]]
}

@test "docker-build caller without block is refused for a rendered golden" {
  mkdir -p tests/fixtures/onboard/demo/expected/.github/workflows
  cat > tests/fixtures/onboard/demo/expected/.github/workflows/prerelease.yml <<'YAML'
on: push
jobs:
  build:
    uses: serverkraken/reusable-workflows/.github/workflows/docker-build.yml@v5
    secrets: inherit
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"prerelease.yml"* ]]
  [[ "$output" == *"no permissions"* ]]
}

@test "signing docker-build caller without id-token is refused" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
    with:
      sign: ${{ inputs.sign }}
      attest: false
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"id-token: write"* ]]
}

@test "docker-build caller with default sign is refused without id-token" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"id-token: write"* ]]
}

@test "non-signing docker-build caller may omit id-token" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
    with:
      sign: false
      attest: false
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "docker-build caller with only sign false still needs id-token" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
    with:
      sign: false
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"id-token: write"* ]]
}

# Die Markierung ist die einzige Ausnahme von R3: ein Fehlerpfad-Test, der
# genau den Aufruf ohne id-token beweisen soll. Nur die Nightly darf sie tragen.
@test "marked failure path may omit id-token" {
  write_docker_build_callee
  cat > .github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  test-missing-id-token:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "marker outside the nightly is refused" {
  write_docker_build_callee
  cat > .github/workflows/integration.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  test-missing-id-token:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"expects-missing-id-token"* ]]
  [[ "$output" == *"failure-paths-nightly.yml"* ]]
}

# ---- Zeilenkommentare (Review I1) ---------------------------------------------
# Ein Kommentar hinter einer Rechtezeile oder hinter `uses:` darf weder den
# Bedarf des Callee verkleinern noch einen docker-build-Aufruf aus R2/R3 loesen.

@test "callee permission line with trailing comment is still read as need" {
  cat > .github/workflows/commented.yml <<'YAML'
on:
  workflow_call:
permissions:
  contents: read
  actions: read  # SARIF-Telemetrie
YAML
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  call:
    uses: ./.github/workflows/commented.yml
    permissions:
      contents: read
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"actions: none"* ]]
}

@test "docker-build uses with trailing comment still falls under R2" {
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: serverkraken/reusable-workflows/.github/workflows/docker-build.yml@0123456789abcdef0123456789abcdef01234567 # v4.39.0
    secrets: inherit
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no permissions"* ]]
}

@test "caller permission line with trailing comment counts as granted" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
      id-token: write  # cosign keyless
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

# ---- Goldens: R3 und Marker (Review I2) ----------------------------------------

@test "signing docker-build caller without id-token is refused in a golden" {
  mkdir -p tests/fixtures/onboard/demo/expected/.github/workflows
  cat > tests/fixtures/onboard/demo/expected/.github/workflows/prerelease.yml <<'YAML'
on: push
jobs:
  build:
    uses: serverkraken/reusable-workflows/.github/workflows/docker-build.yml@v5
    permissions:
      contents: read
      packages: write
    secrets: inherit
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"prerelease.yml"* ]]
  [[ "$output" == *"id-token: write"* ]]
}

@test "marker in a golden is refused even in a file named like the nightly" {
  mkdir -p tests/fixtures/onboard/demo/expected/.github/workflows
  cat > tests/fixtures/onboard/demo/expected/.github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  build:
    uses: serverkraken/reusable-workflows/.github/workflows/docker-build.yml@v5
    permissions:
      contents: read
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"expects-missing-id-token"* ]]
}

# ---- Marker: Grenzen (Review M1) ------------------------------------------------

@test "marker does not lift R2" {
  write_docker_build_callee
  cat > .github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  test-no-block:
    uses: ./.github/workflows/docker-build.yml
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"no permissions"* ]]
}

@test "marker only counts directly above the job" {
  write_docker_build_callee
  cat > .github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token

  test-missing-id-token:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"id-token: write"* ]]
}

# ---- Stufe B: docker-build.yml ohne Workflow-Block (Task 3b) ---------------------
# Der Callee traegt Jobbloecke ohne id-token; `sign` und `id-token-check` tragen
# keinen und erben die Rechte des Aufrufers. R1 bildet die Vereinigung nur aus
# den vorhandenen Bloecken, also ohne id-token: R1 laesst den Aufruf durch, und
# R3 entscheidet allein, ob er signieren darf.

write_blockless_sign_callee() {
  cat > .github/workflows/docker-build.yml <<'YAML'
on:
  workflow_call:
jobs:
  version:
    runs-on: ubuntu-latest
    permissions:
      contents: read
    steps:
      - run: echo hi
  id-token-check:
    needs: version
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
  merge:
    needs: [version, id-token-check]
    runs-on: ubuntu-latest
    permissions:
      contents: read
      packages: write
    steps:
      - run: echo hi
  sign:
    needs: [version, merge]
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
YAML
}

@test "blockless sign job: a non-signing caller without id-token passes" {
  write_blockless_sign_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
    with:
      sign: false
      attest: false
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "blockless sign job: a signing caller without id-token is still refused" {
  write_blockless_sign_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
    with:
      sign: false
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"R3"* ]]
}

# ---- Veraltete Markierung (Ledger M2) -----------------------------------------
# Gegenprobe zu "marked failure path may omit id-token": dort verletzt der Job R3
# und die Markierung ist berechtigt. Hier verletzt er R3 nicht, die Markierung
# stellt nichts mehr frei und muss weg.

@test "stale marker above a call that grants id-token is refused" {
  write_docker_build_callee
  cat > .github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  test-missing-id-token:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
      id-token: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"stale marker"* ]]
}

@test "stale marker above a call with literal sign false and attest false is refused" {
  write_docker_build_callee
  cat > .github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  test-missing-id-token:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
    with:
      sign: false
      attest: false
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"stale marker"* ]]
}

@test "stale marker above a job that does not call docker-build is refused" {
  cat > .github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  test-something:
    runs-on: ubuntu-latest
    steps:
      - run: echo hi
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"stale marker"* ]]
}

@test "a justified marker is not reported as stale" {
  write_docker_build_callee
  cat > .github/workflows/failure-paths-nightly.yml <<'YAML'
on: push
jobs:
  # gate: expects-missing-id-token
  test-missing-id-token:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" != *"stale"* ]]
}

# ---- R4: Obergrenze fuer den Aufrufer-Block (Review I2) -------------------------
# `sign` und `id-token-check` erben die Rechte des Aufrufers ungekappt. Der Block
# eines docker-build-Aufrufers darf deshalb nur contents: read, packages: write,
# id-token: write und pull-requests: write enthalten.

@test "R4: docker-build caller with the four rights passes" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
      id-token: write
      pull-requests: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "R4: a weaker level than the ceiling passes" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
      id-token: write
      pull-requests: read
YAML
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
}

@test "R4: contents write is refused" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: write
      packages: write
      id-token: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"R4"* ]]
  [[ "$output" == *"contents: write"* ]]
}

@test "R4: a foreign scope is refused" {
  write_docker_build_callee
  cat > .github/workflows/caller.yml <<'YAML'
on: push
jobs:
  build:
    uses: ./.github/workflows/docker-build.yml
    permissions:
      contents: read
      packages: write
      id-token: write
      actions: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"R4"* ]]
  [[ "$output" == *"actions: write"* ]]
}

@test "R4: applies to a remote caller in a golden too" {
  mkdir -p tests/fixtures/onboard/demo/expected/.github/workflows
  cat > tests/fixtures/onboard/demo/expected/.github/workflows/release.yml <<'YAML'
on: push
jobs:
  build:
    uses: serverkraken/reusable-workflows/.github/workflows/docker-build.yml@v5
    permissions:
      contents: read
      packages: write
      id-token: write
      issues: write
YAML
  run python3 "$SCRIPT"
  [ "$status" -ne 0 ]
  [[ "$output" == *"issues: write"* ]]
}
