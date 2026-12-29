"""Replay both PR merge parents with a complete and incomplete base run."""
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys

module = runpy.run_path("scripts/verified-scope.py")
decide = module["decide"]
engine = module["planner"]
config = dict(schema=1, shared=["shared/"], irrelevant=["docs/", "README.md", "shared/"],
              targets={"a": ["a/", "both/", "docs/input"], "b": ["b/", "both/"]})
images = [{"name": n, "dockerfile": n + "/Dockerfile", "paths": [n + "/"]} for n in "ab"]
matrix = [dict(name=n, platform="linux/amd64") for n in "ab"]


def selected(*paths):
    return "".join(n for n, reason in engine["plan"](config, paths).items() if reason.startswith("build:"))


for paths, expected in [(("a/new",), "a"), (("b/old", "a/new"), "ab"), (("both/new",), "ab"),
                        (("docs/a", "README.md"), ""), (("docs/input",), "a"), (("shared/x",), "ab"),
                        (("contract",), "ab"), ((".github/workflows/ci.yml",), "ab"),
                        (("docs/.dockerignore",), "ab"), (("docs/../a/file",), "ab"),
                        (("docs/a\nb",), "ab"), (("docs",), "ab"), ((), "ab")]:
    assert selected(*paths) == expected, paths
for bad in (dict(schema=True), dict(targets={}), dict(shared=["/"]), dict(irrelevant=["../a"])):
    try:
        engine["profile"](json.dumps({**config, **bad}))
    except ValueError:
        continue
    raise AssertionError(bad)

root = Path(sys.argv[1])


def git(*args):
    return subprocess.check_output(["git", "-C", str(root), *args]).decode().strip()


def commit(message):
    git("add", ".")
    git("-c", "user.name=CI", "-c", "user.email=ci@example.com", "commit", "-qm", message)
    return git("rev-parse", "HEAD")


git("init", "-q", "-b", "main")
(root / ".github").mkdir()
(root / engine["PROFILE"]).write_text(json.dumps(config))
base = commit("base")
git("checkout", "-qb", "topic")
(root / "README.md").write_text("doc")
head = commit("doc")
git("checkout", "-q", "main")
git("-c", "user.name=CI", "-c", "user.email=ci@example.com", "merge", "--no-ff", "-qm", "merge", head)
merge = git("rev-parse", "HEAD")
repo = {"full_name": "org/repo", "default_branch": "main"}
catalog = "e" * 40
os.environ.update(GITHUB_REPOSITORY=repo["full_name"], GITHUB_EVENT_NAME="pull_request",
                  GITHUB_SHA=merge, CATALOG_SHA=catalog, GITHUB_STEP_SUMMARY=str(root / "summary"),
                  PAIRS="{}", FORCE_FULL="false")
pr = dict(head=dict(sha=head, repo=repo), base=dict(sha=base, repo=repo, ref="main"),
          number=1, draft=False, user={"login": "dev"}, state="open", merge_commit_sha=merge, labels=[])
event = dict(repository=repo, pull_request=pr)
run = dict(id=45, head_sha=base, head_branch="main", event="push", path=".github/workflows/ci.yml",
           head_repository=repo, status="completed", conclusion="success")
prefix = "serverkraken/reusable-workflows/.github/workflows/"
ref = dict(path=prefix + "image-check.yml@v5", sha=catalog)
refs = [ref]
jobs = ["image-check / required", *[f"image-check / verify ({n}, linux/amd64, Linux)" for n in "ab"]]


def api(path):
    if path == "pulls/1":
        return pr
    if path.startswith("actions/workflows/ci.yml/runs?"):
        return dict(total_count=1, workflow_runs=[run])
    if path == "actions/runs/45":
        return dict(referenced_workflows=refs)
    assert path == "actions/runs/45/jobs?per_page=100", path
    return dict(total_count=len(jobs), jobs=[dict(name=j, conclusion="success") for j in jobs])


decide.__globals__["api"] = api


def proof(mode="enforce"):
    actual, evidence = decide(images, event, matrix, mode, root)
    assert all(r.startswith("skip:" if evidence else "build:") for r in actual.values())
    return evidence


assert not proof("observe")
assert proof()["selected"] == []
os.environ.pop("PAIRS")
os.environ["PYTHON_TESTS"] = '{"a":"api-main"}'
assert not proof()
refs.append(dict(path=prefix + "test-python.yml@v5", sha=catalog))
assert not proof()
jobs.append("api-main / test")
assert proof()["covered_tests"] == ["api-main"]
refs[-1]["sha"] = head
assert not proof()
jobs.pop()
refs.pop()
os.environ.pop("PYTHON_TESTS")
os.environ["PAIRS"] = "{}"
for obj, key, wrong in [(pr, "draft", True), (pr, "merge_commit_sha", head), (pr, "labels", [{"name": "ci:full"}]),
                        (ref, "sha", head), (run, "head_sha", head), (run, "conclusion", "failure"),
                        (os.environ, "FORCE_FULL", "true"), (images[0], "paths", ["absent/"])]:
    old, obj[key] = obj[key], wrong
    assert not proof(), key
    obj[key] = old
jobs.pop()
assert not proof()
os.environ["PAIRS"] = '{"a":"scan-a","b":"scan-b"}'
ref["path"] = prefix + "image-ci.yml@v5"
jobs[:] = ["image-summary / image-ci", *[f"{n} / {s}" for n in "ab" for s in ("build amd64", "merge manifest list")],
           "scan-a / scan", "scan-b / scan"]
assert not proof()
for atom in ("docker-build", "trivy-image"):
    refs.append(dict(path=prefix + atom + ".yml@v5", sha=catalog))
assert proof()["run"] == 45
for r in refs:
    r["sha"] = head
    assert not proof()
    r["sha"] = catalog
original_diff = engine["diff"]
engine["diff"] = lambda root, old, new: {"a/file"} if new == head else {"README.md"}
assert decide(images, event, matrix, "enforce", root)[1]["selected"] == ["a"]
engine["diff"] = original_diff
jobs.pop()
assert not proof()
