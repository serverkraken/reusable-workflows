#!/usr/bin/env bats

setup() {
  export ROOT="$BATS_TEST_DIRNAME/../.." WORK="$BATS_TEST_TMPDIR"
  cd "$WORK"
  export PATH="$WORK:$PATH" SEVERITY=CRITICAL SCANNERS=secret IGNORE_UNFIXED=true
  export RUNNER_TEMP="$WORK"
  export IMAGE=ghcr.io/test/fixture:v1 PLATFORMS=linux/amd64,linux/arm64
  export TIMEOUT_MINUTES=17
  export PATHS=$'private dir\n\nignored/*' FILES='a *.txt'
  mkdir -p ignored .catalog
  touch ignored/expanded
  ln -s "$ROOT/scripts" .catalog/scripts
  for kind in fs image; do
    python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/trivy-$kind.yml" scan > "$kind.sh"
  done
  cat > trivy <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" >> "$WORK/$1.args"
mode=$1
while [[ $# -gt 0 ]]; do
  if [[ "$1" == --output ]]; then out=$2; break; fi
  shift
done
if [[ "$mode" == convert ]]; then
  [[ -z "$FAIL" ]] || exit 29
  echo '{"version":"2.1.0","runs":[{"tool":{"driver":{"name":"Trivy","rules":[]}},"results":[]}]}' > "$out"
else
  echo '{"Results":[]}' > "$out"
fi
STUB
  chmod +x trivy
}

@test "filesystem scan preserves literal paths and globs and converts once" {
  touch .trivyignore.yaml
  bash fs.sh
  python3 - <<'PY'
from pathlib import Path
args=Path("fs.args").read_text().splitlines()
assert args.count("fs")==1 and args.count("--skip-dirs")==3
for flag, value in (("--skip-dirs","private dir"),("--skip-dirs","ignored/*"),
                    ("--skip-files","a *.txt"),("--ignorefile",".trivyignore.yaml")):
    assert args[args.index(value)-1] == flag
assert Path("convert.args").read_text().splitlines().count("convert")==1
PY
}

@test "one scan and one conversion per image platform with the same exclusions" {
  bash image.sh
  python3 - <<'PY'
from pathlib import Path
args=Path("image.args").read_text().splitlines()
assert args.count("image")==2 and args.count("linux/amd64")==args.count("linux/arm64")==1
assert args.count("--skip-dirs")==args.count("--skip-files")==4
assert args.count("private dir")==args.count("ignored/*")==4
assert Path("convert.args").read_text().splitlines().count("convert")==2
assert Path("trivy-image.sarif").is_file() and Path("trivy-image.json").is_file()
PY
}

@test "conversion errors fail both scan jobs" {
  for kind in image fs; do
    run env FAIL=true bash "$kind.sh"
    [ "$status" -eq 29 ]
  done
}

@test "image scan passes the configured job timeout to Trivy on every platform" {
  local file="$ROOT/.github/workflows/trivy-image.yml" timeout
  timeout=$(yq -r '.jobs.scan.timeout-minutes' "$file")
  [ "$timeout" = '${{ inputs.timeout_minutes }}' ]
  [ "$(yq -r '.jobs.scan.steps[] | select(.id == "scan") | .env.TIMEOUT_MINUTES' "$file")" = "$timeout" ]
  bash image.sh
  python3 - <<'PY'
from pathlib import Path
args = Path("image.args").read_text().splitlines()
assert [args[i+1] for i, v in enumerate(args) if v == "--timeout"] == ["17m", "17m"]
PY
}

@test "Trivy installer verifies the matching release and architecture before extraction" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/actions/install-trivy/action.yml" install > install.sh
  export REQUESTED_TRIVY_VERSION=1.2.3
  export GITHUB_ACTION_PATH="$ROOT/actions/install-trivy" GITHUB_PATH="$WORK/github-path"
  export HASH
  HASH=$(printf 'archive' | sha256sum | cut -d' ' -f1)
  cat > curl <<'STUB'
#!/usr/bin/env bash
if [[ "$2" == *api.github.com* ]]; then
  printf '{"tag_name":"v%s","assets":[{"name":"trivy_1.2.3_Linux-%s.tar.gz","digest":"sha256:%s"}]}' "$TAG" "$SUFFIX" "$HASH"
else
  printf 'archive' > "${!#}"
fi
STUB
  printf '#!/usr/bin/env bash\necho "$ARCH_STUB"\n' > uname
  cat > tar <<'STUB'
#!/usr/bin/env bash
echo extract >> "$WORK/trace"
printf '#!/usr/bin/env bash\necho execute >> "$WORK/trace"\n' > trivy
STUB
  printf '#!/usr/bin/env bash\nexit 91\n' > sudo
  printf '#!/usr/bin/env bash\nexit 92\n' > trivy
  chmod +x curl uname tar sudo trivy
  export TAG=1.2.3 ARCH_STUB=x86_64 SUFFIX=64bit
  for arch in x86_64 aarch64; do
    if [[ "$arch" == aarch64 ]]; then export SUFFIX=ARM64; fi
    : > trace
    run env ARCH_STUB="$arch" bash install.sh
    [ "$status" -eq 0 ]
    [ "$(<trace)" = $'extract\nexecute' ]
    [ -x "$(tail -1 "$GITHUB_PATH")/trivy" ]
  done
  export SUFFIX=64bit
  for wrong in TAG=1.2.4 SUFFIX=ARM64 HASH= HASH="$(printf '%064d' 1)"; do
    : > trace
    run env "$wrong" bash install.sh
    [ "$status" -ne 0 ]
    [ ! -s trace ]
  done
}

@test "same path with two report names keeps both scan results" {
  file="$ROOT/.github/workflows/trivy-fs.yml"
  [[ "$(yq '.concurrency.group' "$file")" == *'inputs.report_slug'* ]]
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$file" slug > slug.sh
  for slug in source deps; do
    RAW="$slug" GITHUB_OUTPUT="$slug.out" bash slug.sh
    [ "$(sed -n 's/^category=//p' "$slug.out")" = ":$slug" ]
    suffix=$(sed -n 's/^artifact=//p' "$slug.out")
    bash fs.sh
    cp trivy-fs.sarif "trivy-fs-sarif$suffix"
  done
  for slug in source deps; do
    jq -e '.runs[0].tool.driver.name=="Trivy"' "trivy-fs-sarif-$slug"
  done
}

@test "only retry a transient pull once for the exact same digest and discard partial output" {
  export PLATFORMS=linux/amd64 IMAGE="ghcr.io/org/app@sha256:$(printf 'a%.0s' {1..64})"
  mv trivy actual
  printf '#!/usr/bin/env bash\nexit 0\n' > sleep
  cat > trivy <<'STUB'
#!/usr/bin/env bash
if [[ $1 == image ]]; then
  echo "${!#}" >> attempts
  if [[ ! -e attempted || -n "$ALWAYS" ]]; then
    touch attempted trivy-image-linux-amd64.json
    echo "$CAUSE" >&2
    exit 21
  fi
  [[ ! -e trivy-image-linux-amd64.json ]] || exit 8
fi
exec actual "$@"
STUB
  chmod +x trivy sleep
  export CAUSE
  for CAUSE in 'stream error: PROTOCOL_ERROR received from peer' \
               'stream error: stream ID 5; PROTOCOL_ERROR; received from peer'; do
    rm -f attempted attempts
    bash image.sh
    [ "$(grep -cFx "$IMAGE" attempts)" = 2 ]
  done
  for mode in 'ALWAYS=1' 'IMAGE=ghcr.io/org/app:tag' 'CAUSE=unauthorized' \
              "CAUSE=denied: $CAUSE" 'CAUSE=analysis: context deadline exceeded' 'CAUSE=unknown error'; do
    rm -f attempted attempts
    run env "$mode" bash image.sh
    [ "$status" = 21 ]
    expected=1
    if [[ $mode == ALWAYS* ]]; then expected=2; fi
    [ "$(wc -l < attempts)" -eq "$expected" ]
  done
}

@test "only a complete blocking scan of an explicit digest supplies promotion evidence" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/trivy-image.yml" evidence > evidence
  export IMAGE="ghcr.io/org/app@sha256:$(printf 'a%.0s' {1..64})" COUNT=0 BLOCK=true SEVERITY=CRITICAL,HIGH SCANNERS=vuln,secret PATHS=
  printf '%s\n' linux/arm64 linux/amd64 > scanned-platforms
  GITHUB_OUTPUT=pass bash evidence
  grep -Fx "scanned_ref=$IMAGE" pass
  grep -Fx "scanned_platforms=linux/amd64,linux/arm64" pass
  grep -Fx 'policy_passed=true' pass
  for input in COUNT=1 BLOCK=false SEVERITY=CRITICAL SCANNERS=secret IMAGE=org/app:v1 PATHS=app; do
    : > fail
    GITHUB_OUTPUT=fail env "$input" bash evidence
    case "$input" in
      BLOCK=*) grep -Fx policy_reason=advisory fail ;;
      SEVERITY=*) grep -Fx policy_reason=severity fail ;;
      SCANNERS=*) grep -Fx policy_reason=scanners fail ;;
    esac
    [ "$(tail -1 fail)" = policy_passed=false ]
  done
}

@test "an ARM-only HIGH license survives merging and blocks the release" {
  echo '{"Results":[{"Target":"app","Class":"license","Licenses":[]}]}' > amd.json
  echo '{"Results":[{"Target":"app","Class":"license","Licenses":[{"Name":"GPL-2.0","PkgName":"app","Severity":"HIGH"}]}]}' > arm.json
  python3 "$ROOT/scripts/merge-trivy-json.py" trivy-image.json amd.json arm.json arm.json
  cp trivy-image.json trivy-fs.json
  for atom in fs image; do
    python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/trivy-$atom.yml" count > count
    GITHUB_OUTPUT=out bash count
  done
  [ "$(grep -c '^findings_count=1$' out)" -eq 2 ]
  bash "$ROOT/scripts/trivy-findings-report.sh" table trivy-image.json | grep -q 'HIGH | license | GPL-2.0'
}

@test "both default Trivy platforms are pinned and skipped policy modules become visible" {
  python3 - "$ROOT" <<'PY'
from pathlib import Path
import re,sys
s=(Path(sys.argv[1])/"actions/install-trivy/action.yml").read_text()
pin=re.search(r"TRIVY_VERSION: '([\d.]+)'",s)[1]
for arch in ("64bit","ARM64"):
    assert re.search(re.escape(pin+"/"+arch)+r"\) digest=[a-f0-9]{64} ;;",s)
PY
  echo 'WARN Module will be skipped file_path="private/path/enable_logging.rego" minimum_trivy_version="0.72.0"' > log
  GITHUB_STEP_SUMMARY=summary bash "$ROOT/scripts/trivy-module-warnings.sh" log log
  [ "$(cat summary)" = '- Trivy skipped enable_logging.rego (requires 0.72.0)' ]
}

@test "private filesystem summary identifies the scanned directory and actual SARIF artifact" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/trivy-fs.yml" summary > summary.sh
  export COUNT=1 REPORT=report.json FINDINGS_REPORT=/usr/bin/true SARIF_UPLOADED=false
  export SCAN_PATH=services/api ARTIFACT=trivy-fs-sarif-api GITHUB_STEP_SUMMARY=summary
  echo '{"Results":[]}' > "$REPORT"
  bash -e summary.sh
  grep -F 'services/api' summary
  grep -F 'trivy-fs-sarif-api' summary
  ! grep -F 'open Trivy alerts' summary
}
