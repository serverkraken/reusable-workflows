#!/usr/bin/env bats

@test "only the complete catalog metadata changes for 5.3.0 and 5.4.0 take the short path" {
  python3 -B - "$BATS_TEST_TMPDIR" <<'PY'
import os, json, runpy, subprocess, sys
from pathlib import Path
scope = runpy.run_path("scripts/catalog-scope.py")
records = json.loads(Path("tests/fixtures/catalog-release-diffs.json").read_text())
for item in records:
    directory = Path(sys.argv[1]) / item["commit"]
    directory.mkdir()
    os.chdir(directory)
    def git(*args):
        return subprocess.check_output(["git",*args]).decode().strip()
    def commit():
        git("add", ".")
        git("-c","user.name=CI","-c","user.email=test@example.com","commit","-qm","fixture")
    git("init","-q")
    manifest = Path(scope["MANIFEST"])
    manifest.write_text(item["previous"])
    Path("CHANGELOG.md").write_text("# Changelog\n\n## Previous\n")
    commit()
    base = git("rev-parse","HEAD")
    manifest.write_text(item["current"])
    Path("CHANGELOG.md").write_text("# Changelog\n\n"+item["added"]+"## Previous\n")
    commit()
    short = scope["metadata_only"]
    assert short(base,"HEAD")
    for path in ["go.sum", "cmd/main.go", ".github/workflows/test.yml"]:
        file = Path(path)
        file.parent.mkdir(exist_ok=True,parents=True)
        file.write_text("extra\n")
        git("add",path)
        git("-c","user.name=CI","-c","user.email=test@example.com","commit","--amend","--no-edit","-q")
        assert not short(base,"HEAD")
        git("rm","-q",path)
    for bad in ['{".":"8.0.0"}', '{".":"5.4.0","app":"1.0.0"}','{".":"5.4.0",".":"5.4.0"}', '[[".","5.4.0"]]']:
        manifest.write_text(bad)
        git("add",str(manifest))
        git("-c","user.name=CI","-c","user.email=test@example.com","commit","--amend","--no-edit","-q")
        try:
            assert not short(base,"HEAD")
        except ValueError:
            pass
PY
}

@test "publication requires three complete, successful push results for one repository and SHA" {
  python3 -B - <<'PY'
import runpy
module = runpy.run_path("scripts/verified-main.py")
def allowed(runs, trigger=3):
    return module["verified"](dict(workflow_runs=runs,total_count=3),"a","owner/repo",trigger)
runs=[dict(id=i,updated_at=str(i),path=path,head_repository={"full_name":"owner/repo"},
           event="push",head_sha="a",head_branch="main",status="completed",conclusion="success")
      for i,path in enumerate(sorted(module["REQUIRED"]),1)]
assert allowed(runs)
assert not allowed(runs, 2)
assert not allowed(runs[:2])
assert not allowed([runs[1],*runs[1:]])
for key,value in [("head_sha","b"),("head_branch","pr"),("event","pull_request"),
                  ("head_repository",{"full_name":"fork/repo"}),("status","queued"),
                  ("conclusion","cancelled"),("conclusion","failure"),("conclusion","skipped")]:
    assert not allowed([{**runs[0],key:value},*runs[1:]])
PY
}

@test "scope permits only planned omissions and keeps fast checks mandatory" {
  for workflow in integration self-ci; do
    file=".github/workflows/$workflow.yml"
    python3 tests/shell/lib/extract-run-body.py "$file" aggregate > "$BATS_TEST_TMPDIR/body"
    export FAST NEEDS_JSON MODE
    FAST=$(yq -r '.jobs.summary.steps[0].env.FAST' "$file")
    for MODE in metadata draft full; do
      NEEDS_JSON=$(yq -o=json '.jobs.summary.needs' "$file" | jq -c --argjson fast "$FAST" --arg mode "$MODE" '
        map(. as $key | {key:.,value:{result:(if ($mode=="full" or .=="scope" or ($fast|index($key))) then "success" else "skipped" end)}})|from_entries')
      run bash "$BATS_TEST_TMPDIR/body"
      [ "$status" -eq 0 ]
      for result in failure cancelled skipped; do
        broken=$(jq -c --argjson fast "$FAST" --arg result "$result" '.[$fast[0]].result=$result' <<< "$NEEDS_JSON")
        run env NEEDS_JSON="$broken" bash "$BATS_TEST_TMPDIR/body"
        [ "$status" -ne 0 ]
      done
    done
  done
}
