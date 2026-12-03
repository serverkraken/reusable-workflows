#!/usr/bin/env bats

# Der `Summary`-Schritt aus semantic-release.yml bei einem Release eines
# Nicht-Wurzelpakets (Monorepo, release-please `packages`).
#
# Der Fund: release-please setzt `release_created`/`tag_name` nur fuer das
# Wurzelpaket. Bei einem Release von `proto` (Tag `proto/v0.1.0`) blieben beide
# leer, und die Zusammenfassung meldete `✓ no release (nothing to bump)` — obwohl
# der Tag existiert. Die Quelle der Wahrheit ist die Ausgabe `releases`
# (path → tag_name), die der Schritt `Collect per-path release outputs` schon
# liefert.
#
# Gegen den ausgelieferten run-Rumpf, nicht gegen eine Kopie.

setup() {
  BATS_TEST_DIRNAME="$(cd "$(dirname "$BATS_TEST_FILENAME")" && pwd)"
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  WORK="$(mktemp -d)"

  python3 - "$REPO_ROOT/.github/workflows/semantic-release.yml" > "$WORK/body.sh" <<'PY'
import sys

lines = open(sys.argv[1]).read().splitlines()
needle = "- name: Summary"
start = next((i for i, l in enumerate(lines) if l.strip() == needle), None)
if start is None:
    sys.exit(f"step not found: {needle}")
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
sys.exit("no run block under that step")
PY
  [ -s "$WORK/body.sh" ]

  # git-Stub: liefert STUB_TAG nur, wenn eines der uebergebenen Listen-Muster den
  # Tag auch trifft. So beweist der Test, dass die Pruefung Komponenten-Tags
  # ueberhaupt sucht.
  mkdir -p "$WORK/bin"
  cat > "$WORK/bin/git" <<'STUB'
#!/usr/bin/env bash
# Verlangt `--points-at HEAD`; Muster sind die Positionsargumente nach
# `-l`/`--list` (auch `-l a -l b` und `-l a b` gelten).
[[ -n "${STUB_TAG:-}" ]] || exit 0
patterns=(); points_at=""; listing=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --points-at) points_at="${2:-}"; shift ;;
    -l|--list) listing=1 ;;
    -*) ;;
    *) [[ $listing -eq 1 ]] && patterns+=("$1") ;;
  esac
  shift
done
if [[ "$points_at" != "HEAD" ]]; then
  echo "git-stub: --points-at HEAD fehlt" >&2
  exit 2
fi
for p in "${patterns[@]}"; do
  # shellcheck disable=SC2254
  case "$STUB_TAG" in $p) echo "$STUB_TAG"; exit 0 ;; esac
done
exit 0
STUB
  chmod +x "$WORK/bin/git"

  export GITHUB_STEP_SUMMARY="$WORK/summary.md"
  : > "$GITHUB_STEP_SUMMARY"
  export REPO="serverkraken/demo" MAJ="" MIN="" HTML_URL="" TAG="" RELEASED="" RELEASES="{}"
}

teardown() { rm -rf "$WORK"; }

_run_body() { PATH="$WORK/bin:$PATH" run bash "$WORK/body.sh"; }

@test "Release eines Nicht-Wurzelpakets: Summary nennt proto/v0.1.0, Float uebersprungen" {
  RELEASED="" TAG="" MAJ="" MIN="" \
    RELEASES='{"proto":{"tag_name":"proto/v0.1.0","version":"0.1.0","major":"0","minor":"1"}}' \
    _run_body
  [ "$status" -eq 0 ]
  run cat "$GITHUB_STEP_SUMMARY"
  [[ "$output" == *"released proto/v0.1.0"* ]]
  [[ "$output" != *"nothing to bump"* ]]
  [[ "$output" == *"| New version | \`proto/v0.1.0\` |"* ]]
  [[ "$output" == *"| Floating tags | — |"* ]]
  [[ "$output" == *"releases/tag/proto/v0.1.0"* ]]
}

@test "mehrere Pakete im selben Lauf: Summary nennt alle Tags" {
  RELEASES='{"proto":{"tag_name":"proto/v0.1.0"},"adapterkit":{"tag_name":"adapterkit/v0.2.0"}}' \
    _run_body
  [ "$status" -eq 0 ]
  run cat "$GITHUB_STEP_SUMMARY"
  [[ "$output" == *"proto/v0.1.0"* ]]
  [[ "$output" == *"adapterkit/v0.2.0"* ]]
}

@test "kein Release (releases leer): 'nothing to bump' bleibt richtig" {
  RELEASES='{}' STUB_TAG="" _run_body
  [ "$status" -eq 0 ]
  run cat "$GITHUB_STEP_SUMMARY"
  [[ "$output" == *"nothing to bump"* ]]
}

@test "kein Release, aber der Commit traegt schon einen Komponenten-Tag: Warnung statt Haken" {
  RELEASES='{}' STUB_TAG="proto/v0.1.0" _run_body
  [ "$status" -eq 0 ]
  [[ "$output" == *"::warning::"* ]]
  [[ "$output" == *"proto/v0.1.0"* ]]
  run cat "$GITHUB_STEP_SUMMARY"
  [[ "$output" != *"nothing to bump"* ]]
}

@test "Wurzelpaket ohne releases-Ausgabe: Verhalten wie bisher" {
  RELEASED=true TAG="v1.5.0" MAJ="v1" MIN="v1.5" RELEASES='' _run_body
  [ "$status" -eq 0 ]
  run cat "$GITHUB_STEP_SUMMARY"
  [[ "$output" == *"released v1.5.0"* ]]
  [[ "$output" == *"\`v1\` · \`v1.5\`"* ]]
}

@test "Wurzelpaket in releases: Tag, Float-Zelle und HTML_URL wie vor der Aenderung" {
  RELEASED=true TAG="v1.5.0" MAJ="v1" MIN="v1.5" HTML_URL="https://github.com/serverkraken/demo/releases/tag/v1.5.0" \
    RELEASES='{".":{"tag_name":"v1.5.0","version":"1.5.0","major":"1","minor":"5"}}' \
    _run_body
  [ "$status" -eq 0 ]
  run cat "$GITHUB_STEP_SUMMARY"
  [[ "$output" == *"released v1.5.0"* ]]
  [[ "$output" == *"| New version | \`v1.5.0\` |"* ]]
  [[ "$output" == *"| Floating tags | \`v1\` · \`v1.5\` |"* ]]
  [[ "$output" == *"[https://github.com/serverkraken/demo/releases/tag/v1.5.0](https://github.com/serverkraken/demo/releases/tag/v1.5.0)"* ]]
}

@test "Mischfall Wurzel plus proto: beide Tags, URL ist HTML_URL" {
  RELEASED=true TAG="v1.5.0" MAJ="v1" MIN="v1.5" HTML_URL="https://github.com/serverkraken/demo/releases/tag/v1.5.0" \
    RELEASES='{".":{"tag_name":"v1.5.0"},"proto":{"tag_name":"proto/v0.1.0"}}' \
    _run_body
  [ "$status" -eq 0 ]
  run cat "$GITHUB_STEP_SUMMARY"
  [[ "$output" == *"v1.5.0"* ]]
  [[ "$output" == *"proto/v0.1.0"* ]]
  [[ "$output" == *"[https://github.com/serverkraken/demo/releases/tag/v1.5.0]("* ]]
  [[ "$output" == *"| Floating tags | \`v1\` · \`v1.5\` |"* ]]
}
