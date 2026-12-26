#!/usr/bin/env python3
"""Check that the documented catalog pin also covers internal checkouts."""
from pathlib import Path
import re

root = Path(__file__).resolve().parents[2]
if "job.workflow_sha" not in (root / "README.md").read_text():
    raise SystemExit("README must document job.workflow_sha")
checked = 0
for path in (root / ".github/workflows").glob("*.yml"):
    raw = path.read_text()
    for step in re.split(r"^      - ", raw, flags=re.MULTILINE):
        if "repository: serverkraken/reusable-workflows" not in step or "path: .catalog" not in step:
            continue
        if not re.search(r"ref: \$\{\{ (?:steps[.]catalog-ref[.]outputs[.](?:ref|catalog_sha)|needs[.]guard[.]outputs[.]catalog_sha|(?:github|job)[.]workflow_sha) \}\}", step):
            raise SystemExit(f"{path}: unexpected internal checkout source")
    for block in raw.split("      - name: Resolve catalog ref\n")[1:]:
        resolver = block.split("\n      - ", 1)[0]
        if ("WORKFLOW_SHA: ${{ job.workflow_sha }}" not in resolver
                or not re.search(r'(?m)^          ref="(?:\$WORKFLOW_SHA|\$\{INPUT_CATALOG_REF:-\$WORKFLOW_SHA\})"$', resolver)
                or 'echo "ref=$ref" >> "$GITHUB_OUTPUT"' not in resolver):
            raise SystemExit(f"{path}: catalog must follow the called workflow SHA")
        checked += 1
    if re.search(r"ref=v[0-9]+|renovate-marker: catalog-major-ref", raw):
        raise SystemExit(f"{path}: floating catalog checkout")
if not checked:
    raise SystemExit("No catalog resolvers checked")
print(f"Verified {checked} catalog resolvers")
