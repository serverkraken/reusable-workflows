#!/usr/bin/env bats

@test "image exclusions require the exact merge, complete matching push and every platform" {
  python3 tests/shell/lib/image_scope.py "$BATS_TEST_TMPDIR"
}

@test "required image gate only accepts an empty set with a matching proof" {
  python3 tests/shell/lib/extract-run-body.py .github/workflows/image-check.yml gate > "$BATS_TEST_TMPDIR/gate"
  export GITHUB_OUTPUT="$BATS_TEST_TMPDIR/out"
  export DRAFT=false SELECT=success VERIFY=skipped IMAGES='[]' SCOPE_MODE=enforce FORCE_FULL=false
  export REQUESTED='[{"name":"a"}]' HEAD=h BASE=b GITHUB_SHA=m CATALOG_SHA=c GITHUB_EVENT_NAME=pull_request
  export PROOF='{"base":"b","head":"h","merge":"m","catalog":"c","schema":1,"run":3,"targets":["a"],"selected":[]}'
  bash "$BATS_TEST_TMPDIR/gate"
  for mismatch in SELECT=failure SCOPE_MODE=observe FORCE_FULL=true HEAD=old VERIFY=failure PROOF= GITHUB_EVENT_NAME=push; do
    run env "$mismatch" bash "$BATS_TEST_TMPDIR/gate"
    [ "$status" -ne 0 ]
  done
}

@test "catalog skips only independent named stacks and aggregate blocks unplanned omissions" {
  python3 - <<'PY'
import runpy,subprocess,json
mod=runpy.run_path("scripts/catalog-scope.py")
for wf in ("self-ci","integration"):
    skip = mod["independent"]
    for path in ("scripts/catalog-scope.py",".github/workflows/lint-flutter.yml","docs/adopter-templates/skeletons/ci.yml.tmpl","unknown"):
        assert not skip([path,"tests/fixtures/flutter-app/lib/main.dart"],wf)
    for stack,item in mod["STACKS"].items():
        for path in item["paths"]:
            selected = skip([path+"main" if path.endswith("/") else path],wf)
            assert stack not in selected and selected
    assert "flutter" in skip(["tests/fixtures/helm-only/Chart.yaml"],wf)
    jobs=json.loads(subprocess.check_output(["yq","-o=json",".jobs",f".github/workflows/{wf}.yml"]))
    for stack in mod["STACKS"].values():
        for job in stack[wf]:
            assert job in jobs["summary"]["needs"],job
            gate=jobs[job].get("if","")
            assert "scope.outputs.omit" in gate or jobs[job]["needs"] in stack[wf],job
PY
  python3 tests/shell/lib/extract-run-body.py .github/workflows/self-ci.yml aggregate > "$BATS_TEST_TMPDIR/gate"
  export MODE=full FAST='["test-go-self"]' OMIT='["lint-flutter-happy"]'
  export NEEDS_JSON='{"scope":{"result":"success"},"test-go-self":{"result":"success"},"lint-flutter-happy":{"result":"skipped"}}'
  bash "$BATS_TEST_TMPDIR/gate"
  for list in '[]' '["test-go-self"]' '["scope"]' '["unknown"]'; do
    run env OMIT="$list" bash "$BATS_TEST_TMPDIR/gate"
    [ "$status" -ne 0 ]
  done
}

@test "Go and shell render the opt-in profile identically and reject unknown modes" {
  scripts/onboard-detect.sh --profile-json tests/fixtures/onboard/service-with-helm > "$BATS_TEST_TMPDIR/source"
  go build -o "$BATS_TEST_TMPDIR/cli" ./cmd/sk-workflows
  for mode in observe enforce invalid; do
    jq --arg mode "$mode" '.ci={atoms:[],image_scope:$mode}' "$BATS_TEST_TMPDIR/source" > "$BATS_TEST_TMPDIR/profile"
    for engine in go bash; do
      target="$BATS_TEST_TMPDIR/$mode/$engine"
      mkdir -p "$target"
      if [[ "$engine" == go ]]; then
        run "$BATS_TEST_TMPDIR/cli" render "$PWD" "$target" "$BATS_TEST_TMPDIR/profile" v5
      else
        run bash scripts/onboard-render.sh "$PWD" "$target" "$BATS_TEST_TMPDIR/profile" v5
      fi
      if [[ "$mode" == invalid ]]; then
        [ "$status" -ne 0 ]
      else
        [ "$status" -eq 0 ] || { echo "$output"; return 1; }
        yq -r '.jobs.image-check | [.permissions.actions,.with.scope_mode,.with.force_full] | .[]' "$target/.github/workflows/ci.yml" > "$target/actual"
        printf '%s\n' read "$mode" '${{ contains(github.event.pull_request.labels.*.name, '\''ci:full'\'') }}' > "$target/expected"
        diff -u "$target/expected" "$target/actual"
      fi
    done
  done
}
