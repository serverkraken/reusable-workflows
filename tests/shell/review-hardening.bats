#!/usr/bin/env bats

setup() {
  export ROOT="$BATS_TEST_DIRNAME/../.." RUNNER_TEMP="$BATS_TEST_TMPDIR"
  cd "$RUNNER_TEMP"
}

@test "bad downloads and damaged cache entries never reach the installer" {
  cp "$ROOT/scripts/verified-download.sh" .
  url=https://example.invalid/fixture
  sha=$(printf valid | sha256sum | cut -d' ' -f1)
  echo "$sha  $url" > tool-downloads.sha256
  cat > curl <<'SH'
#!/usr/bin/env bash
printf '%s' "$BODY" > "${!#}"
SH
  chmod +x curl
  export PATH="$PWD:$PATH" BODY=bad
  run bash verified-download.sh "$url" target
  [ "$status" -ne 0 ]
  [ ! -e target ]
  BODY=valid bash verified-download.sh "$url" target
  printf broken > "sk-downloads/$sha"
  run bash verified-download.sh "$url" next
  [ "$status" -ne 0 ]
  [ ! -e next ]
}

@test "platform evidence rejects a missing SBOM and records its parent index" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/docker-build.yml" sbom |
    sed 's@/tmp/digests/@digests/@g' > check
  mkdir digests
  export EXPECTED=linux/amd64,linux/arm64 GITHUB_OUTPUT=out GITHUB_STEP_SUMMARY=summary ARTIFACT=app INDEX=index
  printf 'linux/amd64 sha256:%064d\n' 1 > digests/a
  run bash check
  [ "$status" -ne 0 ]
  EXPECTED=linux/amd64 bash check
  printf 'linux/arm64 sha256:%064d\n' 2 > digests/b
  bash check
  grep 'SPDX coverage' summary
  grep 'sbom-spdx-arm64-app' sbom-map
}

@test "seed replay reproduces test order and exposes an order-dependent suite" {
  PYTHONPATH="$ROOT/scripts/pytest" python3 - <<'PY'
import os
from sk_order import pytest_collection_modifyitems

def order(seed):
    items = ['create', 'read']
    os.environ["SK_TEST_SEED"] = str(seed)
    pytest_collection_modifyitems(items)
    return items

def fixture(items):
    created = False
    for item in items:
        if item == 'create':
            created = True
        else:
            assert created

fixture(order(0))
assert order(1) == order(1) != order(0)
try:
    fixture(order(1))
except AssertionError:
    pass
else:
    raise AssertionError('order dependence was missed')
PY
}

@test "the second scan blocks a complete two-image release before the first write" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/docker-promote.yml" batch > batch.sh
  export IMAGES='[{"image_name":"org/a"},{"image_name":"org/b"}]' TAG=v1.0.0 PLATFORMS=linux/amd64,linux/arm64
  export GITHUB_STEP_SUMMARY=summary PATH="$PWD:$PATH"
  for name in a b; do
    mkdir -p "batch/$name"
    jq -n --arg name "$name" --arg tag "$TAG" --arg p "$PLATFORMS" \
      '{ref:("ghcr.io/"+$name+"@sha256:"+($name*64)),tag:$tag,source:("c"*40),platforms:$p}' |
      sed 's@ghcr.io/@ghcr.io/org/@' > "batch/$name/staged.json"
  done
  printf '%s\n' '#!/usr/bin/env bash' '[[ "$*" != *"linux/arm64"*"org/b@"* || -n "$PASS" ]]' > trivy
  chmod +x trivy
  run bash batch.sh
  [ "$status" -ne 0 ]
  [ ! -e promote.tsv ]
  PASS=1 bash batch.sh
  [ "$(wc -l < promote.tsv)" -eq 2 ]
  mv batch/b/staged.json absent
  run env PASS=1 bash batch.sh
  [ "$status" -ne 0 ]
}

@test "exclusive input selection includes renames and falls back on unknown changes" {
  python3 - "$ROOT" <<'PY'
import runpy, sys
m = runpy.run_path(sys.argv[1] + '/scripts/select-images.py')
images = [{"name": n, "paths": [n + "/"]} for n in ("app", "db")]
def names(paths, draft=False):
    selected = m["select"](images, paths, draft)
    jobs = m["matrix"](images, selected, True)
    assert all(j["labels"][0].startswith("ubuntu-") for j in jobs)
    return [j["name"] for j in jobs]
assert names(["app/Dockerfile"]) == ["app"]*2
assert names(["app/old", "db/new"]) == names(["Dockerfile"]) == names(None) == ["app"]*2 + ["db"]*2
assert names(None, True) == []
PY
}

@test "an incomplete or cancelled ready matrix never satisfies the image gate" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/image-check.yml" gate > gate
  export DRAFT=false SELECT=success IMAGES='["api"]' VERIFY=success
  bash gate
  for state in skipped cancelled failure; do
    run env VERIFY="$state" bash gate
    [ "$status" -ne 0 ]
  done
  DRAFT=true SELECT=skipped VERIFY=skipped IMAGES='' GITHUB_STEP_SUMMARY=summary bash gate
  grep -F 'ready_for_review' summary
  run env DRAFT=true VERIFY=skipped IMAGES='[]' GITHUB_STEP_SUMMARY=summary bash gate
  [ "$status" -ne 0 ]
  run env SELECT=skipped IMAGES='' VERIFY=skipped bash gate
  [ "$status" -ne 0 ]
  run env IMAGES='[]' VERIFY=skipped bash gate
  [ "$status" -ne 0 ]
}

@test "local Trivy scans use the platform timeout and propagate scanner failures" {
  python3 - "$ROOT/.github/workflows/image-check.yml" <<'PY'
import os, pathlib, subprocess, sys, yaml

job = yaml.safe_load(pathlib.Path(sys.argv[1]).read_text())["jobs"]["verify"]
step, = [s for s in job["steps"] if s.get("id") == "scan"]
assert step["env"]["TIMEOUT_MINUTES"] == job["timeout-minutes"] == "${{ inputs.timeout_minutes }}"
stub = pathlib.Path("trivy")
stub.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > arguments\nexit "$SCAN_STATUS"\n')
stub.chmod(0o755)
for limit, status in (("19", 0), ("60", 1), ("23", 124)):
    env = dict(os.environ, PATH=f"{os.getcwd()}:{os.environ['PATH']}",
               TIMEOUT_MINUTES=limit, SCAN_STATUS=str(status))
    result = subprocess.run(["bash", "-eo", "pipefail", "-c", step["run"]], env=env)
    args = pathlib.Path("arguments").read_text().splitlines()
    assert args[:1] == ["image"]
    for flag, value in (("--timeout", limit + "m"), ("--exit-code", "1"),
                        ("--scanners", "vuln,secret,misconfig"), ("--severity", "HIGH,CRITICAL")):
        assert args.count(flag) == 1 and args[args.index(flag) + 1] == value
    assert result.returncode == status
PY
}

@test "cancelled image runs release the PR group and drafts skip the checkout" {
  python3 - "$ROOT/.github/workflows/image-check.yml" <<'PY'
import sys, yaml
with open(sys.argv[1]) as source:
    jobs = yaml.safe_load(source)["jobs"]
assert jobs["select"]["if"] == "github.event_name != 'pull_request' || !github.event.pull_request.draft"
assert jobs["verify"]["needs"] == "select"
gate = jobs["summary"]
assert set(gate["needs"]) == {"select", "verify"}
assert gate["if"] == "!cancelled()"
assert "contains(needs.*.result, 'cancelled') && 'cancelled'" in gate["name"]
assert "draft' ||" in gate["name"] and gate["name"].endswith("'required' }}")
assert all("uses" not in step for step in gate["steps"])
PY
}

@test "manual recovery requires a unique successful push for the exact release tag" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/verified-release-ref.yml" verify > verify
  export TAG=v1.0.0 GITHUB_REF=refs/heads/main BRANCH=main EXPECTED='' GITHUB_REPOSITORY=org/demo
  export GITHUB_OUTPUT=out SHA="$(printf 'a%.0s' {1..40})" PATH="$PWD:$PATH"
  cat > gh <<'SH'
#!/usr/bin/env bash
case "$2" in
  */commits/*|*/compare/*) echo "$SHA";;
  */actions/workflows/*)
    jq -n --arg ref "${REF:-$SHA}" --arg conclusion "${CONCLUSION:-success}" \
      '{total_count:1,workflow_runs:[{head_sha:$ref,status:"completed",conclusion:$conclusion,
        head_branch:"main",event:"push",path:".github/workflows/ci.yml",head_repository:{full_name:"org/demo"}}]}';;
  *) exit 99;;
esac
SH
  chmod +x gh
  bash verify
  grep -Fx "sha=$SHA" out
  for invalid in TAG=main REF=other EXPECTED=other CONCLUSION=cancelled CONCLUSION=failure; do
    run env "$invalid" bash verify
    [ "$status" -ne 0 ]
  done
}
