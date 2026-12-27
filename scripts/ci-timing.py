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


def catalog_version(run):
    prefix = "serverkraken/reusable-workflows/.github/workflows/"
    revisions = {ref["sha"] for ref in run.get("referenced_workflows", []) or []
                 if ref["path"].startswith(prefix) and ref.get("sha")}
    if not revisions and run.get("repository", {}).get("full_name") == "serverkraken/reusable-workflows":
        revisions.add(run["head_sha"])
    return ",".join(sorted(revisions)) or None


def milestones(run, jobs, gates):
    # The API records completed steps, not the timestamp of the first log line.
    errors = {"failure", "timed_out", "startup_failure", "action_required"}
    start = run["created_at"]
    def offset(item):
        return seconds(start, item.get("completed_at"))
    failures = [offset(item) for job in jobs for item in [job, *job.get("steps", [])]
                if item["conclusion"] in errors and offset(item) is not None]
    required = [job for job in jobs if job["name"] in gates]
    failed = [offset(job) for job in required if job["conclusion"] in errors]
    decision = None
    if failed and None not in failed:
        decision = min(failed)
    elif (gates and len(required) == len(set(gates))
          and all(job["conclusion"] == "success" and offset(job) is not None for job in required)):
        decision = max(map(offset, required))
    executed = [job for job in jobs if job["conclusion"] != "skipped" and job.get("started_at")]
    last = max(map(offset, executed)) if executed and all(offset(j) is not None for j in executed) else None
    return dict(first_failure_s=min(failures, default=None), decision_s=decision,
                last_job_s=last, gates=sorted(set(gates)),
                not_started=sum(not j["started_at"] and j["conclusion"] != "skipped" for j in jobs),
                cancelled_jobs=sum(j["conclusion"] == "cancelled" for j in jobs))


def unassigned(job):
    # Cancelled jobs can receive a timestamp while waiting for a runner.
    # Require explicit API evidence before discarding their duration.
    return (job["conclusion"] == "cancelled" and "runner_id" in job
            and job["runner_id"] in (0, None) and job.get("steps") == [])


def measure(run, jobs, prerequisites, gates=()):
    jobs = [dict(job, started_at=None) if unassigned(job) else job for job in jobs]
    by_name = {job["name"]: job for job in jobs}
    if len(by_name) != len(jobs):
        raise ValueError("ambiguous job names")
    rows = []
    for job in jobs:
        names = prerequisites.get(job["name"])
        deps = [by_name.get(n, {}).get("completed_at") for n in names or []]
        ready = max(deps) if deps and all(deps) else None
        start = job["started_at"]
        rows.append(dict(wait_until_start_s=seconds(job.get("created_at"), start),
                         steps=[dict(name=s["name"], result=s["conclusion"],
                                     elapsed_s=seconds(s.get("started_at"), s.get("completed_at")))
                                for s in job.get("steps", [])],
                         name=job["name"], created=job.get("created_at"), ready=ready,
                         start=start, end=job["completed_at"], conclusion=job["conclusion"],
                         after_dependencies_s=seconds(ready, start),
                         elapsed_s=seconds(start, job["completed_at"])))
    durations = [row["elapsed_s"] for job, row in zip(jobs, rows)
                 if job["conclusion"] != "skipped" and not unassigned(job)]
    complete = bool(durations) or any(unassigned(job) for job in jobs)
    key = by_name.get("test-package-key / guard", {}).get("started_at")
    keyless = by_name.get("test-package-keyless / guard", {}).get("started_at")
    gap = seconds(min(key, keyless), max(key, keyless)) if key and keyless else None
    return dict(catalog=catalog_version(run), **milestones(run, jobs, gates),
                repo=run.get("repository", {}).get("full_name"), workflow=run.get("path"),
                event=run.get("event"), attempts=run.get("run_attempt", 1),
                url=run["html_url"], sha=run["head_sha"], created=run["created_at"],
                result=run["conclusion"], elapsed_s=seconds(run["created_at"], run["updated_at"]),
                package_gap_s=gap,
                job_minutes=round(sum(durations)/60, 2) if complete and None not in durations else None,
                skipped=sum(j["conclusion"] == "skipped" for j in rows), jobs=rows)


def percentiles(values):
    values = sorted(v for v in values if v is not None)
    return dict(n=len(values), median=statistics.median(values) if values else None,
                p90=values[math.ceil(0.9*len(values))-1] if values else None)


def report(runs):
    completed = [r for r in runs if r["result"] == "success"]
    elapsed = sorted(r["elapsed_s"] for r in completed if r["elapsed_s"] is not None)
    return dict(count=len(runs), successes=len(completed), timed=len(elapsed),
                retries=sum(max(0, r.get("attempts", 1)-1) for r in runs),
                failures=sum(r["result"] == "failure" for r in runs),
                cancelled=sum(r["result"] == "cancelled" for r in runs),
                median_s=statistics.median(elapsed) if elapsed else None,
                p90_s=elapsed[math.ceil(0.9*len(elapsed))-1] if elapsed else None,
                first_failure_s=percentiles(r.get("first_failure_s") for r in runs if r["result"] == "failure"),
                decision_s=percentiles(r.get("decision_s") for r in completed),
                failed_decision_s=percentiles(r.get("decision_s") for r in runs if r["result"] == "failure"),
                last_job_s=percentiles(r.get("last_job_s") for r in completed),
                job_minutes=percentiles(r.get("job_minutes") for r in completed),
                runs=runs)


def collect(repo, run_id, prerequisites, gates=()):
    base = f"repos/{repo}/actions/runs/{run_id}/attempts/1"
    def api(path):
        return json.loads(subprocess.check_output(["gh", "api", "--paginate", "--slurp", path]))
    run = api(base)[0]
    run["run_attempt"] = api(base.rsplit("/attempts/", 1)[0])[0]["run_attempt"]
    pages = api(base + "/jobs?per_page=100")
    jobs = [job for page in pages for job in page["jobs"]]
    if len(jobs) != pages[0]["total_count"] or run["status"] != "completed":
        raise ValueError(f"{run_id} has incomplete first-attempt data")
    return measure(run, jobs, prerequisites, gates)


def grouped(samples):
    buckets = {}
    for run in samples:
        key = tuple(run[field] for field in ("repo", "workflow", "event", "phase", "scope", "cohort"))
        if any(not x for x in key):
            raise ValueError(f"missing comparison key {key}")
        key += (run.get("catalog") or "unknown", tuple(run.get("gates", [])))
        buckets.setdefault(key, []).append(run)
    return [dict(zip(("repo", "workflow", "event", "phase", "scope", "cohort", "catalog", "gates"), key),
                 small_sample=len(rows) < 20, **report(rows)) for key, rows in sorted(buckets.items())]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("run_ids", type=int, nargs="+")
    parser.add_argument("--phase", choices=["draft", "ready", "push", "manual"])
    parser.add_argument("--gate", action="append", default=[], help="Exact name of a binding job, repeat for each required check")
    parser.add_argument("--scope", help="Versioned check selection, e.g. full-v1")
    parser.add_argument("--cohort", choices=["before", "after"])
    parser.add_argument("--repo", default="serverkraken/reusable-workflows")
    parser.add_argument("--needs", type=json.loads, default={},
                        help='JSON map of job names to complete prerequisite name lists')
    args = parser.parse_args()
    labels = dict(phase=args.phase, scope=args.scope, cohort=args.cohort)
    if any(labels.values()) and not all(labels.values()):
        parser.error("--phase, --scope and --cohort must be supplied together")
    rows = [collect(args.repo, i, args.needs, args.gate) for i in dict.fromkeys(args.run_ids)]
    if not any(labels.values()) and len({(r["workflow"], r["event"], r["catalog"]) for r in rows}) != 1:
        parser.error("mixed workflows, events or catalog versions require explicit phase, scope and cohort")
    output = grouped([dict(**r, **labels) for r in rows]) if all(labels.values()) else report(rows)
    print(json.dumps(output, indent=2))
