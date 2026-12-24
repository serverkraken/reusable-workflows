#!/usr/bin/env python3
"""A complete tree comparison is required to omit release-PR integrations."""
import json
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


if __name__ == "__main__":
    try:
        short = metadata_only(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "HEAD")
    except (OSError, ValueError, TypeError, KeyError, IndexError, subprocess.CalledProcessError):
        short = False
    print("metadata" if short else "full")
