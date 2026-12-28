#!/usr/bin/env python3
"""A complete tree comparison is required to omit release-PR integrations."""
import json
import os
from pathlib import Path
import runpy
import re
import subprocess
import sys

MANIFEST = ".release-please-manifest.json"
CHANGELOG = "CHANGELOG.md"


def git(*args):
    return subprocess.check_output(["git", *args])


def version(raw):
    if not raw.lstrip().startswith(b"{"):
        raise ValueError("manifest must be an object")
    obj = json.loads(raw, object_pairs_hook=list)
    if len(obj) != 1 or obj[0][0] != ".":
        raise ValueError("unexpected manifest structure")
    value = obj[0][1]
    if not re.fullmatch(r"(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)", value, re.ASCII):
        raise ValueError("unexpected version")
    return tuple(map(int, value.split(".")))


def metadata_only(base, head):
    if git("rev-parse", head + "^1") != git("rev-parse", base):
        return False
    changes = git("diff", "--no-renames", "--name-status", "-z", base, head, "--")
    if changes != b"M\0.release-please-manifest.json\0M\0CHANGELOG.md\0":
        return False
    for ref in (base, head):
        modes = git("ls-tree", ref, "--", MANIFEST, CHANGELOG).splitlines()
        if len(modes) != 2 or not all(row.startswith(b"100644 blob ") for row in modes):
            return False
    old, new = (version(git("show", f"{ref}:{MANIFEST}")) for ref in (base, head))
    major, minor, patch = old
    if new not in ((major, minor, patch + 1), (major, minor + 1, 0), (major + 1, 0, 0)):
        return False
    previous, current = (git("show", f"{ref}:{CHANGELOG}").decode() for ref in (base, head))
    header = "# Changelog\n\n"
    before, after = (".".join(map(str, v)) for v in (old, new))
    expected = f"## [{after}](https://github.com/serverkraken/reusable-workflows/compare/v{before}...v{after}) ("
    return (len(previous) > len(header) and previous.startswith(header) and current.startswith(header + expected)
            and current.endswith(previous[len(header):]))


ROOT = Path(__file__).resolve().parents[1]
STACKS = json.loads((ROOT / "catalog/regression-stacks.json").read_text())


def independent(paths, workflow):
    touched = set()
    for path in paths:
        owners = {name for name, stack in STACKS.items()
                  if any(path == p or (p.endswith("/") and path.startswith(p)) for p in stack["paths"])}
        if not owners:
            return {}
        touched.update(owners)
    if not touched:
        return {}
    return {name: stack[workflow] for name, stack in STACKS.items()
            if name not in touched and stack[workflow]}


def exclusions(base, workflow):
    scope = runpy.run_path(str(ROOT / "scripts/verified-scope.py"))
    main = runpy.run_path(str(ROOT / "scripts/verified-main.py"))
    try:
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        paths = scope["trusted_diff"](".", event)
        if base != event["pull_request"]["base"]["sha"]:
            return {}
        omit = independent(paths, workflow)
        if omit:
            runs = scope["api"](f"actions/runs?event=push&branch=main&head_sha={base}&per_page=100")
            if main["complete"](runs, base, os.environ["GITHUB_REPOSITORY"]):
                return omit
    except scope["UNKNOWN"]:
        print("No matching complete baseline. Running all stacks.", file=sys.stderr)
    return {}


if __name__ == "__main__":
    try:
        short = metadata_only(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "HEAD")
    except (OSError, ValueError, TypeError, KeyError, IndexError, subprocess.CalledProcessError):
        short = False
    if not short and os.environ.get("STACK_WORKFLOW") in ("self-ci", "integration"):
        skip = exclusions(sys.argv[1], os.environ["STACK_WORKFLOW"])
        if skip:
            with open(os.environ["GITHUB_OUTPUT"], "a") as out:
                print("omit=" + json.dumps(sorted(job for jobs in skip.values() for job in jobs)), file=out)
            with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as out:
                print(f"Verified complete push suites on {sys.argv[1]}", file=out)
                for stack, jobs in skip.items():
                    print(f"- {stack} · no dependency on changed inputs · omit {', '.join(jobs)}", file=out)
    print("metadata" if short else "full")
