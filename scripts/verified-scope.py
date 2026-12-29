"""Bind a narrower PR selection to the merge parents and a complete push run."""
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
from urllib.parse import urlencode

ROOT = Path(__file__).resolve().parents[1]
planner = runpy.run_path(str(ROOT / "internal/adapters/imagescope/plan.py"))
UNKNOWN = (ValueError, KeyError, IndexError, AttributeError, TypeError, OSError, subprocess.SubprocessError)


def api(path):
    return json.loads(subprocess.check_output(
        ["gh", "api", f"repos/{os.environ['GITHUB_REPOSITORY']}/{path}"], timeout=20))


def require(condition):
    if not condition:
        raise ValueError("unverified scope")


def trusted_diff(root, event):
    repo = os.environ["GITHUB_REPOSITORY"]
    pr = event["pull_request"]
    base, head, merge = pr["base"]["sha"], pr["head"]["sha"], os.environ["GITHUB_SHA"]
    require(all(re.fullmatch("[0-9a-f]{40}", sha) for sha in (base, head, merge)))
    require(os.environ["GITHUB_EVENT_NAME"] == "pull_request" and pr["draft"] is False
            and pr["head"]["repo"]["full_name"] == pr["base"]["repo"]["full_name"] == repo
            and pr["base"]["ref"] == event["repository"]["default_branch"]
            and pr["user"]["login"] != "dependabot[bot]")
    parents = planner["git"](root, "rev-list", "--parents", "-1", "HEAD").decode().split()
    require(parents == [merge, base, head])
    current = api(f"pulls/{int(pr['number'])}")
    require(current["state"] == "open" and current["draft"] is False
            and current["merge_commit_sha"] == merge
            and current["head"]["sha"] == head and current["base"]["sha"] == base
            and not any(label["name"] == "ci:full" for label in current["labels"]))
    paths = planner["diff"](root, base, merge)
    # Some image-ci callers build the head directly, even on a stale branch.
    # Include changes on the base side too, including workflow/profile drift.
    if os.environ.get("PAIRS"):
        paths.update(planner["diff"](root, base, head))
    return paths


def verified_run(base, branch, catalog, pairs, matrix):
    repo = os.environ["GITHUB_REPOSITORY"]
    query = urlencode(dict(event="push", branch=branch, head_sha=base))
    runs = api("actions/workflows/ci.yml/runs?" + query)
    run, = runs["workflow_runs"]
    require(runs["total_count"] == 1 and run["head_sha"] == base and run["head_branch"] == branch
            and run["event"] == "push" and run["path"] == ".github/workflows/ci.yml"
            and run["head_repository"]["full_name"] == repo
            and run["status"] == "completed" and run["conclusion"] == "success")
    key = f"actions/runs/{int(run['id'])}"
    refs = api(key)["referenced_workflows"]
    require(re.fullmatch("[a-f0-9]{40}", catalog))

    def pinned(atom):
        prefix = f"serverkraken/reusable-workflows/.github/workflows/{atom}.yml@"
        require([r["sha"] for r in refs if r["path"].startswith(prefix)] == [catalog])

    for atom in (["image-ci", "docker-build", "trivy-image"] if pairs else ["image-check"]):
        pinned(atom)
    result = api(key + "/jobs?per_page=100")
    jobs = result["jobs"]
    require(result["total_count"] == len(jobs))

    def passed(name, partial=False):
        return [j["conclusion"] for j in jobs
                if (j["name"].startswith(name) if partial else j["name"] == name)] == ["success"]

    if pairs:
        require(passed("image-summary / image-ci"))
        for build, scan in pairs.items():
            require(passed(build + " / merge manifest list") and passed(scan + " / scan"))
        for job in matrix:
            require(passed(job["name"] + " / build " + job["platform"].split("/")[1]))
        extra = json.loads(os.environ.get("EXTRA", "[]"))
        require(isinstance(extra, list))
        for name in extra:
            children = [j for j in jobs if j["name"] == name or j["name"].startswith(name + " / ")]
            require(children and all(j["conclusion"] == "success" for j in children))
            if name == "smoke":
                for arch in {j["platform"].split("/")[1] for j in matrix}:
                    require(passed(f"smoke / smoke {arch}"))
    else:
        tests = json.loads(os.environ.get("PYTHON_TESTS", "{}"))
        require(isinstance(tests, dict))
        if tests:
            require(all(isinstance(job, str) and job for job in tests.values())
                    and len(set(tests.values())) == len(tests))
            pinned("test-python")
            for target, job in tests.items():
                require(target in {entry["name"] for entry in matrix} and passed(job + " / test"))
        require(passed("image-check / required"))
        for job in matrix:
            require(passed(f"image-check / verify ({job['name']}, {job['platform']},", True))
    return int(run["id"])


def decide(images, event, matrix, mode, root=".scope"):
    require(mode in ("observe", "enforce"))
    names = sorted(i["name"] for i in images)
    pr = event.get("pull_request")
    base = pr["base"]["sha"] if pr else ""
    head = pr["head"]["sha"] if pr else os.environ["GITHUB_SHA"]
    catalog = os.environ["CATALOG_SHA"]
    proof = {}
    actual = {name: "build: full verification" for name in names}
    proposal = actual
    reason = "forced full scope or non-PR event"
    if pr and os.environ.get("FORCE_FULL") != "true":
        try:
            reason = "missing or stale merge evidence"
            paths = trusted_diff(root, event)
            reason = "missing, changed or incompatible base profile"
            file = planner["PROFILE"]
            require(file not in paths)
            require(planner["git"](root, "ls-tree", base, "--", file).startswith(b"100644 blob "))
            config = planner["profile"](planner["git"](root, "show", f"{base}:{file}"))
            require(sorted(config["targets"]) == names)
            for image in images:
                rules = config["targets"][image["name"]]
                for path in [image.get("dockerfile", "Dockerfile"), *image.get("paths", [])]:
                    require(planner["matches"](path, rules))
            proposal = planner["plan"](config, paths)
            chosen = sorted(name for name, why in proposal.items() if why.startswith("build:"))
            if mode == "observe" or chosen == names:
                reason = "observation" if mode == "observe" else "all targets affected"
            else:
                reason = "no matching complete push run"
                run = verified_run(base, pr["base"]["ref"], catalog,
                                   json.loads(os.environ.get("PAIRS", "{}")), matrix)
                proof = dict(schema=1, base=base, head=head, merge=os.environ["GITHUB_SHA"],
                             catalog=catalog, run=run, selected=chosen, targets=names)
                if not os.environ.get("PAIRS"):
                    tests = json.loads(os.environ.get("PYTHON_TESTS", "{}"))
                    proof["covered_tests"] = sorted(job for target, job in tests.items() if target not in chosen)
                actual = proposal
                reason = f"verified base run {run}"
        except UNKNOWN:
            print("::notice::Full image checks: " + reason)
    with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
        print(f"## Image scope · {mode} · schema 1", file=out)
        print(f"Base {base or '—'} · head {head} · {reason}", file=out)
        for name in names:
            print(f"- {name} · planned {proposal[name]} · actual {actual[name]}", file=out)
    return actual, proof
