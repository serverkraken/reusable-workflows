#!/usr/bin/env bash
# tests/conventions/check-step-summary.sh
#
# CI gate enforcing docs/conventions/step-summary.md.
#
# For each reusable workflow that writes its own summary,
# assert:
#   1. The file writes to $GITHUB_STEP_SUMMARY at least once.
#   2. The file contains an H2 heading matching its own basename
#      (e.g., lint-go.yml must contain a line writing "## lint-go").
#
# Bats fixtures invoke this from a temp dir; CI invokes from repo root.
# Both cases work because we glob .github/workflows/*.{yml,yaml} relative
# to CWD; nullglob keeps the loop empty when one extension is unused.

set -euo pipefail

ORCHESTRATORS=0
FAILED=0
CHECKED=0

shopt -s nullglob
for file in .github/workflows/*.yml .github/workflows/*.yaml; do
  basename=$(basename "$file")
  atom_name="${basename%.yml}"

  # Only reusable workflows are public atoms. The release wrapper delegates
  # all summaries to the individual release jobs.
  if ! grep -Eq '^  workflow_call:' "$file"; then
    continue
  fi
  if [[ "$basename" == release.yml ]]; then
    ORCHESTRATORS=$((ORCHESTRATORS + 1))
    continue
  fi

  CHECKED=$((CHECKED + 1))

  # Check 1: GITHUB_STEP_SUMMARY write present.
  #
  # Gesucht wird ein SCHREIBVORGANG, nicht die blosse Erwaehnung des Namens
  # (Audit L-14). Vorher stand hier `grep -q 'GITHUB_STEP_SUMMARY'` ueber die
  # ganze Datei — ein Kommentar, der die Variable erwaehnt, erfuellte das Gate
  # also genauso wie ein echtes `>> "$GITHUB_STEP_SUMMARY"`.
  #
  # Reichweite ehrlich: gemessen traegt das heute NICHT. Jedes Atom, das den
  # Namen erwaehnt, schreibt auch tatsaechlich. Der Fund ist latent — aber
  # genau diese Art Gate hat in diesem Audit schon zweimal danebengegriffen
  # (J-20: Gate 13 sah `branches: [{{ ... }}]` nicht; L-10: der gh-Stub nahm
  # den jq-Ausdruck vorweg), und ein Gate, das die eigene Zusicherung nicht
  # prueft, ist keine.
  #
  # `>>` und nicht `>`: die Konvention haengt an, sie ueberschreibt nicht —
  # ein `>` wuerde die Beitraege frueherer Schritte verwerfen.
  if ! grep -qE '>>[[:space:]]*"?\$\{?GITHUB_STEP_SUMMARY' "$file"; then
    echo "FAIL: $basename writes no \$GITHUB_STEP_SUMMARY."
    echo "      Required by $CONVENTION_DOC."
    FAILED=1
    continue
  fi

  # Check 2: H2 heading matches atom name.
  # Two accepted patterns:
  #   (a) echo "## <atom>"      (single-line echo, most common)
  #   (b) a bare line of "## <atom>"  (heredocs or block-quoted)
  pattern_echo="echo[[:space:]]+[\"']## ${atom_name}[\"' ]"
  pattern_bare="^[[:space:]]*## ${atom_name}([[:space:]]|$)"
  if ! grep -qE "$pattern_echo" "$file" && ! grep -qE "$pattern_bare" "$file"; then
    echo "FAIL: $basename writes summary but no '## ${atom_name}' heading found."
    echo "      Heading must match atom filename per $CONVENTION_DOC."
    FAILED=1
  fi
done

if [[ $FAILED -ne 0 ]]; then
  echo ""
  echo "Convention violations found. See $CONVENTION_DOC."
  exit 1
fi

echo "OK: $CHECKED atom summaries checked, $ORCHESTRATORS release orchestrator(s) delegated."
