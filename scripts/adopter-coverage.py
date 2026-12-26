#!/usr/bin/env python3
"""Compare caller intent to retention targets and released catalog changes."""
import json
from pathlib import Path
import re
import subprocess
import sys

PREFIX = "serverkraken/reusable-workflows/.github/workflows/"
SHA = re.compile("[0-9a-f]{40}")


def coverage(workflows, repository, changed):
    images, retained, preview, outdated = set(), set(), set(), set()
    for workflow in workflows:
        for job in workflow.get("jobs", {}).values():
            uses = job.get("uses", "")
            if not uses.startswith(PREFIX):
                continue
            name, _, ref = uses[len(PREFIX):].partition("@")
            if SHA.fullmatch(ref) and name in changed(ref):
                outdated.add(name.removesuffix(".yml"))
            args = job.get("with", {})
            if name == "docker-build.yml":
                image = args.get("image_name") or repository
                if image.startswith(repository.split("/")[0] + "/"):
                    images.add(image.split("/", 1)[1])
            if name == "cleanup-images.yml":
                package = args.get("package_name") or repository.split("/", 1)[1]
                (preview if args.get("dry_run") else retained).add(package)
    def printable(values):
        return sorted({v if re.fullmatch(r"[a-z0-9._/-]+", v) else "dynamic" for v in values})
    return dict(missing=printable(images - retained - preview),
                preview=printable((images & preview) - retained), outdated=printable(outdated))


def inspect(root, repository, major):
    base = Path(__file__).resolve().parents[1]
    cache = {}

    def changed(ref):
        if ref not in cache:
            delta = subprocess.run(["git", "diff", "--name-only", ref, f"refs/tags/{major}", "--"],
                                   cwd=base, capture_output=True, text=True)
            if delta.returncode:
                raise ValueError(f"unresolved catalog revision {ref} or {major}")
            files = delta.stdout.splitlines()
            cache[ref] = {Path(f).name for f in files if f.startswith(".github/workflows/")}
            # Composite actions and scripts can affect multiple atoms.
            if any(f.startswith(("scripts/", "actions/")) for f in files):
                cache[ref].update(p.name for p in (base / ".github/workflows").glob("*.yml"))
        return cache[ref]

    directory = root / ".github/workflows"
    if not directory.resolve().is_relative_to(root.resolve()) or not directory.is_dir():
        raise ValueError("missing or external workflow directory")
    workflows = []
    for path in sorted(directory.glob("*.y*ml")):
        if path.is_symlink() or not path.is_file():
            raise ValueError("unexpected workflow path")
        workflows.append(json.loads(subprocess.check_output(["yq", "-o=json", ".", str(path)])))
    return coverage(workflows, repository, changed)


if __name__ == "__main__":
    print(json.dumps(inspect(Path(sys.argv[1]), sys.argv[2], sys.argv[3])))
