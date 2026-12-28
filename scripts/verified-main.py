#!/usr/bin/env python3
"""Only the last successful event in a complete main regression can release."""
import json
import os
import sys

REQUIRED = {f".github/workflows/{name}.yml" for name in ("validate", "self-ci", "integration")}


def complete(response, sha, repository):
    if len(response["workflow_runs"]) != response["total_count"]:
        return False
    runs = [r for r in response["workflow_runs"] if r["path"] in REQUIRED]
    if len(runs) != len(REQUIRED) or {r["path"] for r in runs} != REQUIRED:
        return False
    if not all(r["head_sha"] == sha and r["head_branch"] == "main" and r["event"] == "push"
               and r["head_repository"]["full_name"] == repository
               and r["status"] == "completed" and r["conclusion"] == "success" for r in runs):
        return False
    return runs


def verified(response, sha, repository, trigger):
    runs = complete(response, sha, repository)
    return bool(runs) and max(runs, key=lambda r: (r["updated_at"], r["id"]))["id"] == trigger


if __name__ == "__main__":
    with open(sys.argv[1]) as source:
        ready = verified(json.load(source), os.environ.get("CANDIDATE") or os.environ["GITHUB_SHA"], os.environ["GITHUB_REPOSITORY"],
                         int(os.environ["TRIGGER_ID"]))
    print("ready=" + str(ready).lower())
