#!/usr/bin/env python3
"""Read-only inventory of active branch checks and their observed producers."""
import argparse
import json
import re
import subprocess
from urllib.parse import quote


def api(path):
    pages = json.loads(subprocess.check_output(["gh", "api", "--paginate", "--slurp", path]))
    return pages


def expectations(required, checks, expected):
    """Distinguish a required name from enforcement by the intended producer."""
    results = []
    for name, app in sorted(expected.items()):
        observed = [c for c in checks if c["name"] == name]
        matching = [c for c in observed if c["app_id"] == app]
        bindings = [r for r in required if r["name"] == name]
        results.append(dict(name=name, app_id=app,
                            observed=bool(matching),
                            observed_apps=[c["app_id"] for c in observed],
                            conclusions=[c.get("result") for c in matching],
                            passed=len(matching) == 1 and matching[0].get("result") == "success",
                            required=bool(bindings),
                            bound=any(r["app_id"] == app for r in bindings)))
    return results


def compare(required, checks, expected=None):
    observed = {}
    for job in checks:
        observed.setdefault(job["name"], set()).add(job["app_id"])
    names = {row["name"] for row in required}
    conflicts = [r for r in required if r["name"] in observed and r["app_id"] not in (None, -1)
                 and None not in observed[r["name"]] and r["app_id"] not in observed[r["name"]]]
    overlaps = [n for n in names if len({r["app_id"] for r in required if r["name"] == n}) > 1]
    return {"expected": expectations(required, checks, expected or {}),
            "required_unobserved": sorted(names - observed.keys()),
            "observed_optional": sorted(observed.keys() - names),
            "app_unknown": sorted(k for k in names if None in observed.get(k, set())),
            "app_conflicts": conflicts, "multiple_bindings": sorted(overlaps),
            "no_required_checks": not required}


def inventory(repo, expected=None):
    if not re.fullmatch(r"[A-Za-z0-9._-]+/[A-Za-z0-9._-]+", repo):
        raise ValueError(f"invalid repo {repo}")
    root = "repos/" + repo
    branch = api(root)[0]["default_branch"]
    encoded = quote(branch, safe="")
    classic = api(f"{root}/branches/{encoded}")[0]["protection"]
    rules = [item for page in api(f"{root}/rules/branches/{encoded}") for item in page]
    required = []
    def add(source, data):
        values = data.get("checks", data.get("required_status_checks", []))
        if not values:
            values = [{"context": n} for n in data.get("contexts", [])]
        for row in values:
            required.append(dict(source=source, name=row["context"],
                                 app_id=row.get("app_id", row.get("integration_id"))))
    add("branch", classic.get("required_status_checks") or {})
    for rule in rules:
        if rule["type"] == "required_status_checks":
            add(rule["ruleset_id"], rule["parameters"])
    # Bound history to a recent PR head. Never combine unrelated SHAs into
    # apparently complete proof and never auto-remove unobserved requirements.
    pulls = json.loads(subprocess.check_output(["gh", "api",
        f"{root}/pulls?state=all&sort=updated&direction=desc&base={encoded}&per_page=10"]))
    pull = next((p for p in pulls if (p["head"].get("repo") or {}).get("full_name") == repo), None)
    checks, triggers = [], []
    sha = None
    if pull:
        sha = pull["head"]["sha"]
        for page in api(f"{root}/commits/{sha}/check-runs?per_page=100"):
            checks.extend(dict(name=c["name"], app_id=c["app"]["id"], result=c["conclusion"],
                               url=c["html_url"]) for c in page["check_runs"])
        for page in api(f"{root}/commits/{sha}/status?per_page=100"):
            checks.extend(dict(name=c["context"], app_id=None, result=c["state"],
                               url=c["target_url"]) for c in page["statuses"])
        for page in api(f"{root}/actions/runs?head_sha={sha}&per_page=100"):
            triggers.extend(dict(path=r["path"], event=r["event"], result=r["conclusion"],
                                 attempt=r["run_attempt"], url=r["html_url"]) for r in page["workflow_runs"])
    workflows = [w["path"] for p in api(f"{root}/actions/workflows?per_page=100")
                 for w in p["workflows"] if w["state"] == "active"]
    return dict(repository=repo, branch=branch, head=sha, required=required,
                workflows=workflows, events=triggers, checks=checks,
                rules=[r["type"] for r in rules], classic=classic, **compare(required, checks, expected))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repositories", nargs="+")
    parser.add_argument("--expect", action="append", default=[], metavar="REPO:APP_ID:CHECK",
                        help="Expected check and producer, repeat per repository and check")
    args = parser.parse_args()
    policy = {}
    for value in args.expect:
        parts = value.split(":", 2)
        if (len(parts) != 3 or parts[0] not in args.repositories or not parts[1].isascii()
                or not parts[1].isdecimal() or int(parts[1]) <= 0 or not parts[2].strip()):
            parser.error("expected REPO:APP_ID:CHECK for one of the selected repositories")
        repo, app, check = parts
        if check in policy.setdefault(repo, {}):
            parser.error(f"duplicate expectation for {repo} {check}")
        policy[repo][check] = int(app)
    failed = False
    for name in args.repositories:
        try:
            print(json.dumps(inventory(name, policy.get(name))), flush=True)
        except (subprocess.CalledProcessError, KeyError, ValueError, TypeError) as error:
            failed = True
            print(json.dumps({"repository": name, "incomplete": str(error)}), flush=True)
    raise SystemExit(int(failed))
