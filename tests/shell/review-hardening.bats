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

@test "platform evidence rejects missing, swapped and duplicate SPDX receipts before the merge" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/docker-build.yml" sbom > check
  export EXPECTED=linux/amd64,linux/arm64 GITHUB_STEP_SUMMARY=summary ARTIFACT=app SBOM=true
  a="evidence/amd64/$(printf '%064d' 1)"
  b="evidence/arm64/$(printf '%064d' 2)"
  mkdir -p evidence/{amd64,arm64}
  printf 'linux/amd64 sha256:%064d 11\n' 1 > "$a"
  run bash check
  [ "$status" -ne 0 ]
  rmdir digests
  EXPECTED=linux/amd64 bash check
  for record in 'linux/amd64 sha256:%064d 12' 'linux/arm64 sha256:%064d 11' 'linux/arm64 sha256:%064d' 'linux/arm64 bogus 12'; do
    rm -rf digests
    printf "$record\n" 2 > "$b"
    run bash check
    [ "$status" -ne 0 ]
  done
  rm -rf digests
  printf 'linux/arm64 sha256:%064d 12\n' 2 > "$b"
  bash check
  grep 'Platform coverage' summary
  grep 'sbom-spdx-arm64-app.*artifact 12' sbom-map
  [ -f "digests/${a##*/}" ] && [ -f "digests/${b##*/}" ]
  rm -rf digests
  echo 'linux/amd64  ' > "$a"
  echo 'linux/arm64  ' > "$b"
  SBOM=false bash check
  [ ! -s sbom-map ]
}

@test "staged builds require platform digests even when SBOM is disabled" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/docker-build.yml" sbom > check
  export SBOM=false DEFER=true EXPECTED=linux/arm64 GITHUB_STEP_SUMMARY=summary
  mkdir -p evidence/arm64
  receipt="evidence/arm64/$(printf '%064d' 1)"
  echo 'linux/arm64  ' > "$receipt"
  run bash check
  [ "$status" -ne 0 ]
  rmdir digests
  printf 'linux/arm64 sha256:%064d \n' 1 > "$receipt"
  bash check
  jq -e '.platform=="linux/arm64" and (.digest|startswith("sha256:"))' runtime.jsonl
  [ ! -s sbom-map ]
}

@test "index verification matches platform, child and attestation links before staging" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/docker-build.yml" verify-index > check
  export IMG=ghcr.io/test/app DIGEST="sha256:$(printf '%064d' 1)"
  export EXPECTED=linux/amd64,linux/arm64 GITHUB_STEP_SUMMARY=summary GITHUB_OUTPUT=out PATH="$PWD:$PATH"
  cat > docker <<'SH'
#!/usr/bin/env bash
[[ "$*" == "buildx imagetools inspect --raw $IMG@$DIGEST" ]] || exit 96
cat response
SH
  chmod +x docker
  jq -nc --arg d "$DIGEST" '{platform:"linux/amd64",digest:$d},{platform:"linux/arm64",digest:("sha256:"+("b"*64))}' > runtime.jsonl
  jq -ns --slurpfile e runtime.jsonl '{schemaVersion:2,manifests:[
    {platform:{os:"linux",architecture:"arm64",variant:"v8"},digest:$e[1].digest},
    {platform:{os:"unknown",architecture:"unknown"},annotations:{
      "vnd.docker.reference.type":"attestation-manifest","vnd.docker.reference.digest":$e[0].digest}},
    {platform:{os:"linux",architecture:"amd64"},digest:$e[0].digest}]}' > index
  cp index response
  bash check
  for change in 'del(.manifests[2])' '.manifests += [.manifests[0]]' \
               '.manifests[2].digest=.manifests[0].digest' '.manifests[0].platform.variant="v7"' \
               'del(.manifests[1].annotations)' '.manifests[1].annotations["vnd.docker.reference.digest"]="unrelated"' \
               '.manifests[0].platform.os="windows"' '.manifests[0].platform.architecture="s390x"' \
               'empty' '.,.'; do
    jq "$change" index > response
    run bash check
    [ "$status" -ne 0 ]
  done
  echo '{"schemaVersion":2,"config":{"digest":"sha256:ab"}}' > response
  run bash check
  [ "$status" -ne 0 ]
  head -n 1 runtime.jsonl > single
  mv single runtime.jsonl
  EXPECTED=linux/amd64 bash check
  run env EXPECTED=linux/amd64 DIGEST="sha256:$(printf '%064d' 4)" bash check
  [ "$status" -ne 0 ]
}

@test "signed provenance identifies the merged digest set without serializing build arguments" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/docker-build.yml" provenance > attest
  printf '%s\n' '#!/bin/sh' 'echo "$*" >> called' > cosign
  chmod +x cosign
  export PATH="$PWD:$PATH" IMG=ghcr.io/test/app DIGEST="sha256:$(printf '%064d' 1)"
  export REPO=test/app REF='refs/tags/x"y' TAG=v1.0.1 SHA="$(printf '%040d' 2)"
  export WORKFLOW_SHA="$(printf '%040d' 3)" CATALOG_SHA="$(printf '%040d' 4)"
  export GITHUB_RUN_ID=1234 MERGE_ATTEMPT=2 GITHUB_RUN_ATTEMPT=3 STARTED=2026-12-27T18:00:00Z
  export DOCKERFILE='app dir/Dockerfile' CONTEXT='a"b' BUILD_ARGS='key=private-value' GH_TOKEN=private-value
  export PLATFORMS=linux/arm64 DEFER=true SBOM=false
  export RUNTIME
  RUNTIME=$(jq -nc --arg d "$DIGEST" '[{platform:"linux/arm64",digest:$d}]')
  bash attest
  jq -e '.invocation.parameters.context == "a\"b" and .invocation.configSource.digest.sha1==env.SHA and
    .metadata.completeness.parameters==false and .metadata.buildStartedOn==env.STARTED and
    (.invocation.environment | .mergeAttempt==2 and .signingAttempt==3 and
      .workflowSha==env.WORKFLOW_SHA and .catalogSha==env.CATALOG_SHA and
      .runtimeManifests[0].digest==env.DIGEST)' predicate.json
  ! grep -q 'private-value' predicate.json
  grep -F "$IMG@$DIGEST" called
  for invalid in 'RUNTIME=[]' 'RUNTIME=' 'CATALOG_SHA=main' 'MERGE_ATTEMPT=0'; do
    run env "$invalid" bash attest
    [ "$status" -ne 0 ]
  done
  [ "$(wc -l < called)" -eq 1 ]
}

@test "verified SLSA accepts omitted false fields but rejects claims of completeness and unrelated runs" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/integration.yml" match-provenance > check
  export GITHUB_REPOSITORY=test/app GITHUB_RUN_ID=123 EXPECTED_SHA="$(printf '%040d' 1)" DIGEST="sha256:$(printf '%064d' 2)"
  jq -n '{
    subject:[{digest:{sha256:(env.DIGEST|ltrimstr("sha256:"))}}],
    predicate:{metadata:{buildInvocationId:"test/app/actions/runs/123",completeness:{}},
      invocation:{configSource:{digest:{sha1:env.EXPECTED_SHA}},parameters:{dockerfile:"tests/fixtures/minimal-go/Dockerfile"},
        environment:{workflowSha:env.EXPECTED_SHA,catalogSha:env.EXPECTED_SHA,mergeAttempt:1,signingAttempt:2,
          runtimeManifests:[{platform:"linux/amd64",digest:env.DIGEST},{platform:"linux/arm64",digest:("sha256:"+("a"*64))}]}}}
  }' > statement
  for edit in '.' '.predicate.metadata.completeness={parameters:false,environment:false,materials:false}'; do
    jq "($edit) | {payload:(tojson|@base64)}" statement > att.json
    bash check
  done
  for edit in '.predicate.metadata.completeness.parameters=true' '.predicate.metadata.completeness.materials=true' \
              '.predicate.metadata.completeness=null' '.predicate.metadata.buildInvocationId="other"' \
              '.subject[0].digest.sha256="other"' '.predicate.invocation.environment.runtimeManifests|=[]'; do
    jq "($edit) | {payload:(tojson|@base64)}" statement > att.json
    run bash check
    [ "$status" -ne 0 ]
  done
}

@test "SPDX must describe the exact image digest and platform, upload failure withholds the index" {
  for step in spdx evidence; do
    python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/docker-build.yml" "$step" > "$step"
  done
  export IMG=ghcr.io/test/repo ARCH=amd64 CHILD="sha256:$(printf '%064d' 1)"
  export INDEX="sha256:$(printf '%064d' 2)" PLATFORM=linux/amd64 SBOM=true RECEIPT=''
  jq -n --arg digest "$CHILD" --arg name "$IMG" '{
    spdxVersion:"SPDX-2.3",packages:[{name:$name,primaryPackagePurpose:"CONTAINER",versionInfo:$digest,
      externalRefs:[{referenceType:"purl",referenceLocator:"pkg:oci/test?arch=amd64"}]}]}' > sbom-amd64.spdx.json
  bash spdx
  cp sbom-amd64.spdx.json sbom-arm64.spdx.json
  for mismatch in ARCH=arm64 IMG=other CHILD="$INDEX"; do
    run env "$mismatch" bash spdx
    [ "$status" -ne 0 ]
  done
  run bash evidence
  [ "$status" -ne 0 ]
  [ ! -e digests ]
  RECEIPT=234 bash evidence
  grep -Fx "$PLATFORM $CHILD 234" "digests/${INDEX#sha256:}"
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
  FAILURE_JOB=321 run bash gate
  [ "$status" -ne 0 ]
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
pathlib.Path(".catalog").symlink_to(pathlib.Path(sys.argv[1]).resolve().parents[2], target_is_directory=True)
stub = pathlib.Path("trivy")
stub.write_text('#!/bin/sh\nprintf "%s\\n" "$@" > arguments\necho "scan $SCAN_STATUS" >&2\nexit "$SCAN_STATUS"\n')
stub.chmod(0o755)
for limit, status in (("19", 0), ("60", 1), ("25", 2), ("23", 124)):
    env = dict(os.environ, PATH=f"{os.getcwd()}:{os.environ['PATH']}",
               RUNNER_TEMP=os.getcwd(), GITHUB_OUTPUT="timing", TIMEOUT_MINUTES=limit, SCAN_STATUS=str(status))
    # Match the runner's default shell. The step must enable pipefail itself.
    result = subprocess.run(["bash", "-e", "-c", step["run"]], env=env, capture_output=True)
    key, value = pathlib.Path("timing").read_text().splitlines()[-1].split("=")
    assert key == "seconds" and value.isdigit()
    assert result.stderr == pathlib.Path("trivy-image.log").read_bytes() == f"scan {status}\n".encode()
    args = pathlib.Path("arguments").read_text().splitlines()
    assert args[:1] == ["image"] and args[-2:] == ["--input", os.getcwd() + "/check.tar"]
    for flag, value in (("--timeout", limit + "m"), ("--exit-code", "1"),
                        ("--scanners", "vuln,secret,misconfig"), ("--severity", "HIGH,CRITICAL")):
        assert args.count(flag) == 1 and args[args.index(flag) + 1] == value
    assert result.returncode == status, (status, result.returncode)
PY
}

@test "cancelled image runs release the PR group and drafts skip the checkout" {
  python3 - "$ROOT/.github/workflows/image-check.yml" <<'PY'
import sys, yaml
with open(sys.argv[1]) as source:
    jobs = yaml.safe_load(source)["jobs"]
assert "github.event_name != 'pull_request' || !github.event.pull_request.draft" in jobs["select"]["if"]
assert "!github.event.pull_request.draft" in jobs["verify"]["if"]
assert jobs["verify"]["needs"] == "select"
assert jobs["verify"]["strategy"]["fail-fast"] == "${{ github.event_name == 'pull_request' }}"
assert "failure_job" in jobs["verify"]["outputs"]
assert "!needs.verify.outputs.failure_job" in jobs["summary"]["name"]
gate = jobs["summary"]
assert set(gate["needs"]) == {"select", "verify"}
assert gate["if"] == "!cancelled()"
assert "contains(needs.*.result, 'cancelled') && 'cancelled'" in gate["name"]
assert "draft' ||" in gate["name"] and gate["name"].endswith("'required' }}")
actions = [s for s in gate["steps"] if "uses" in s]
assert len(actions) == 1 and actions[0]["uses"].startswith("actions/download-artifact@")
assert "needs.verify.result != 'skipped'" in actions[0]["if"]
assert "!cancelled()" in actions[0]["if"] and actions[0]["continue-on-error"]
upload, = [s for s in jobs["verify"]["steps"] if s.get("uses","").startswith("actions/upload-artifact@")]
assert upload["with"]["path"] == "${{ runner.temp }}/platform.json" and upload["with"]["retention-days"] == 1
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
  COMPONENT=api TAG=api-v1.0.0 bash verify
  COMPONENT=api TAG=worker-v1.0.0 run bash verify
  [ "$status" -ne 0 ]
  for invalid in TAG=main TAG=api-v1.0.0 REF=other EXPECTED=other CONCLUSION=cancelled CONCLUSION=failure; do
    run env "$invalid" bash verify
    [ "$status" -ne 0 ]
  done
}

@test "single-image fast path uses the normal validated build spec and mandatory gate" {
  export IMAGES='[{"name":"web","arguments":["VERSION"],"dockerfile":"web/Dockerfile","platforms":"linux/arm64"}]'
  export DIRECT_PLATFORM=linux/arm64 GITHUB_OUTPUT=out
  python3 "$ROOT/scripts/select-images.py"
  sed 's/^spec=//' out | jq -e '.platform=="linux/arm64" and .file=="web/Dockerfile" and .args=="VERSION=v0.0.0"'
  run env DIRECT_PLATFORM=linux/amd64 python3 "$ROOT/scripts/select-images.py"
  [ "$status" -ne 0 ]
  run env IMAGES='[{"name":"api"},{"name":"worker"}]' python3 "$ROOT/scripts/select-images.py"
  [ "$status" -ne 0 ]
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/image-check.yml" gate > gate
  export DIRECT="$IMAGES" IMAGES='' DRAFT=false SELECT=skipped VERIFY=success
  bash gate
  run env VERIFY=skipped bash gate
  [ "$status" -ne 0 ]
}

@test "public checks require neither App credentials nor write access for forks" {
  python3 - "$ROOT" <<'PY'
import sys,pathlib,yaml
for atom in ['lint-python','test-python','trivy-fs']:
    src=(pathlib.Path(sys.argv[1])/f'.github/workflows/{atom}.yml').read_text()
    doc=yaml.load(src,Loader=yaml.BaseLoader)
    assert all(v["required"]=="false" for v in doc["on"]["workflow_call"]["secrets"].values())
    assert 'secrets.' not in src and 'create-github-app-token' not in src
    for job in doc["jobs"].values():
        assert all(t in job["runs-on"] for t in ("head.repo.full_name != github.repository", "dependabot[bot]", "ubuntu-24.04"))
        checkouts=[s for s in job["steps"] if s.get("uses","").startswith("actions/checkout@")]
        assert len(checkouts)==2 and all(s["with"]["persist-credentials"]=="false" for s in checkouts)
        for step in job['steps']:
            if 'upload-sarif@' in step.get('uses',''):
                assert "dependabot[bot]" in step["if"] and "head.repo.full_name" in step["if"]
PY
}

@test "incompatible release scan thresholds stop before publication" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/semantic-release.yml" policy > check
  SEVERITY=CRITICAL,HIGH bash check
  SEVERITY='' bash check
  for v in HIGH CRITICAL invalid NOTHIGH,CRITICAL; do
    run env SEVERITY="$v" bash check
    [ "$status" -ne 0 ]
  done
}

@test "drift checks distinguish missing packages, preview-only cleanup and old SHA pins" {
  python3 - "$ROOT" <<'PY'
from pathlib import Path
import runpy,sys
mod=runpy.run_path(str(Path(sys.argv[1])/'scripts/adopter-coverage.py'))
def job(name, **args):
    return dict(uses=mod['PREFIX']+name+'.yml@'+'a'*40, **{'with': args})
jobs={'b':job('docker-build', image_name='org/api'), 'c':job('docker-build',image_name='org/admin'),
      'clean':job('cleanup-images',package_name='admin',dry_run=True)}
out=mod['coverage']([dict(jobs=jobs)],'org/foo',lambda ref:{'docker-build.yml'})
assert out==dict(missing=['api'],preview=['admin'],outdated=['docker-build'])
PY
}

@test "only replaceable PR previews cancel, with serialized moving aliases and isolated selftests" {
  python3 - "$ROOT" <<'PY'
from pathlib import Path
import sys,yaml
def load(name):
    return yaml.safe_load((Path(sys.argv[1])/f'.github/workflows/{name}.yml').read_text())
build=load("docker-build")
rules=build['concurrency']
assert "inputs.prerelease && github.event_name == 'pull_request'" in rules['cancel-in-progress']
assert "inputs.prerelease && !inputs.tag && github.event_name != 'pull_request'" in rules['group']
assert "github.run_id" in rules['group']
locks=[build['jobs'][job]['concurrency'] for job in ['merge','sign']]
assert locks[0]==locks[1] and "needs.version.outputs.moving_tag" in locks[0]['group']
jobs=load('integration')['jobs']
for atom, prefix in [('version-badges','badges'),('chart-image-bump','bump')]:
    job=jobs['test-'+atom+'-commit']
    assert set(job['needs'])=={'scope','prepare-push-selftest'}
    assert job['with']['ref']=='ci/selftest-'+prefix+'-${{ github.run_id }}'
    lock=load(atom)['concurrency']
    assert "github.repository == 'serverkraken/reusable-workflows'" in lock['group']
    assert "inputs.ref == format('ci/selftest-"+prefix+"-{0}', github.run_id)" in lock['group']
    assert lock['group'].endswith("|| format('repo-push-{0}', github.repository) }}")
PY
}

@test "static promotion validation rejects an omitted direct dependency or component" {
  python3 - "$ROOT" <<'PY'
import sys,runpy,json,copy
verify=runpy.run_path(sys.argv[1]+"/tests/conventions/check-scan-covers-build.py")["verify_promotions"]
builds={k:{"with":{"defer_publication":True}} for k in ["docker-build-one","docker-build-two"]}
jobs={**builds, "promote":{"uses":"./docker-promote.yml","needs":[*builds, "scan-one","scan-two"],
                           "with":{"components":json.dumps({k:"." for k in builds})}}}
for b in builds:
    jobs[b.replace("docker-build","scan")]={"uses":"./trivy-image.yml","with":{"image_ref":"${{ needs."+b+".outputs.image_ref }}"}}
verify(jobs,builds)
for error in ("mapping","dependency"):
    changed=copy.deepcopy(jobs)
    if error=="mapping": changed["promote"]["with"]["components"]='{"docker-build-one":"."}'
    else: changed["promote"]["needs"].remove("scan-two")
    try: verify(changed,builds)
    except ValueError: pass
    else: raise AssertionError(error)
PY
}

@test "the image decision links a failed leg even when its siblings were cancelled" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/image-check.yml" decision > decision
  export HEAD=abc SOURCE=def DRAFT=false SELECT=success VERIFY=cancelled FAILURE_JOB=123 DECISION=failure
  export GITHUB_SERVER_URL=https://example.com GITHUB_REPOSITORY=org/repo GITHUB_RUN_ID=99 GITHUB_STEP_SUMMARY=summary
  bash decision
  grep -F 'Blocked' summary
  grep -F '/actions/runs/99/job/123' summary
  grep -F 'Revision abc · tested commit def' summary
  DRAFT=true GITHUB_STEP_SUMMARY=draft bash decision
  grep -F 'full verification pending' draft
  ! grep -F 'Passed' draft
}

@test "image decisions list selected and skipped targets without echoing build arguments" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/image-check.yml" decision > decision
  export HEAD=abc SOURCE=def DRAFT=false SELECT=success VERIFY=success FAILURE_JOB= DECISION=success
  export GITHUB_SERVER_URL=https://example.com GITHUB_REPOSITORY=org/repo GITHUB_RUN_ID=99 GITHUB_STEP_SUMMARY=summary
  export REQUESTED='[{"name":"web","platforms":"linux/arm64","build_args":"HIDDEN=yes"},{"name":"api"}]'
  export REASONS='{"web":"build: changed input","api":"skip: only other inputs changed"}'
  bash decision
  grep -Fx -- "- web · linux/arm64 · build: changed input" summary
  grep -Fx -- "- api · linux/amd64,linux/arm64 · skip: only other inputs changed" summary
  ! grep -F HIDDEN summary
  SELECT=skipped REQUESTED='[{"name":"web"}]' GITHUB_STEP_SUMMARY=direct bash decision
  grep -F "build: single image" direct
  DRAFT=true SELECT=skipped GITHUB_STEP_SUMMARY=draft bash decision
  [ "$(grep -c 'skip: draft' draft)" = 2 ]
  REQUESTED='[{"name":"bad\n# fake"},{"name":"web","platforms":"linux/amd64\n# fake"}]' GITHUB_STEP_SUMMARY=invalid bash decision
  ! grep -F fake invalid
}

@test "platform summary reports measured durations and only a valid digest for a built archive" {
  python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/image-check.yml" platform_report > report
  export NAME=web PLATFORM=linux/arm64 HEAD=abc SOURCE=def BUILD=success SCAN=failure
  export BUILD_TIME=13 SCAN_TIME=0 GITHUB_STEP_SUMMARY=summary
  touch check.tar
  digest="sha256:$(printf 'a%.0s' {1..64})"
  jq -n --arg digest "$digest" '{"containerimage.digest":$digest}' > local-build.json
  bash report
  grep -F "$digest" summary
  grep -F "check.tar" summary
  grep -F "success · 13s" summary
  grep -F "failure · 0s" summary
  echo '{"containerimage.digest":"untrusted"}' > local-build.json
  GITHUB_STEP_SUMMARY=invalid bash report
  ! grep -F "untrusted" invalid
  BUILD=failure SCAN=skipped SCAN_TIME= GITHUB_STEP_SUMMARY=failed bash report
  ! grep -F 'check.tar' failed
  grep -F '| Trivy | skipped |' failed
}

@test "decision merges measured platform reports and excludes other attempts, sources and injected content" {
  for step in platform_report decision; do
    python3 "$ROOT/tests/shell/lib/extract-run-body.py" "$ROOT/.github/workflows/image-check.yml" "$step" > "$step"
  done
  export NAME=web PLATFORM=linux/arm64 HEAD=abc SOURCE=def BUILD=success SCAN=failure
  export BUILD_TIME=13 SCAN_TIME=0 GITHUB_STEP_SUMMARY=summary CHECK_ID=42
  export GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=org/repo GITHUB_RUN_ID=123
  export ATTEMPT=2 DRAFT=false SELECT=skipped VERIFY=failure FAILURE_JOB=42 DECISION=failure REQUESTED='[{"name":"web"}]'
  mkdir -p image-reports/image-report-{1-10,2-42,2-99,2-33}
  touch check.tar
  jq -n '{"containerimage.digest":("sha256:"+("a"*64))}' > local-build.json
  bash platform_report
  cp platform.json image-reports/image-report-2-42/
  jq '.job="10"' platform.json > image-reports/image-report-1-10/platform.json
  jq '.job="99"|.source="other"' platform.json > image-reports/image-report-2-99/platform.json
  jq '.job="33"|.bt="bad\n# fake"' platform.json > image-reports/image-report-2-33/platform.json
  GITHUB_STEP_SUMMARY=combined bash decision
  grep -F 'web | linux/arm64 | success · 13s | failure · 0s | sha256:aaa' combined
  grep -F 'image-report-2-42](https://github.com/org/repo/actions/runs/123/job/42)' combined
  ! grep -Eq 'fake|image-report-1-10|image-report-2-99|image-report-2-33' combined
}

@test "release materials bind BuildKit bases, platform index and SPDX without copying untrusted metadata" {
  export GITHUB_RUN_ID=123 GITHUB_RUN_ATTEMPT=1 RECEIPT=77
  export SOURCE="$(printf '%040d' 1)" INDEX="sha256:$(printf '%064d' 2)"
  export PUBLIC_ARGS="GIT_SHA=$SOURCE" SBOM_CHECKSUM="$(printf '%064d' 3)"
  export BUILD_METADATA
  BUILD_METADATA=$(jq -nc '{"containerimage.digest":env.INDEX,"buildx.build.provenance":{
    materials:[{uri:"pkg:docker/demo@private",digest:{sha256:("a"*64)}}]},"extra":"private"}')
  for schema in v02 v1; do
    if [[ "$schema" == v1 ]]; then
      BUILD_METADATA=$(jq -c '.["buildx.build.provenance"] |= {buildDefinition:{resolvedDependencies:.materials}}' <<< "$BUILD_METADATA")
    fi
    python3 "$ROOT/scripts/release-materials.py" > receipt
    jq -e '.arguments.GIT_SHA==env.SOURCE and .spdx.id=="77" and .spdx.sha256==env.SBOM_CHECKSUM and
      .bases==[("sha256:"+("a"*64))]' receipt
    ! grep -q private receipt
  done
  for mismatch in 'PUBLIC_ARGS=TOKEN=private' PUBLIC_ARGS=GIT_SHA=wrong 'BUILD_METADATA={}' SBOM_CHECKSUM='' INDEX=other; do
    run env "$mismatch" python3 "$ROOT/scripts/release-materials.py"
    [ "$status" -ne 0 ]
    [[ "$output" != *private* ]]
  done
}
