#!/usr/bin/env python3
"""tests/conventions/check-reusable-permissions.py

CI gate: a caller that grants `permissions:` to a reusable-workflow job must
grant at least what the called workflow declares.

WHY THIS EXISTS
---------------
Grant too little and GitHub does not fail the job — it refuses the ENTIRE
workflow run at startup:

    conclusion: startup_failure

with no job, no log, no annotation and nothing in the Actions UI that names
the cause. `actionlint` does not catch it either, because both files are valid
on their own; the defect only exists in the RELATION between them.

Measured on runs 33074131069 and 33074876898: the nightly called
`goreleaser.yml` with

    permissions:
      contents: write

while `goreleaser.yml` declares `contents: write` AND `packages: write`. Every
one of the nightly's 51 jobs stopped existing because of one missing line.

It is easy to get wrong precisely because it usually works: `self-ci.yml` grants
`contents: write` to `version-badges.yml`, which declares exactly that. The two
sets match by luck of the atom, not by any rule the author had to follow.

WHAT IS ENFORCED
----------------
R1  For every job with `uses: ./.github/workflows/<x>.yml` that ALSO declares
    `permissions:`, every scope `<x>.yml` needs must be granted at least as
    strongly. The need is the UNION of `<x>.yml`'s workflow-level block and
    ALL its job-level blocks (GitHub checks statically: a job block the caller
    does not cover aborts the run even if the job would be skipped).
    Order is `none` < `read` < `write`.

    A job that omits `permissions:` is NOT checked by R1: it inherits the
    caller workflow's defaults, which is a different (and legitimate) choice.
    R2 withdraws that choice for docker-build.yml.

R2  A job calling `docker-build.yml` (local or `owner/repo/.github/workflows/
    docker-build.yml@ref`) without `permissions:` is an error. Every caller
    states its own rights.

R3  A job calling `docker-build.yml` must grant `id-token: write`, unless it
    sets BOTH `sign: false` and `attest: false` as literals. A value from an
    expression (`${{ inputs.sign }}`) or a missing input counts as signing.

R4  The block of a docker-build.yml caller may hold only `contents: read`,
    `packages: write`, `id-token: write` and `pull-requests: write` (or a weaker
    level of those). The jobs `sign` and `id-token-check` carry no block of their
    own and inherit whatever the caller grants, so this ceiling is the only cap
    left on them.

R2, R3 and R4 apply to the catalog workflows and to the rendered goldens
(`tests/fixtures/onboard/*/expected/.github/workflows/*.yml`).

The single exception to R3 (N4): a comment line `# gate: expects-missing-id-token`
directly above the job, only in failure-paths-nightly.yml (a test that proves
the call WITHOUT id-token fails). The marker anywhere else is itself an error,
and so is a stale one: in failure-paths-nightly.yml it must sit above a
docker-build.yml call that really violates R3.

R1 is unaffected by the id-token split: since `docker-build.yml` carries no
workflow block and its jobs `sign` and `id-token-check` carry none either, the
union holds no `id-token`. A caller without it passes R1; R3 alone decides
whether the call may sign.
"""
import re
import sys
from pathlib import Path

WF = Path(".github/workflows")
GOLDEN_GLOB = "tests/fixtures/onboard/*/expected/.github/workflows/*.yml"
RANK = {"none": 0, "read": 1, "write": 2}
JOB_RE = re.compile(r"^  ([A-Za-z0-9_-]+):\s*$")
USES_RE = re.compile(r"^    uses:\s*(\S+)\s*(#.*)?$")
LOCAL_RE = re.compile(r"^\./\.github/workflows/([A-Za-z0-9._-]+)$")
DOCKER_BUILD_RE = re.compile(
    r"^(\./|[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/)\.github/workflows/docker-build\.yml(@\S+)?$")
FALSE_RE = r"^      {key}:\s*['\"]?false['\"]?\s*(#.*)?$"
DOCKER_CEILING = {"contents": "read", "packages": "write", "id-token": "write",
                  "pull-requests": "write"}
MARKER = "# gate: expects-missing-id-token"
MARKER_FILE = "failure-paths-nightly.yml"


def block_at(lines, i, indent, end):
    """Parse the `scope: level` entries of a block whose key sits on line i."""
    pad = " " * indent
    out = {}
    for j in range(i + 1, end):
        m = re.match(rf"^{pad}([a-z-]+):\s*([a-z]+)\s*(#.*)?$", lines[j])
        if not m:
            if lines[j].startswith(pad) or not lines[j].strip():
                continue      # comment or blank inside the block
            break
        out[m.group(1)] = m.group(2)
    return out


def split_jobs(lines):
    """[(name, start, end)] of the jobs below `jobs:`; [] without that key."""
    if "jobs:" not in lines:
        return []
    start = lines.index("jobs:")
    marks = [(i, m.group(1)) for i in range(start + 1, len(lines))
             if (m := JOB_RE.match(lines[i]))]
    marks.append((len(lines), None))
    return [(name, s, e) for (s, name), (e, _) in zip(marks, marks[1:])]


def granted_permissions(lines, start, end):
    """Job-level `permissions:` of a job, or None when absent."""
    for i in range(start, end):
        if lines[i] == "    permissions:":
            return block_at(lines, i, 6, end)
    return None


def needed_permissions(path: Path):
    """Union of the workflow-level block and every job-level block (R1)."""
    lines = path.read_text().split("\n")
    need = {}
    blocks = []
    if "permissions:" in lines:
        i = lines.index("permissions:")
        blocks.append(block_at(lines, i, 2, len(lines)))
    for _, s, e in split_jobs(lines):
        g = granted_permissions(lines, s, e)
        if g:
            blocks.append(g)
    for b in blocks:
        for scope, level in b.items():
            if RANK.get(level, 0) > RANK.get(need.get(scope, "none"), 0):
                need[scope] = level
    return need


def is_literal_false(lines, s, e, key):
    rx = re.compile(FALSE_RE.format(key=key))
    return any(rx.match(lines[i]) for i in range(s, e))


def check_file(path, lines, failures, golden):
    """Returns the number of caller jobs examined."""
    checked = 0
    for name, s, e in split_jobs(lines):
        marked = s > 0 and lines[s - 1].strip() == MARKER
        if marked and (golden or path.name != MARKER_FILE):
            failures.append(
                f"{path}:{s + 1} job `{name}` carries `{MARKER}`, which is only "
                f"allowed in {MARKER_FILE}")
        uses = next((m.group(1) for i in range(s, e)
                     if (m := USES_RE.match(lines[i]))), None)
        grants = granted_permissions(lines, s, e) if uses else None
        docker = uses is not None and DOCKER_BUILD_RE.match(uses) is not None
        local = LOCAL_RE.match(uses) if uses else None
        # R3 verletzt: signierender Aufruf ohne `id-token: write`.
        r3_violated = docker and grants is not None \
            and grants.get("id-token") != "write" and not (
                is_literal_false(lines, s, e, "sign")
                and is_literal_false(lines, s, e, "attest"))
        counts = marked and not golden and path.name == MARKER_FILE

        if counts and not r3_violated and not (docker and grants is None):
            # Veraltete Markierung: der Fehlerpfad-Test, den sie freistellt,
            # verletzt R3 gar nicht mehr und wuerde nicht mehr scheitern.
            failures.append(
                f"{path}:{s + 1} job `{name}` carries `{MARKER}`, but R3 is not "
                f"violated there (no docker-build.yml call without `id-token: "
                f"write` that signs) — remove the stale marker")

        if uses is None:
            continue

        if docker:
            checked += 1
            if grants is None:
                failures.append(
                    f"{path}:{s + 1} job `{name}` calls docker-build.yml with no "
                    f"permissions: block (R2) — every caller states its own rights")
            else:
                for scope, level in sorted(grants.items()):
                    if RANK.get(level, 0) > RANK.get(DOCKER_CEILING.get(scope, "none"), 0):
                        failures.append(
                            f"{path}:{s + 1} job `{name}` calls docker-build.yml and "
                            f"grants `{scope}: {level}` (R4) — only contents: read, "
                            f"packages: write, id-token: write and pull-requests: "
                            f"write are allowed; sign and id-token-check inherit them")
            if grants is not None and r3_violated and not counts:
                failures.append(
                    f"{path}:{s + 1} job `{name}` calls docker-build.yml without "
                    f"`id-token: write` (R3) — only `sign: false` and `attest: "
                    f"false` as literals may omit it")

        if golden or grants is None or not local:
            continue
        target = WF / local.group(1)
        if not target.exists():
            continue
        if not docker:
            checked += 1
        for scope, level in sorted(needed_permissions(target).items()):
            have = grants.get(scope, "none")
            if RANK.get(have, 0) < RANK.get(level, 0):
                failures.append(
                    f"{path}:{s + 1} job `{name}` calls {local.group(1)} and "
                    f"grants `{scope}: {have}`, but {local.group(1)} needs "
                    f"`{scope}: {level}` — the whole RUN fails at startup")
    return checked


def main() -> int:
    failures = []
    checked = 0

    for path in sorted(WF.glob("*.yml")):
        checked += check_file(path, path.read_text().split("\n"), failures, False)
    for path in sorted(Path().glob(GOLDEN_GLOB)):
        checked += check_file(path, path.read_text().split("\n"), failures, True)

    if failures:
        print("reusable-workflow permission grants wrong:\n", file=sys.stderr)
        for f in failures:
            print(f"  - {f}", file=sys.stderr)
        print(f"\n{len(failures)} problem(s). Too narrow a grant does not fail "
              f"the job — it aborts the entire run with `startup_failure` and no "
              f"annotation. See the header of {__file__}.", file=sys.stderr)
        return 1

    print(f"reusable permissions: {checked} caller job(s) checked, all sufficient.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
