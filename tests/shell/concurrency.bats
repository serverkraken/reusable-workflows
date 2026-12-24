#!/usr/bin/env bats

setup() {
  cd "$BATS_TEST_DIRNAME/../.." || return 1
}

@test "Concurrency keeps package prefixes independent and resolves defaults" {
  grep -F 'group: package-${{ inputs.image_prefix || github.repository }}-${{ inputs.tag || github.ref_name }}' .github/workflows/package.yml
  [ "$(grep -Fc 'tag: v0.0.${{ github.run_id }}' .github/workflows/integration.yml)" -eq 2 ]
  for mode in key keyless; do
    cp "tests/fixtures/arena-package/package.$mode.yaml" "$BATS_TEST_TMPDIR/package.$mode.yaml"
    MANIFEST="$BATS_TEST_TMPDIR/package.$mode.yaml" GITHUB_RUN_ID=12345 TAG=v0.0.12345 bash tests/fixtures/arena-package/set-version.sh
    [[ "$(cat "$BATS_TEST_TMPDIR/package.$mode.yaml")" == *'version: "0.0.12345"'* ]]
  done

}

@test "Cleanup targets effective package and has no shared versions file" {
  grep -F 'inputs.package_name || github.event.repository.name' .github/workflows/cleanup-images.yml
  ! grep -F '/tmp/pkg-versions.json' .github/workflows/cleanup-images.yml
}

@test "Helm uses separate dry-run and publish groups" {
  group=$(grep -A2 '^  group:' .github/workflows/helm-publish.yml)
  [[ "$group" == *inputs.dry_run* && "$group" == *inputs.image_pins* && "$group" == *inputs.oci_registry* ]]
  grep -F 'cancel-in-progress: false' .github/workflows/helm-publish.yml
}

@test "Reports for one path with distinct slugs have independent groups" {
  for atom in lint-shell secret-scan kube-lint trivy-fs test-bats; do
    grep '^  group:.*inputs.report_slug' ".github/workflows/$atom.yml" || return 1
  done
}

@test "Validate rejects failed, skipped, cancelled and absent checks" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/validate.yml require-all > "$BATS_TEST_TMPDIR/body"
  for state in failure skipped cancelled success; do
    RESULTS="{\"first\":{\"result\":\"success\"},\"next\":{\"result\":\"$state\"}}" run bash "$BATS_TEST_TMPDIR/body"
    if [[ "$state" == success ]]; then [ "$status" -eq 0 ]; else [ "$status" -ne 0 ]; fi
  done
  RESULTS='{}' run bash "$BATS_TEST_TMPDIR/body"
  [ "$status" -ne 0 ]
}

@test "Nightly rejects unrelated errors in negative Helm fixtures" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/failure-paths-nightly.yml assert-image-pins > "$BATS_TEST_TMPDIR/body"
  cat > "$BATS_TEST_TMPDIR/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *jobs/11/logs*) [[ "$*" == *--allow-escape-sequences* ]] || exit 1; echo "$LINT_RESULT" ;;
  *jobs/12/logs*) echo "image pin for ghcr.io/serverkraken/selftest-missing matches nothing" ;;
  *) printf 'test-helm-publish-unpinned / publish\t11\ntest-helm-publish-pin-no-match / publish\t12\n' ;;
esac
STUB
  printf '#!/usr/bin/env bash\nexit 0\n' > "$BATS_TEST_TMPDIR/sleep"
  chmod +x "$BATS_TEST_TMPDIR/"{sleep,gh}
  export PATH="$BATS_TEST_TMPDIR:$PATH" GITHUB_RUN_ID=1 GITHUB_RUN_ATTEMPT=1 GITHUB_REPOSITORY=o/r UNPINNED=failure NO_MATCH=failure
  LINT_RESULT="api.image: Must not validate the schema (not)" run bash "$BATS_TEST_TMPDIR/body"
  [ "$status" -eq 0 ]
  LINT_RESULT="error downloading chart" run bash "$BATS_TEST_TMPDIR/body"
  [ "$status" -ne 0 ]
  UNPINNED=cancelled run bash "$BATS_TEST_TMPDIR/body"
  [ "$status" -ne 0 ]
}

@test "A newer PR revision supersedes only that PR in the same workflow" {
  for workflow in validate self-ci integration; do
    file=".github/workflows/$workflow.yml"
    body="$(cat "$file")"
    [[ "$body" == *"group: $workflow-"'${{ github.event_name }}-${{ github.event.pull_request.number || github.run_id }}'* ]]
    [[ "$body" == *"cancel-in-progress: \${{ github.event_name == 'pull_request' }}"* ]]
  done
  for workflow in catalog-release semantic-release release cleanup-images tofu-apply tofu-plan-apply; do
    [[ "$(cat ".github/workflows/$workflow.yml")" == *'cancel-in-progress: false'* ]]
  done
}

@test "generated CI cancels only the same PR and requires every rendered job" {
  python3 - <<'PY'
from pathlib import Path
import json, os, subprocess
files = list(Path("tests/shell/golden/ci").glob("*.yml"))
files.extend(Path("tests/fixtures/onboard").glob("*/expected/.github/workflows/ci.yml"))
assert len(files) > 10
for f in files:
    data = json.loads(subprocess.check_output(["yq", "-o=json", ".", f]))
    assert data["on"]["push"]["branches"] and "pull_request" in data["on"], f
    assert data["concurrency"] == {
        "group": "sk-ci-${{ github.event_name }}-${{ github.event.pull_request.number || github.run_id }}",
        "cancel-in-progress": "${{ github.event_name == 'pull_request' }}",
    }, f
    jobs = data["jobs"]
    summary = jobs.pop("summary")
    assert set(summary["needs"]) == set(jobs) and len(summary["needs"]) == len(jobs), f
    assert summary["name"] == "ci / summary" and summary["if"] == "always()"
for result in ("success", "failure", "cancelled", "skipped"):
    needs = {key: {"result": "success"} for key in jobs}
    needs["secscan"]["result"] = result
    proc = subprocess.run(["bash","-c",summary["steps"][-1]["run"]],
                          env=dict(os.environ,RESULTS=json.dumps(needs)))
    assert (proc.returncode == 0) == (result == "success")
PY
}

@test "independent cleanup targets and implicit package defaults have stable lock keys" {
  python3 - <<'PY'
import json, re, subprocess
def key(name,**inputs):
    cfg = json.loads(subprocess.check_output(["yq","-o=json",".concurrency",f".github/workflows/{name}.yml"]))
    assert cfg["cancel-in-progress"] is False
    values = {"github.repository":"org/app", "github.event.repository.name":"app", "github.ref_name":"v1"}
    values.update({"inputs."+k:v for k,v in inputs.items()})
    def expand(m):
        return next(values[x] for x in m[1].strip().split(" || ") if values.get(x))
    return re.sub(r"\$\{\{([^}]+)}}",expand,cfg["group"]).lower()
assert len({key("cleanup-images",package_name=f"app/{n}") for n in range(9)})==9
assert len({key("cleanup-images",package_name=n) for n in ["","app","App"]})==1
assert key("package")==key("package",image_prefix="org/app", tag="v1")
assert key("package")!=key("package",image_prefix="org/worker")
assert len({key("package",tag=f"v0.0.{i}") for i in [31,32,33]})==3
PY
}
