"""Shared, offline image planner. Never grants CI approval."""
import json
from pathlib import Path
import re
import subprocess
import sys

PROFILE = ".github/image-scope.json"


def git(root, *args):
    return subprocess.check_output(["git", "-C", str(root), *args], timeout=30)


def diff(root, base, head=None):
    raw = git(root, "diff", "--no-renames", "--name-only", "-z", "--ignore-submodules=none",
              base, *([head] if head else []), "--")
    if not head:
        raw += git(root, "ls-files", "--others", "--exclude-standard", "-z")
    return set(filter(None, raw.decode().split("\0")))


def unique(items):
    result = dict(items)
    if len(result) != len(items):
        raise ValueError("duplicate key")
    return result


def canonical(path):
    return (isinstance(path, str) and path.isprintable() and "\\" not in path
            and all(part not in ("", ".", "..") for part in path.removesuffix("/").split("/")))


def profile(raw):
    obj = json.loads(raw, object_pairs_hook=unique)
    if (not isinstance(obj, dict) or set(obj) != {"schema", "targets", "shared", "irrelevant"}
            or type(obj["schema"]) is not int or obj["schema"] != 1
            or not isinstance(obj["targets"], dict) or not obj["targets"]):
        raise ValueError("expected image scope schema 1 with non-empty targets")
    for name, patterns in obj["targets"].items():
        if not re.fullmatch(r"[a-zA-Z0-9_./-]+", name) or not patterns:
            raise ValueError("invalid or empty image target")
    for patterns in [obj["shared"], obj["irrelevant"], *obj["targets"].values()]:
        if not isinstance(patterns, list) or not all(canonical(p) for p in patterns):
            raise ValueError("expected exact paths or directory prefixes")
    return obj


def matches(path, patterns):
    return any(path == p or (p.endswith("/") and path.startswith(p)) for p in patterns)


def plan(config, paths):
    targets = config["targets"]

    def full(why):
        return {name: "build: " + why for name in targets}

    if not paths or not all(canonical(p) for p in paths):
        return full("empty or ambiguous diff")
    result = {}
    for path in sorted(paths):
        if not re.fullmatch(r"[\w./ +@-]+", path):
            return full("unusual path")
        if (path.startswith(".github/") or path.endswith(".dockerignore")
                or matches(path, config["shared"])):
            return full("shared input " + path)
        hits = [name for name, patterns in targets.items() if matches(path, patterns)]
        if not hits and not matches(path, config["irrelevant"]):
            return full("unknown input " + path)
        for name in hits:
            result.setdefault(name, "build: " + path)
    why = "skip: only other inputs changed" if result else "skip: all paths explicitly irrelevant"
    return {name: result.get(name, why) for name in targets}


def preview(root, ref, fmt):
    base = git(root, "rev-parse", "--verify", "--end-of-options", ref + "^{commit}").decode().strip()
    head = git(root, "rev-parse", "HEAD").decode().strip()
    file = Path(root) / PROFILE
    paths = diff(root, base)
    reasons = {}
    schema = None
    if file.exists():
        config = profile(file.read_bytes())
        schema = config["schema"]
        reasons = plan(config, paths)
    decision = ("all" if not reasons or all(r.startswith("build:") for r in reasons.values())
                else "subset" if any(r.startswith("build:") for r in reasons.values()) else "none")
    result = dict(base=base, head=head, preview=True, schema=schema, scope=decision,
                  paths=sorted(paths), reasons=reasons)
    if fmt == "json":
        print(json.dumps(result, sort_keys=True))
    else:
        print(f"Preview only · {base}..{head} + working tree · schema {schema} · {decision}")
        if not reasons:
            print("No scope profile, assume all checks.")
        for name, reason in sorted(reasons.items()):
            print(f"{name} · {reason}")


if __name__ == "__main__":
    try:
        preview(*sys.argv[1:])
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f"Cannot plan image checks: {error}")
