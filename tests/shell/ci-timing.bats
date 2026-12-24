#!/usr/bin/env bats

@test "timings keep unknown prerequisites, gaps and missing or impossible intervals separate" {
  python3 -B - <<'PY'
import runpy
tools = runpy.run_path("scripts/ci-timing.py")
def t(n):
    return f"2026-12-24T05:30:{n:02d}Z" if n is not None else None
def job(name,start,end,result="success"):
    return dict(name=name, created_at=t(0), started_at=t(start), completed_at=t(end), conclusion=result)
run = dict(html_url="link", head_sha="sha", created_at=t(0), updated_at=t(40), conclusion="success")
jobs = [job("test-package-keyless / guard",2,4),job("test-package-key / guard",5,15),
        job("merge", 20,30),job("n/a",10,10,"skipped")]
deps = {"merge":[j["name"] for j in jobs[:2]], jobs[0]["name"]:["unknown"]}
r = tools["measure"](run,jobs,deps)
assert r["job_minutes"] == 0.37 and r["skipped"] == 1 and r["package_gap_s"] == 3
assert r["jobs"][2]["ready"] == t(15) and r["jobs"][2]["after_dependencies_s"] == 5
assert r["jobs"][0]["after_dependencies_s"] is None
jobs[0]["started_at"] = None
r = tools["measure"](run,jobs,deps)
assert r["job_minutes"] is None and r["package_gap_s"] is None
assert tools["seconds"](t(2),t(1)) is None
PY
}

@test "report does not mix failed, cancelled or incomplete runs into successful percentiles" {
  python3 -B - <<'PY'
import runpy
report = runpy.run_path("scripts/ci-timing.py")["report"]
runs = [dict(result="success",elapsed_s=i) for i in [*range(1,11),None]]
runs.extend(dict(result=status,elapsed_s=100) for status in ("failure","cancelled"))
r = report(runs)
assert (r["count"],r["timed"],r["successes"],r["failures"],r["cancelled"]) == (13,10,11,1,1)
assert r["median_s"] == 5.5 and r["p90_s"] == 9
assert report([])["median_s"] is None
PY
}
