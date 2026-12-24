"""Check the staged caller files against the target workflow_call declarations."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys

PREFIX = "serverkraken/reusable-workflows/.github/workflows/"
REF = re.compile(r"(?:v\d+(?:\.\d+){0,2}|[a-f0-9]{40})")
LEVEL = {"none": 0, "read": 1, "write": 2}


def parse_many(sources):
    if not sources:
        return {}
    raw = b"\n---\n".join(sources.values())
    data = subprocess.check_output(["yq", "eval-all", "-o=json", "-I=0", ".", "-"], input=raw)
    items = [json.loads(line) for line in data.splitlines() if line.strip()]
    if len(items) != len(sources) or not all(isinstance(item, dict) for item in items):
        raise ValueError("expected one YAML mapping per file")
    return dict(zip(sources, items))


def source(catalog, name, pin):
    if not REF.fullmatch(pin) or not re.fullmatch(r"[\w-]+\.ya?ml", name):
        raise ValueError(f"invalid workflow reference {name}@{pin}")
    file = ".github/workflows/" + name
    # In a local development checkout v5 is the worktree contract. The
    # onboarding action resolves the published tag even for a shallow clone.
    live = os.environ.get("SK_VERIFY_PINS") == "true"
    if not live and pin == "v5":
        return (catalog / file).read_bytes()
    ref = f"refs/tags/{pin}" if pin.startswith("v") else pin
    if live and pin not in fetched:
        git(catalog, "fetch", "--no-tags", "--depth=1", "origin", ref)
        fetched[pin] = git(catalog, "rev-parse", "FETCH_HEAD^{commit}").decode().strip()
    try:
        return git(catalog, "show", f"{fetched.get(pin, ref)}:{file}")
    except subprocess.CalledProcessError:
        raise ValueError(f"{name}@{pin} unavailable, fetch this exact ref and check its capabilities") from None


fetched = {}


def git(catalog, *args):
    return subprocess.check_output(["git", "-C", str(catalog), *args])


def verify(caller, job, atom):
    call = atom.get("on", {}).get("workflow_call")
    if not isinstance(call, dict):
        raise ValueError("not a reusable workflow")
    inputs = call.get("inputs", {})
    given = job.get("with", {})
    unknown = given.keys() - inputs.keys()
    missing = {key for key, spec in inputs.items() if spec.get("required")} - given.keys()
    if unknown or missing:
        raise ValueError(f"unsupported inputs {sorted(unknown)}, missing inputs {sorted(missing)}")
    grant = job.get("permissions", caller.get("permissions"))
    if grant is None:
        # Inherited repository defaults are unknown. Require explicit writes.
        grant = {"contents": "read"}
    required = [atom.get("permissions", {})]
    required.extend(j["permissions"] for j in atom["jobs"].values() if "permissions" in j)
    if job["uses"].split("@")[0].endswith("/docker-build.yml") and (
            given.get("sign", True) is not False or given.get("attest", True) is not False):
        required.append({"id-token": "write"})
    for permissions in required:
        for scope, level in permissions.items():
            have = grant.get(scope, "none") if isinstance(grant, dict) else grant.split("-")[0]
            if LEVEL[have] < LEVEL[level]:
                raise ValueError(f"requires {scope}={level}, caller grants {have}")


def check(catalog, target):
    files = {p.name: p.read_bytes() for p in (target / ".github/workflows").glob("*.y*ml")}
    callers = parse_many({k: v for k, v in files.items() if PREFIX.encode() in v})
    jobs = []
    contracts = {}
    for filename, caller in callers.items():
        for key, job in caller["jobs"].items():
            uses = job.get("uses", "")
            if uses.startswith(PREFIX):
                name, pin = uses[len(PREFIX):].split("@")
                if uses not in contracts:
                    contracts[uses] = source(catalog, name, pin)
                jobs.append((filename, key, job, uses))
    atoms = parse_many(contracts)
    for filename, key, job, uses in jobs:
        try:
            verify(callers[filename], job, atoms[uses])
        except ValueError as exc:
            raise ValueError(f"{filename}/{key} -> {uses}: {exc}") from exc


if __name__ == "__main__":
    try:
        check(Path(sys.argv[1]), Path(sys.argv[2]))
    except (ValueError, KeyError, OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"::error::Incompatible catalog pin or caller: {error}")
