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

@test "release dry runs stay clear of writers without splitting the real ref queue" {
  python3 - <<'PY'
from pathlib import Path
import yaml
for atom in ["semantic-release","release"]:
    spec = yaml.safe_load(Path(".github/workflows", atom + ".yml").read_text())
    lock = spec["concurrency"]
    # Preserve the writers' existing group during upgrades from the previous v5.
    expected = atom + "-${{ inputs.dry_run && format('dry-run-{0}', github.run_id) || github.ref }}"
    assert lock == {"group":expected,"cancel-in-progress":False,"queue":"max"}, lock
    if atom == "release":
        assert spec["jobs"]["semantic-release"]["with"]["dry_run"] == "${{ inputs.dry_run }}"
    else:
        steps = spec["jobs"]["release"]["steps"]
        release, = [s for s in steps if s.get("id") == "release"]
        for flag in ["skip-github-release","skip-github-pull-request"]:
            assert release["with"][flag].startswith("${{ inputs.dry_run ||")
        floating, = [s for s in steps if s.get("id") == "float"]
        assert "inputs.dry_run == false" in floating["if"]
PY
}

@test "Reports for one path with distinct slugs have independent groups" {
  for atom in lint-shell secret-scan kube-lint trivy-fs test-bats; do
    [[ "$(yq -r '.concurrency.group' ".github/workflows/$atom.yml")" == *'inputs.report_slug'* ]] || return 1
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

@test "read-only atoms isolate two PRs and never drop any of three independent main runs" {
  python3 - <<'PY'
import json, subprocess
from pathlib import Path
atoms = ("build-flutter-android crowdsec-test e2e-kind helm-render kube-lint kube-validate "
         "lint-flutter lint-go lint-helm lint-python lint-rust lint-shell mise-run secret-scan "
         "test-bats test-flutter test-go test-python test-rust tofu-validate trivy-fs trivy-image")
for atom in atoms.split():
    file = Path(".github/workflows") / (atom + ".yml")
    policy = json.loads(subprocess.check_output(["yq", "-o=json", ".concurrency", file]))
    assert policy["cancel-in-progress"] == "${{ github.event_name == 'pull_request' }}", file
    group = policy["group"]
    assert "${{ github.workflow }}-${{ github.event_name }}-${{ github.event.pull_request.number || github.run_id }}" in group, file
    def key(pr, run, workflow="ci"):
        return (group.replace("${{ github.workflow }}", workflow)
                     .replace("${{ github.event_name }}", "pull_request" if pr else "push")
                     .replace("${{ github.event.pull_request.number || github.run_id }}", str(pr or run)))
    assert key(1, 21) == key(1, 22) == key(1, 23)
    assert len({key(1, 21), key(2, 22), key(1, 23, "e2e"), *(key(None, n) for n in (1, 2, 3))}) == 6
PY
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
    assert summary["name"] == "${{ contains(needs.*.result, 'cancelled') && 'ci / cancelled' || 'ci / summary' }}", f
    assert summary["if"] == "always() && !cancelled()", f
for result in ("success", "failure", "cancelled", "skipped"):
    needs = {key: {"result": "success"} for key in jobs}
    needs["secscan"]["result"] = result
    proc = subprocess.run(["bash","-c",summary["steps"][-1]["run"]],
                          env=dict(os.environ,RESULTS=json.dumps(needs)))
    assert (proc.returncode == 0) == (result == "success")
PY
}

@test "cancelled revisions cannot leave a required summary waiting behind superseded jobs" {
  for f in .github/workflows/{validate,self-ci,integration}.yml \
      tests/fixtures/onboard/flutter-app/expected/.github/workflows/ci-android.yml; do
    [ "$(yq -r '.jobs.summary.if' "$f")" = 'always() && !cancelled()' ]
    name=$(yq -r '.jobs.summary.name' "$f")
    [[ "$name" == *"contains(needs.*.result, 'cancelled')"*" / cancelled"*" / summary"* ]]
  done
  # The release fixture must still be removed on cancellation.
  release=$(yq -r '.jobs.test-release-flutter-android.if' .github/workflows/integration.yml)
  [ "$(yq -r '.jobs.cleanup-flutter-release.if' .github/workflows/integration.yml)" = "always() && $release" ]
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

@test "independent manifest roots do not collide and queued state readers are preserved" {
  [[ "$(yq -r '.concurrency.group' .github/workflows/kube-validate.yml)" == *'inputs.manifests_paths'* ]]
  plan=$(yq -r '.concurrency.group' .github/workflows/tofu-plan.yml)
  [[ "$plan" == tofu-observe-* && "$plan" == *'inputs.concurrency_key || inputs.working_directory'* ]]
  for atom in tofu-plan tofu-drift; do
    file=".github/workflows/$atom.yml"
    [ "$(yq -r '.concurrency.group' "$file")" = "$plan" ]
    [ "$(yq -r '.concurrency.queue' "$file")" = max ]
    [ "$(yq -r '.concurrency.cancel-in-progress' "$file")" = false ]
  done
}

@test "nightly summary only credits assertions that actually passed" {
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary" GITHUB_SERVER_URL=https://example.com
  export GITHUB_SHA=abc GITHUB_RUN_ID=123 GITHUB_REPOSITORY=o/r
  python3 tests/shell/lib/extract-run-body.py .github/workflows/failure-paths-nightly.yml assertions > "$BATS_TEST_TMPDIR/body"
  CHECKS='{"a":{"result":"success"},"b":{"result":"cancelled"},"c":{"result":"failure"}}' bash -e "$BATS_TEST_TMPDIR/body"
  grep -F '1/3 passed' "$GITHUB_STEP_SUMMARY"
  grep -F 'b · cancelled' "$GITHUB_STEP_SUMMARY"
  grep -F 'c · failure' "$GITHUB_STEP_SUMMARY"
  CHECKS='{}' run bash -e "$BATS_TEST_TMPDIR/body"
  [ "$status" -ne 0 ]
}

@test "badge summary never announces a failed push as successful" {
  export GITHUB_STEP_SUMMARY="$BATS_TEST_TMPDIR/summary" RENDER_OUTCOME=success CHANGED=true COMMIT=true
  python3 tests/shell/lib/extract-run-body.py .github/workflows/version-badges.yml summary > "$BATS_TEST_TMPDIR/body"
  PUSH_OUTCOME=failure bash -e "$BATS_TEST_TMPDIR/body"
  grep -F 'push failure' "$GITHUB_STEP_SUMMARY"
  ! grep -F 'updated and pushed' "$GITHUB_STEP_SUMMARY"
  PUSH_OUTCOME=success bash -e "$BATS_TEST_TMPDIR/body"
  grep -F 'updated and pushed' "$GITHUB_STEP_SUMMARY"
  grep -E 'Finished at [0-9-]+T[0-9:]+Z' "$GITHUB_STEP_SUMMARY"
}

@test "catalog parity keeps the checked-out release version across a changing live release" {
  file=.github/workflows/onboard.yml
  python3 tests/shell/lib/extract-run-body.py "$file" fixture-profile > "$BATS_TEST_TMPDIR/body"
  [[ "$(yq -r '.concurrency.group' "$file")" == *"inputs.dry_run"*"inputs.use_go_cli"* ]]
  [[ "$(yq -r '.jobs.onboard.concurrency.group' "$file")" == *"inputs.dry_run"*"inputs.use_go_cli"* ]]
  [[ "$(yq -r '.jobs.onboard.steps[] | select(.id == "fixture") | .if' "$file")" == "inputs.dry_run && github.workflow == 'integration' && matrix.target.target == github.repository" ]]
  cd "$BATS_TEST_TMPDIR"
  git init -q
  echo '{".":"5.10.1"}' > .release-please-manifest.json
  git add .release-please-manifest.json
  git -c user.name=test -c user.email=test@example.com commit -qm fixture
  export GITHUB_SHA GITHUB_OUTPUT=out GITHUB_STEP_SUMMARY=summary
  GITHUB_SHA=$(git rev-parse HEAD)
  for live in 5.10.0 5.10.1; do
    PROFILE="{\"current_version\":\"$live\",\"language\":\"go\"}" bash body
  done
  [ "$(sort -u out)" = 'profile={"current_version":"5.10.1","language":"go"}' ]
  [ "$(wc -l < out)" -eq 2 ]
  PROFILE='{}' run bash body
  [ "$status" -ne 0 ]
  GITHUB_SHA=wrong PROFILE='{"current_version":"5.10.0"}' run bash body
  [ "$status" -ne 0 ]
}
