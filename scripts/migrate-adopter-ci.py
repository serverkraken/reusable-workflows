#!/usr/bin/env python3
"""Emit a reviewable diff for existing hand-maintained catalog callers.

Only supported thin caller layouts are accepted. No writes or GitHub API calls.
Generated callers must go through onboarding instead.
"""

import argparse
import difflib
import json
import re
import subprocess
import sys
from pathlib import Path


def require(condition, reason="unsupported caller layout"):
    if not condition:
        raise ValueError(reason)


PREFIX = "serverkraken/reusable-workflows/.github/workflows/"
NEW = None
GROUP = """concurrency:
  group: sk-ci-${{ github.event_name }}-${{ github.event.pull_request.number || github.run_id }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

"""


def load(s):
    return json.loads(
        subprocess.check_output(
            ["yq", "-o=json", '(.. | select(tag == "!!bool")) |= to_string', "-"],
            input=s,
            text=True,
        )
    )


def atom(j):
    u = j.get("uses", "")
    return u[len(PREFIX) :].split("@")[0] if u.startswith(PREFIX) else ""


def pin(j):
    value = j["uses"].split("@")[-1]
    if re.fullmatch("[a-f0-9]{40}", value):
        if not NEW:
            raise ValueError("use --release-sha for an immutable caller")
        return NEW
    if value not in ("v4", "v5"):
        raise ValueError("unexpected pin " + value)
    return "v5"


def jobedit(s, key, fn):
    pat = "(?ms)^  " + re.escape(key) + r": *\n.*?(?=\n  [^ \n]|\Z)"
    out, n = re.subn(pat, lambda m: fn(m[0]), s)
    require(n == 1, ("layout", key))
    return out


def addwith(body, k, v):
    if re.search("(?m)^      " + k + ":", body):
        return re.sub(
            "(?m)^      " + k + ":.*$", lambda m: "      " + k + ": " + v, body
        )
    if "\n    with:\n" not in body:
        return re.sub(
            r"(?m)^    uses: .*$",
            lambda m: m[0] + "\n    with:\n      " + k + ": " + v,
            body,
        )
    return body.replace("\n    with:\n", "\n    with:\n      " + k + ": " + v + "\n", 1)


def upgrade(body, j):
    return re.sub(
        "(?m)^    uses: " + re.escape(j["uses"]) + r"(?: +# v[0-9.]+)?$",
        lambda m: "    uses: " + PREFIX + atom(j) + "@" + pin(j),
        body,
    )


def addneeds(body, job, needs):
    prior = job.get("needs", [])
    prior = prior if isinstance(prior, list) else [prior]
    n = list(dict.fromkeys(prior + needs))
    return re.sub(
        r"(?m)^    needs:.*(?:\n      - .*)*$",
        lambda m: "    needs: [" + ", ".join(n) + "]",
        body,
    )


def migrate(path, source, release, branch):
    w = load(source)
    s = source
    jobs = w["jobs"]
    if path.stem == "ci":
        if "pull_request" in w["on"] and "concurrency" not in w:
            # A queued always() job can hold the PR group after cancellation.
            # Only change the known same-repository comment job. Never disable
            # cleanup or silently skip a required check in an unknown caller.
            report_if = "${{ always() && github.event.pull_request.head.repo.full_name == github.repository }}"
            for name, job in jobs.items():
                condition = job.get("if", "")
                if not re.search(r"\balways\s*\(", condition, re.I):
                    continue
                require(
                    name == "bericht" and condition == report_if,
                    f"review cancellation of {name} before adding PR concurrency",
                )
                updated = report_if.replace("always()", "always() && !cancelled()")
                s = jobedit(s, name, lambda body: body.replace(report_if, updated, 1))
                require(load(s)["jobs"][name]["if"] == updated, "unexpected report layout")
            s = s.replace("\njobs:\n", "\n" + GROUP + "jobs:\n", 1)
        if release:
            require(w["name"] == "ci")
        if release and "push" not in w["on"]:
            # A formerly PR-only key such as ci-${{ github.ref }} would
            # coalesce all pushes to main, even with cancellation disabled.
            if "concurrency" in w:
                old = """concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true
"""
                require(s.count(old) == 1, "review custom concurrency before adding push")
                s = s.replace(old, GROUP.rstrip() + "\n", 1)
            s = s.replace(
                "\non:\n",
                "\non:\n  push:\n    branches: [" + json.dumps(branch) + "]\n",
                1,
            )
    final = path.stem == "release" and release
    scans = {}
    components = {}
    if final:
        require(set(w["on"]) <= {"push", "workflow_run", "workflow_dispatch"})
        if "promote" in jobs:
            if "workflow_run" in w["on"] and all(
                j["with"].get("defer_publication") == "true"
                for j in jobs.values()
                if atom(j) == "docker-build.yml"
            ):
                old = "github.event.workflow_run.head_sha == github.sha"
                if old not in source:
                    return source
                job = jobs["release-please"]
                require(atom(job) == "semantic-release.yml" and job["uses"].endswith("@v5"),
                        "update the immutable release pin first")
                require(old in job.get("if", "") and source.count(old) == 1
                        and "github.event.workflow_run.head_repository.full_name == github.repository" in job["if"]
                        and "github.event.workflow_run.event == 'push'" in job["if"]
                        and "github.event.workflow_run.conclusion == 'success'" in job["if"]
                        and w["on"]["workflow_run"]["branches"] == [branch],
                        "review custom release guard")
                require(all(j.get("with", {}).get("ref") for j in jobs.values()
                            if atom(j) == "docker-build.yml"), "missing release ref")
                updated = source.replace(old, "github.event.workflow_run.head_branch == github.event.repository.default_branch")
                require("github.sha" not in updated, "review downstream use of github.sha")
                return updated
            raise ValueError("partially migrated release")
        require(atom(jobs["release-please"]) == "semantic-release.yml")
        require(w["on"]["push"]["branches"] == [branch])
        s, n = re.subn(
            r"(?m)^  push: *\n    branches:.*$",
            "  workflow_run:\n    workflows: [ci]\n    types: [completed]\n    branches: ["
            + json.dumps(branch)
            + "]",
            s,
        )
        require(n == 1)

        def admission(body):
            j = jobs["release-please"]
            body = upgrade(body, j)
            guard = """(github.event_name == 'workflow_run' &&
       github.event.workflow_run.event == 'push' &&
       github.event.workflow_run.head_repository.full_name == github.repository &&
       github.event.workflow_run.head_branch == github.event.repository.default_branch &&
       github.event.workflow_run.conclusion == 'success')"""
            if "workflow_dispatch" not in w["on"]:
                require("if" not in j, "custom release guard")
            if "workflow_dispatch" in w["on"]:
                guard += " ||\n      (github.event_name == 'workflow_dispatch' && github.ref_name == github.event.repository.default_branch)"
                if j.get("if"):
                    guard = "(" + guard + ") &&\n      (" + j["if"] + ")"
                    body = re.sub("(?m)^    if: .*\\n", "", body)
                body = addwith(
                    body,
                    "release_pr_only",
                    "${{ github.event_name == 'workflow_dispatch' }}",
                )
            return body.replace(
                "  release-please:\n",
                "  release-please:\n    if: >-\n      " + guard + "\n",
                1,
            )

        s = jobedit(s, "release-please", admission)
    builds = {k: j for k, j in jobs.items() if atom(j) == "docker-build.yml"}
    for scan, j in jobs.items():
        if atom(j) != "trivy-image.yml" or not builds:
            continue
        matched = re.fullmatch(
            r"\$\{\{\s*needs\.([\w-]+)\.outputs\.(?:image_ref|digest_ref)\s*\}\}",
            j["with"]["image_ref"],
        )
        require(matched and matched[1] in builds)
        require(matched[1] not in scans)
        scans[matched[1]] = scan
    for b, j in builds.items():
        scan = scans.get(b)
        if scan is None and not final:
            continue
        if (
            not final
            and j["with"].get("platforms")
            and j["with"].get("platforms") == jobs[scan]["with"].get("platforms")
            and ("*platforms-" + b) in s
        ):
            continue
        platforms = j["with"].get("platforms", "linux/amd64,linux/arm64")
        require(
            platforms in ("linux/amd64,linux/arm64", "linux/amd64", "linux/arm64"),
            platforms,
        )
        anchor = "platforms-" + b

        def build(body, j=j, b=b, anchor=anchor, platforms=platforms):
            body = addwith(
                body, "platforms", "&" + anchor + " " + json.dumps(platforms)
            )
            if final:
                body = upgrade(body, j)
                body = addwith(body, "defer_publication", "true")
                if "ref" in j["with"]:
                    require("tag_name" in j["with"]["ref"] or "workflow_run.head_sha" in j["with"]["ref"],
                            "review custom image source")
                    body = re.sub(r"(?m)^      ref: .+$", '      ref: "${{ github.event.workflow_run.head_sha }}"', body)
                else:
                    body = addwith(body, "ref", '"${{ github.event.workflow_run.head_sha }}"')
                if "permissions" not in j:
                    body = body.replace(
                        "  " + b + ":\n",
                        "  "
                        + b
                        + ":\n    permissions: {contents: read, packages: write, id-token: write, pull-requests: write}\n",
                        1,
                    )
            return body

        s = jobedit(s, b, build)
        if scan:

            def check(body, scan=scan, anchor=anchor):
                if final:
                    body = upgrade(body, jobs[scan])
                    if jobs[scan]["with"].get("fail_on_findings") == "false":
                        body = addwith(body, "fail_on_findings", "true")
                return addwith(body, "platforms", "*" + anchor)

            s = jobedit(s, scan, check)
        else:
            require(b == "docker-build" and len(builds) == 1 and "scan" not in jobs)
            scans[b] = "scan"
            s += """
  scan:
    needs: [docker-build]
    uses: serverkraken/reusable-workflows/.github/workflows/trivy-image.yml@v5
    permissions: {contents: read, packages: read, actions: read, security-events: write}
    secrets: inherit
    with:
      image_ref: ${{ needs.docker-build.outputs.image_ref }}
      platforms: *platforms-docker-build
""".replace("trivy-image.yml@v5", "trivy-image.yml@" + pin(j))
        if final:
            match = re.search(r"paths_released\), '([^']+)'\)", j["if"])
            if not match:
                require("release_created == 'true'" in j["if"])
            components[b] = match[1] if match else "."
            if "image_pins:" in s:
                s = s.replace(
                    "${{ needs." + b + ".outputs.image_ref }}@",
                    "ghcr.io/"
                    + j["with"]["image_name"]
                    + ":${{ needs."
                    + b
                    + ".outputs.tag }}@",
                )
    if final:
        require(set(builds) == set(scans))
        if "client-ready" in jobs:
            raise ValueError(
                "coordinate separate client and integration gates before migrating"
            )
        if "meta" in jobs and "needs" not in jobs["meta"]:
            s = jobedit(
                s,
                "meta",
                lambda body: body.replace(
                    "  meta:\n",
                    "  meta:\n    needs: [release-please]\n    if: needs.release-please.outputs.release_created == 'true'\n",
                    1,
                ),
            )
        extra = ["smoke"] if "smoke" in jobs else []
        ids = ["release-please", *builds, *scans.values(), *extra]
        guard = "always() && !cancelled() && needs.release-please.result == 'success'"
        guard += " && (needs.release-please.outputs.release_created == 'true' || (needs.release-please.outputs.paths_released != '' && needs.release-please.outputs.paths_released != '[]'))"
        if extra:
            guard += " && needs.smoke.result == 'success'"
        custom = {
            k: v for k, v in scans.items() if re.sub("^docker-build", "scan", k) != v
        }
        s += (
            """
  promote:
    needs: ["""
            + ", ".join(ids)
            + """]
    if: """
            + guard
            + """
    uses: """
            + PREFIX
            + "docker-promote.yml@"
            + pin(next(iter(builds.values())))
            + """
    permissions: {contents: read, packages: write}
    with:
      expected_sha: ${{ github.event.workflow_run.head_sha }}
      results: ${{ toJSON(needs) }}
      components: '"""
            + json.dumps(components, separators=(",", ":"))
            + "'\n"
        )
        if custom:
            s += (
                "      scan_jobs: '" + json.dumps(custom, separators=(",", ":")) + "'\n"
            )
        for k, j in jobs.items():
            if atom(j) in (
                "helm-publish.yml",
                "chart-image-bump.yml",
                "version-badges.yml",
            ) or k in ("chart", "chart-image-pins", "pin-images", "version-badges"):
                s = jobedit(s, k, lambda body, j=j: addneeds(body, j, ["promote"]))
                if "always()" in str(j.get("if", "")) or "!failure()" in str(
                    j.get("if", "")
                ):
                    predicate = (
                        "always()" if "always()" in str(j["if"]) else "!failure()"
                    )
                    s = jobedit(
                        s,
                        k,
                        lambda body, predicate=predicate: body.replace(
                            predicate,
                            predicate + " && needs.promote.result == 'success'",
                            1,
                        ),
                    )
    w2 = load(s)
    if path.stem == "ci" and release:
        push = w2["on"].get("push")
        require(push == {"branches": [branch]}, "incomplete main workflow")
    if path.stem == "ci" and "pull_request" in w["on"]:
        require("concurrency" in w2, "cannot insert concurrency")
    for bid, sid in scans.items():
        new_build = w2["jobs"][bid]
        new_scan = w2["jobs"][sid]
        require(new_build["with"]["platforms"] == new_scan["with"]["platforms"])
        if final:
            require(new_build["uses"].endswith("@" + pin(jobs[bid])))
            require(new_scan["uses"].endswith("@" + pin(jobs.get(sid, jobs[bid]))))
            require(
                new_scan["with"].get("fail_on_findings", "true") == "true",
                "scan must block findings",
            )
    if final:
        require(
            w2["jobs"]["release-please"]["uses"].endswith(
                "@" + pin(jobs["release-please"])
            )
        )
        require(
            "github.event.workflow_run.head_branch == github.event.repository.default_branch"
            in w2["jobs"]["release-please"]["if"]
        )
        require(atom(w2["jobs"]["promote"]) == "docker-promote.yml")

    require(set(w2["jobs"]) >= set(jobs))
    if final:
        for b in builds:
            require(w2["jobs"][b]["with"]["defer_publication"] == "true")
    if final:
        require(
            "push" not in w2["on"] and w2["on"]["workflow_run"]["workflows"] == ["ci"]
        )
        for key, j in jobs.items():
            if atom(j) in (
                "helm-publish.yml",
                "chart-image-bump.yml",
                "version-badges.yml",
            ) or key in ("pin-images", "chart", "chart-image-pins", "version-badges"):
                require("promote" in w2["jobs"][key].get("needs", []))
    return s


def plan(root, branch):
    base = root / ".github/workflows"
    require(
        re.fullmatch(r"[a-zA-Z0-9_.-]+", branch),
        "expected a simple default branch name",
    )
    paths = sorted(base.glob("*.y*ml"))
    require(
        paths
        and not any(
            p.resolve().parent != root.resolve() / ".github/workflows" or p.is_symlink()
            for p in paths
        ),
        "expected regular workflow files",
    )
    sources = {p: p.read_text() for p in paths}
    release = any(
        p.stem == "release" and PREFIX + "docker-build.yml" in raw
        for p, raw in sources.items()
    )
    if release:
        require(
            any(p.stem == "ci" and PREFIX in raw for p, raw in sources.items()),
            "no catalog CI to guard release",
        )
    changes = []
    for p, raw in sources.items():
        if PREFIX not in raw:
            continue
        new = migrate(p, raw, release, branch)
        if raw == new:
            continue
        rel = str(p.relative_to(root))
        require(raw.endswith("\n"), "missing final newline " + rel)
        changes.extend(
            difflib.unified_diff(
                raw.splitlines(True), new.splitlines(True), "a/" + rel, "b/" + rel
            )
        )
    return "".join(changes)


def main():
    global NEW
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("checkout", type=Path)
    parser.add_argument("--branch", default="main")
    parser.add_argument(
        "--release-sha", help="verified stable v5 commit for SHA-pinned callers"
    )
    args = parser.parse_args()
    NEW = args.release_sha
    if NEW and not re.fullmatch("[a-f0-9]{40}", NEW):
        parser.error("release SHA must be 40 lowercase hex digits")
    try:
        sys.stdout.write(plan(args.checkout, args.branch))
    except (
        OSError,
        ValueError,
        TypeError,
        KeyError,
        AttributeError,
        subprocess.CalledProcessError,
    ) as e:
        sys.exit(f"Review this caller manually. No patch emitted ({e})")


if __name__ == "__main__":
    main()
