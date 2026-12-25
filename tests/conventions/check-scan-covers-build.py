#!/usr/bin/env python3
"""Verify scan bindings and actual platform sets. Pass adopter roots as arguments."""
import json
from pathlib import Path
import re
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
BUILD = "docker-build.yml"
SCAN = "trivy-image.yml"


def workflow(path):
    return json.loads(subprocess.check_output(["yq", "-o=json", ".", str(path)]))


def platforms(value):
    value = value.strip()
    if re.fullmatch(r"\$\{\{[^{}]+\}\}", value):
        # Even whitespace can be significant inside expression string literals.
        return ("expression", value[3:-2].strip())
    parts = [v.strip() for v in value.split(",")]
    normalized = ["linux/arm64" if v == "linux/arm64/v8" else v for v in parts]
    if set(normalized) - {"linux/amd64", "linux/arm64"} or len(set(normalized)) != len(parts):
        raise ValueError(f"invalid platforms {value!r}")
    return frozenset(normalized)


def atom(job):
    return job.get("uses", "").split("@")[0].split("/")[-1]


def verify(jobs, defaults, require_all=True):
    builds = {k: v for k, v in jobs.items() if atom(v) == BUILD}
    seen = set()
    for name, scan in jobs.items():
        if atom(scan) != SCAN or not builds:
            continue
        ref = scan.get("with", {}).get("image_ref", "")
        match = re.fullmatch(r"\$\{\{\s*needs\.([\w-]+)\.outputs\.(?:image_ref|digest_ref)\s*\}\}", ref)
        needs = scan.get("needs", [])
        if isinstance(needs, str):
            needs = [needs]
        if not match or match[1] not in builds or match[1] not in needs:
            raise ValueError(f"{name}: no direct docker-build dependency for {ref!r}")
        build = match[1]
        built = builds[build].get("with", {}).get("platforms", defaults[BUILD])
        scanned = scan["with"].get("platforms", defaults[SCAN]) or "linux/amd64"
        if platforms(built) != platforms(scanned):
            raise ValueError(f"{build} -> {name}: build {built!r}, scan {scanned!r}")
        seen.add(build)
    if require_all and builds.keys() - seen:
        raise ValueError(f"missing scan for {sorted(builds.keys() - seen)}")
    return len(seen)


def main(args):
    defaults = {k: workflow(ROOT / ".github/workflows" / k)["on"]["workflow_call"]
                ["inputs"]["platforms"]["default"] for k in (BUILD, SCAN)}
    roots = [Path(p) for p in args] or [ROOT, *ROOT.glob("tests/fixtures/onboard/*/expected")]
    checked = 0
    failed = False
    for root in roots:
        for path in sorted(root.glob(".github/workflows/*.y*ml")):
            if BUILD not in path.read_text():
                continue
            try:
                # The catalog also tests individual build primitives in isolation.
                checked += verify(workflow(path)["jobs"], defaults, root != ROOT)
            except (ValueError, KeyError, TypeError, AttributeError, subprocess.CalledProcessError) as err:
                print(f"{path}: {err}", file=sys.stderr)
                failed = True
    print(f"{checked} build/scan pairs verified")
    return int(failed or not checked)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
