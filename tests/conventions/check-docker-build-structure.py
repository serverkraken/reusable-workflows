#!/usr/bin/env python3
"""tests/conventions/check-docker-build-structure.py

CI gate: die Jobfolge von docker-build.yml haelt die Veroeffentlichungsregeln.

WARUM ES DAS GIBT
-----------------
Seit V10c Stufe B traegt docker-build.yml keinen Workflow-Rechteblock mehr, und
das Signieren liegt im eigenen Job `sign`. Ob ein Aufrufer ohne `id-token`
abgewiesen wird, bevor ein Versions-Tag entsteht, und ob ein beweglicher Tag je
auf ein unsigniertes Image zeigt, haengt allein an der STRUKTUR dieser Datei:
einer `needs`-Kante, einem fehlenden Rechteblock, der Reihenfolge der Schritte.
Eine fehlende Kante laesst weder actionlint noch einen Lauf im PR-Pfad rot
werden. Genau das ist beim ersten Entwurf durchgerutscht.

WAS GEPRUEFT WIRD
-----------------
S1  Kein Workflow-Block `permissions:`.
S2  `merge.needs` enthaelt `version` und `build`; `merge` traegt
    gar kein Job-`if` (sonst liefe es trotz rotem Check); `sign.needs` enthaelt
    `version` und `merge`.
S3  `version` traegt keinen Rechteblock und kein Job-`if`; `sign` traegt
    keinen Rechteblock (beide erben die Rechte des Aufrufers).
S4  `sign` laeuft nur bei `inputs.sign || inputs.attest`; der Schritt mit den
    beweglichen Tags in `merge` nur bei `!(inputs.sign || inputs.attest)`: die
    Bedingungen ergaenzen sich.
S5  In `sign` ist der Schritt mit den beweglichen Tags der LETZTE und kommt nach
    "Sign image" und "Attest build provenance"; `merge` pusht sonst keine.
S6  `sign` checkt nichts aus.
S7  `sign` ruft kein `docker login` per run-Schritt auf (kein Abmelden, Token
    bliebe auf dem Runner); der letzte Schritt traegt kein `if`.

Aufruf: check-docker-build-structure.py [pfad/zu/docker-build.yml]
"""
import re
import sys
from pathlib import Path

DEFAULT = Path(".github/workflows/docker-build.yml")
JOB_RE = re.compile(r"^  ([A-Za-z0-9_-]+):\s*$")
COND = "inputs.sign || inputs.attest"
MOVING_NO_SIGN = "Publish moving tags (no signing requested)"
MOVING_SIGNED = "Publish moving tags onto the signed digest"
SIGN_STEP = "Sign image"
ATTEST_STEP = "Attest build provenance (cosign SLSA v0.2)"


def split_jobs(lines):
    start = lines.index("jobs:")
    marks = [(i, m.group(1)) for i in range(start + 1, len(lines))
             if (m := JOB_RE.match(lines[i]))]
    marks.append((len(lines), None))
    return {name: lines[s:e] for (s, name), (e, _) in zip(marks, marks[1:])}


def job_keys(job):
    """Zeilen auf Job-Ebene (vier Leerzeichen Einzug) vor `steps:`."""
    out = []
    for line in job[1:]:
        if line == "    steps:":
            break
        out.append(line)
    return out


def steps_of(job):
    """[(name, zeilen)] der Schritte; Name leer, wenn der Schritt keinen hat."""
    i = job.index("    steps:") + 1
    steps, cur = [], None
    for line in job[i:]:
        if line.startswith("      - "):
            cur = [line]
            steps.append(cur)
        elif cur is not None:
            cur.append(line)
    out = []
    for s in steps:
        name = ""
        for line in s:
            m = re.match(r"^(?:      - |        )name:\s*(.+?)\s*$", line)
            if m:
                name = m.group(1)
                break
        out.append((name, s))
    return out


def needs_of(job):
    for line in job_keys(job):
        m = re.match(r"^    needs:\s*(.*)$", line)
        if m:
            return set(re.findall(r"[A-Za-z0-9_-]+", m.group(1).strip("[]")))
    return set()


def step_if(step_lines):
    for line in step_lines:
        m = re.match(r"^(?:      - |        )if:\s*(.+?)\s*$", line)
        if m:
            return m.group(1)
    return ""


def check(path):
    lines = path.read_text().split("\n")
    fails = []
    if "permissions:" in lines:
        fails.append("S1 docker-build.yml traegt einen Workflow-Block `permissions:`")
    jobs = split_jobs(lines)
    for need in ("version", "build", "merge", "sign"):
        if need not in jobs:
            fails.append(f"Job `{need}` fehlt")
    if fails:
        return fails

    merge, check_job, sign = jobs["merge"], jobs["version"], jobs["sign"]

    missing = {"version", "build"} - needs_of(merge)
    if missing:
        fails.append(f"S2 merge.needs fehlt: {', '.join(sorted(missing))} — ohne die "
                     f"Kante entsteht der Versions-Tag trotz rotem version")
    if any(l.startswith("    if:") for l in job_keys(merge)):
        fails.append("S2 merge traegt ein Job-`if` (auch always() oder !cancelled()) — "
                     "es liefe trotz rotem version")
    missing = {"version", "merge"} - needs_of(sign)
    if missing:
        fails.append(f"S2 sign.needs fehlt: {', '.join(sorted(missing))}")

    for label, job in (("version", check_job), ("sign", sign)):
        if any(l == "    permissions:" for l in job_keys(job)):
            fails.append(f"S3 {label} traegt einen Rechteblock — er muss die "
                         f"Rechte des Aufrufers erben")
    if any(l.startswith("    if:") for l in job_keys(check_job)):
        fails.append("S3 version traegt ein Job-`if` — er muss immer laufen")

    preflight = dict(steps_of(check_job)).get("Require id-token for sign/attest", [])
    if step_if(preflight) != COND or "ACTIONS_ID_TOKEN_REQUEST_URL" not in "\n".join(preflight):
        fails.append("S3 version: missing id-token guard")
    sign_if = next((l for l in job_keys(sign) if l.startswith("    if:")), "")
    if sign_if.strip() != f"if: {COND}":
        fails.append(f"S4 sign: Job-if ist `{sign_if.strip()}`, erwartet `if: {COND}`")
    merge_steps = {n: s for n, s in steps_of(merge)}
    mv = merge_steps.get(MOVING_NO_SIGN)
    if mv is None:
        fails.append(f"S4 merge: Schritt `{MOVING_NO_SIGN}` fehlt")
    elif f"!({COND})" not in step_if(mv):
        fails.append(f"S4 merge: `{MOVING_NO_SIGN}` braucht `!({COND})` in seinem if")
    for n, s in steps_of(merge):
        if n != MOVING_NO_SIGN and "imagetools create" in "\n".join(s) \
                and "-t " in "\n".join(s) and n != "Create manifest list under the version tag and capture digest":
            fails.append(f"S5 merge: Schritt `{n}` pusht Tags ausserhalb des Versions-Tags")

    ss = steps_of(sign)
    names = [n for n, _ in ss]
    if not ss or names[-1] != MOVING_SIGNED:
        fails.append(f"S5 sign: letzter Schritt ist `{names[-1] if ss else ''}`, "
                     f"erwartet `{MOVING_SIGNED}`")
    for before in (SIGN_STEP, ATTEST_STEP):
        if before not in names:
            fails.append(f"S5 sign: Schritt `{before}` fehlt")
        elif MOVING_SIGNED in names and names.index(before) > names.index(MOVING_SIGNED):
            fails.append(f"S5 sign: `{before}` steht nach den beweglichen Tags")
    for n, s in ss[:-1]:
        if "imagetools create" in "\n".join(s):
            fails.append(f"S5 sign: Schritt `{n}` setzt Tags vor dem letzten Schritt")
    if ss and step_if(ss[-1][1]):
        fails.append("S5 sign: der Schritt mit den beweglichen Tags traegt ein `if` — "
                     "er koennte stumm entfallen")
    for n, s in ss:
        code = "\n".join(l for l in s if not l.lstrip().startswith("#"))
        if re.search(r"docker login", code):
            fails.append(f"S7 sign: Schritt `{n}` ruft `docker login` auf — ohne Abmeldung "
                         f"bleibt das Token auf dem Runner; docker/login-action nutzen")
    if any("uses: actions/checkout" in l for l in sign):
        fails.append("S6 sign checkt etwas aus")
    return fails


def main():
    path = Path(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT
    fails = check(path)
    if fails:
        print("docker-build.yml: Jobfolge verletzt die Veroeffentlichungsregeln:\n",
              file=sys.stderr)
        for f in fails:
            print(f"  - {f}", file=sys.stderr)
        print(f"\n{len(fails)} Problem(s). Siehe Kopf von {__file__}.", file=sys.stderr)
        return 1
    print("docker-build structure: all rules hold.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
