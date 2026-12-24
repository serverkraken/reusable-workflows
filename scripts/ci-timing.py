#!/usr/bin/env python3
"""Read first-attempt timings for comparable workflow runs via gh api."""
import argparse
import json
import math
import statistics
import subprocess
from datetime import datetime


def seconds(start, end):
    if not start or not end:
        return None
    delta = (datetime.fromisoformat(end.replace("Z", "+00:00"))
             - datetime.fromisoformat(start.replace("Z", "+00:00"))).total_seconds()
    return int(delta) if delta >= 0 else None


def measure(run, jobs, prerequisites):
    by_name = {job["name"]: job for job in jobs}
    if len(by_name) != len(jobs):
        raise ValueError("ambiguous job names")
    rows = []
    for job in jobs:
        names = prerequisites.get(job["name"])
        deps = [by_name.get(n, {}).get("completed_at") for n in names or []]
        ready = max(deps) if deps and all(deps) else None
        start = job["started_at"]
        rows.append(dict(name=job["name"], created=job.get("created_at"), ready=ready,
                         start=start, end=job["completed_at"], conclusion=job["conclusion"],
                         after_dependencies_s=seconds(ready, start),
                         elapsed_s=seconds(start, job["completed_at"])))
    durations = [j["elapsed_s"] for j in rows if j["conclusion"] != "skipped"]
    key = by_name.get("test-package-key / guard", {}).get("started_at")
    keyless = by_name.get("test-package-keyless / guard", {}).get("started_at")
    gap = seconds(min(key, keyless), max(key, keyless)) if key and keyless else None
    return dict(url=run["html_url"], sha=run["head_sha"], created=run["created_at"],
                result=run["conclusion"], elapsed_s=seconds(run["created_at"], run["updated_at"]),
                package_gap_s=gap,
                job_minutes=round(sum(durations)/60, 2) if durations and None not in durations else None,
                skipped=sum(j["conclusion"] == "skipped" for j in rows), jobs=rows)


def report(runs):
    completed = [r for r in runs if r["result"] == "success"]
    elapsed = sorted(r["elapsed_s"] for r in completed if r["elapsed_s"] is not None)
    return dict(count=len(runs), successes=len(completed), timed=len(elapsed),
                failures=sum(r["result"] == "failure" for r in runs),
                cancelled=sum(r["result"] == "cancelled" for r in runs),
                median_s=statistics.median(elapsed) if elapsed else None,
                p90_s=elapsed[math.ceil(0.9*len(elapsed))-1] if elapsed else None,
                runs=runs)


def collect(repo, run_id, prerequisites):
    base = f"repos/{repo}/actions/runs/{run_id}/attempts/1"
    def api(path):
        return json.loads(subprocess.check_output(["gh", "api", "--paginate", "--slurp", path]))
    run = api(base)[0]
    pages = api(base + "/jobs?per_page=100")
    jobs = [job for page in pages for job in page["jobs"]]
    if len(jobs) != pages[0]["total_count"] or run["status"] != "completed":
        raise ValueError(f"{run_id} has incomplete first-attempt data")
    return measure(run, jobs, prerequisites)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_ids", type=int, nargs="+")
    parser.add_argument("--repo", default="serverkraken/reusable-workflows")
    parser.add_argument("--needs", type=json.loads, default={},
                        help='JSON map of job names to complete prerequisite name lists')
    args = parser.parse_args()
    print(json.dumps(report([collect(args.repo, i, args.needs) for i in args.run_ids]), indent=2))
