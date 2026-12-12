#!/usr/bin/env bats

# npm-publish.yml serialisiert Laeufe je (Workflow, Ref, working_directory)
# ueber eine concurrency-Gruppe ohne cancel-in-progress. Teilen sich mehrere
# Jobs einer Datei dasselbe Verzeichnis, verdraengt GitHub den wartenden Job
# (Ergebnis `cancelled` statt `failure`). Jeder Aufruf braucht darum ein eigenes
# Fixture-Verzeichnis, und das muss existieren.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
}

# Ein Verzeichnis je Aufruf von npm-publish.yml, eine Zeile pro Job.
dirs_of() {
  python3 - "$1" <<'PY'
import re, sys
job = uses = wd = None
rows = []
for line in open(sys.argv[1]).read().splitlines():
    if re.match(r"^  [A-Za-z0-9_-]+:\s*$", line):
        if uses and wd:
            rows.append(wd)
        uses = wd = None
    if re.match(r"^    uses: .*/npm-publish\.yml", line):
        uses = True
    m = re.match(r"^      working_directory: (\S+)", line)
    if m:
        wd = m.group(1)
if uses and wd:
    rows.append(wd)
print("\n".join(rows))
PY
}

@test "nightly npm-publish jobs each use their own fixture directory" {
  run dirs_of "$REPO_ROOT/.github/workflows/failure-paths-nightly.yml"
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  dups="$(printf '%s\n' "$output" | sort | uniq -d)"
  [ -z "$dups" ] || { echo "doppelt: $dups"; return 1; }
}

@test "every nightly npm-publish fixture directory exists" {
  run dirs_of "$REPO_ROOT/.github/workflows/failure-paths-nightly.yml"
  [ "$status" -eq 0 ]
  while IFS= read -r d; do
    [ -f "$REPO_ROOT/$d/package.json" ] || { echo "fehlt: $d"; return 1; }
  done <<<"$output"
}
