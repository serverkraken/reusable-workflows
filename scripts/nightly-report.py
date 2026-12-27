#!/usr/bin/env python3
"""Separate deliberately red fixture jobs from regressions in the nightly suite."""

import json
import os
import re
import sys
from collections import defaultdict
from datetime import datetime
from pathlib import Path


def report(names, pages):
    env = os.environ
    run, attempt = int(env["RUN_ID"]), int(env["ATTEMPT"])
    url = f"{env['GITHUB_SERVER_URL']}/{env['GITHUB_REPOSITORY']}/actions/runs/{run}"
    started = datetime.fromisoformat(env["STARTED"])
    assertions = {name for name in names if name.startswith("assert-")}
    if (
        not assertions
        or "report-regressions" not in names
        or not all(re.fullmatch(r"[a-z0-9_-]+", name) for name in names)
    ):
        print("Invalid nightly job list.")
        return 1

    jobs = [job for page in pages for job in page["jobs"]]
    if (
        not jobs
        or any(page["total_count"] != len(jobs) for page in pages)
        or len({job["id"] for job in jobs}) != len(jobs)
    ):
        print("Incomplete or overlapping job pages.")
        return 1

    groups = defaultdict(list)
    for job in jobs:
        name = job["name"].split(" / ", 1)[0]
        if (
            job["run_id"] != run
            or job["run_attempt"] != attempt
            or job["head_sha"] != env["SOURCE"]
            or job["status"] != "completed"
            or name not in names
            or not isinstance(job["id"], int)
        ):
            print("Unexpected job or mismatched revision, run or attempt.")
            return 1
        groups[name].append(job)

    issues = []
    passed = failures = 0
    if env["CONCLUSION"] not in ("failure", "success"):
        issues.append("The source run did not finish normally.")
    for name in names:
        fixture = name.startswith("test-")
        if not groups[name]:
            issues.append(f"{name} · missing")
        elif not fixture and (
            len(groups[name]) != 1 or groups[name][0]["name"] != name
        ):
            issues.append(f"{name} · ambiguous control")
        else:
            for job in groups[name]:
                result = job["conclusion"]
                # GitHub can copy earlier successes into a partial rerun with
                # a new job ID and attempt number but the original start time.
                if result != "skipped" and (
                    not job["started_at"]
                    or datetime.fromisoformat(job["started_at"]) < started
                ):
                    result = "outside this attempt"
                if fixture and result in ("failure", "success", "skipped"):
                    failures += result == "failure"
                elif not fixture and result == "success":
                    passed += name in assertions
                else:
                    issues.append(f"[{name}]({url}/job/{job['id']}) · {result}")

    if not failures:
        issues.append("The negative suite did not produce any failing fixture jobs.")
    print(f"\n## {passed}/{len(assertions)} assertions passed")
    print(f"\nFixture job failures: {failures} · Reported problems: {len(issues)}")
    for issue in issues:
        print(f"- {issue}")
    return int(bool(issues))


if __name__ == "__main__":
    sys.exit(report(*(json.loads(Path(path).read_text()) for path in sys.argv[1:])))
