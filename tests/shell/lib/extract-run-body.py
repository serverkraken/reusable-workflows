#!/usr/bin/env python3
# Zieht den run-Rumpf des Schritts mit `id: <STEP_ID>` aus einer Workflow-YAML
# und schreibt ihn nach stdout. Bewusst ohne YAML-Bibliothek: die
# Blockskalar-Regel (einruecken bis zur ersten flacheren Zeile) reicht, und in
# CI ist keine YAML-Bibliothek vorhanden.
#
# Aufruf: extract-run-body.py <workflow.yml> <step-id> [<n>]
# <n> (ab 0) waehlt das n-te Vorkommen, wenn mehrere Jobs dieselbe Schritt-ID tragen.
import sys

if len(sys.argv) not in (3, 4):
    sys.exit("usage: extract-run-body.py <workflow.yml> <step-id> [<n>]")

path, step_id = sys.argv[1], sys.argv[2]
nth = int(sys.argv[3]) if len(sys.argv) == 4 else 0
lines = open(path).read().splitlines()

start = None
seen = 0
for i, line in enumerate(lines):
    if line.strip() == f"id: {step_id}":
        if seen == nth:
            start = i
            break
        seen += 1
if start is None:
    sys.exit(f"step with `id: {step_id}` not found")

for i in range(start, len(lines)):
    if lines[i].strip() in ("run: |", "run: |-"):
        indent = len(lines[i]) - len(lines[i].lstrip()) + 2
        body = []
        for raw in lines[i + 1:]:
            if raw.strip() and len(raw) - len(raw.lstrip()) < indent:
                break
            body.append(raw[indent:] if len(raw) >= indent else "")
        print("\n".join(body))
        sys.exit(0)
sys.exit(f"no run block under `id: {step_id}`")
