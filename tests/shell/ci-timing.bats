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

@test "observations separate phase, scope, retries and unknown status app bindings" {
  python3 -B - <<'PY'
import runpy
tools = runpy.run_path("scripts/ci-timing.py")
base = dict(result="success", elapsed_s=10, attempts=2, repo="a", workflow="ci",
            event="pull_request", phase="draft", scope="v1", cohort="before")
groups = tools["grouped"]([base, dict(base, phase="ready"), dict(base, scope="v2"),
                           dict(base, cohort="after")])
assert len(groups) == 4 and all(g["small_sample"] and g["retries"] == 1 for g in groups)
compare = runpy.run_path("scripts/adopter-checks.py")["compare"]
required = [dict(name="checks",app_id=1),dict(name="old",app_id=2)]
observed = [dict(name="checks",app_id=None),dict(name="extra",app_id=3)]
out = compare(required, observed)
assert out["app_unknown"] == ["checks"] and not out["app_conflicts"]
assert out["required_unobserved"] == ["old"] and out["observed_optional"] == ["extra"]
observed[0]["app_id"] = 4
assert compare(required, observed)["app_conflicts"] == required[:1]
PY
}

@test "first failed step, binding decision, last job and retries are different milestones" {
  python3 -B - <<'PY'
import runpy
tools = runpy.run_path("scripts/ci-timing.py")
def t(n):
    return f"2026-12-24T05:30:{n:02d}Z"
def job(name, end, result="success"):
    return dict(name=name, started_at=t(1), completed_at=t(end), conclusion=result)
run = dict(html_url="link", head_sha="sha", created_at=t(0), updated_at=t(40), conclusion="failure",
           referenced_workflows=[dict(path="serverkraken/reusable-workflows/.github/workflows/image-check.yml@v5",sha="resolved")])
jobs=[job("scan",12,"failure"),job("gate",17,"failure"),job("cleanup",34),job("cancel",22,"cancelled")]
jobs[0]["steps"]=[job("Trivy",5,"failure")]
jobs[3]["started_at"]=None
m=tools["measure"](run,jobs,{},["gate"])
assert (m["first_failure_s"],m["decision_s"],m["last_job_s"],m["elapsed_s"]) == (5,17,34,40)
assert m["not_started"] == m["cancelled_jobs"] == 1
assert m["catalog"] == "resolved"
assert tools["report"]([m])["failed_decision_s"]["median"] == 17
jobs[1]["conclusion"]="success"
for gates in ([],["gate","absent"],["cancel"]):
    assert tools["measure"](run,jobs,{},gates)["decision_s"] is None
assert tools["measure"](run,jobs,{},["cleanup","gate"])["decision_s"] == 34
sample=dict(m,repo="a",workflow="ci",event="pull_request",phase="ready",scope="v1",cohort="before")
assert len(tools["grouped"]([sample,dict(sample,catalog="other"),dict(sample,gates=["other"])])) == 3
PY
}

@test "an intended app binding needs an observed successful producer and a matching rule" {
  python3 -B - <<'PY'
import runpy
compare = runpy.run_path("scripts/adopter-checks.py")["compare"]
rules = [dict(name="lab",app_id=1),dict(name="unbound",app_id=-1),dict(name="missing",app_id=1)]
checks = [dict(name="lab",app_id=1,result="success"),dict(name="unbound",app_id=1,result="skipped"),
          dict(name="image",app_id=1,result="success"),dict(name="wrong",app_id=2,result="success")]
items = compare(rules,checks,dict.fromkeys(["lab","unbound","missing","image","wrong"],1))["expected"]
by_name = {row["name"]:row for row in items}
assert by_name["lab"]["bound"] and by_name["lab"]["passed"]
assert by_name["unbound"]["required"] and not by_name["unbound"]["bound"] and not by_name["unbound"]["passed"]
assert by_name["missing"]["bound"] and not by_name["missing"]["observed"]
assert by_name["image"]["passed"] and not by_name["image"]["required"]
assert not by_name["wrong"]["observed"] and by_name["wrong"]["observed_apps"] == [2]
PY
}

@test "GitHub can timestamp cancelled jobs that never got a runner" {
  python3 -B - <<'PY'
import runpy
measure = runpy.run_path("scripts/ci-timing.py")["measure"]
start, end = "2026-12-27T14:07:09Z", "2026-12-27T14:41:10Z"
run = dict(html_url="link", head_sha="sha", created_at=start, updated_at=end, conclusion="cancelled")
jobs = [dict(name=name, started_at=start, completed_at=end, conclusion="cancelled",
             runner_id=runner, steps=[]) for name, runner in [("container",0),("frontend",None)]]
m = measure(run,jobs,{})
assert m["not_started"] == m["cancelled_jobs"] == 2, m
assert m["job_minutes"] == 0 and m["last_job_s"] is None
assert all(j["elapsed_s"] is None and j["start"] is None for j in m["jobs"])
jobs[0]["runner_id"] = 42
jobs[0]["completed_at"] = "2026-12-27T14:08:09Z"
m = measure(run,jobs,{})
assert m["not_started"] == 1 and m["last_job_s"] == 60 and m["job_minutes"] == 1
jobs[0]["runner_id"] = None
jobs[0]["steps"] = [dict(name="checkout", conclusion="cancelled", started_at=start, completed_at=end)]
assert measure(run,jobs,{})["not_started"] == 1
del jobs[1]["runner_id"]
assert measure(run,jobs,{})["not_started"] == 0
PY
}
