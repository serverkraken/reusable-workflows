#!/usr/bin/env bash
# apply-repo-defaults.sh — apply catalog repo-level defaults to a target.
#
# Usage: apply-repo-defaults.sh --repo <owner/repo> --target-path <dir>
#                               [--prev-marker <iso-timestamp>] [--dry-run]
#
# Reads catalog/onboard-defaults.json (relative to repo root containing this
# script), applies Tier 1 every run, Tier 2 only when --prev-marker is empty,
# mutates <target-path>/.github/onboard.lock.json to record defaults_applied_at
# and bump schema_version to 2.
#
# Requires GH_TOKEN env var with administration:write scope.
#
# Outputs (key=value lines, sink-friendly for $GITHUB_OUTPUT):
#   defaults_applied=true|false
#   tier_2_applied=true|false
#   modified=<csv of field-categories that were mutated>

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CATALOG_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# shellcheck source=lib/apply-defaults-lib.sh
source "$SCRIPT_DIR/lib/apply-defaults-lib.sh"

usage() {
  cat <<'EOF'
usage: apply-repo-defaults.sh --repo <owner/repo> --target-path <dir>
                              [--prev-marker <iso-timestamp>] [--dry-run] [--help]

Applies catalog repo-level defaults to a target repository. Reads the catalog's
onboard-defaults.json, calls GitHub API to apply Tier 1 (always) and Tier 2
(first-onboard-only) fields, then mutates the target's onboard.lock.json to
record defaults_applied_at and schema_version=2.

Env:
  GH_TOKEN  Required. Token with administration:write on the target.
EOF
}

REPO=""
TARGET_PATH=""
PREV_MARKER=""
DRY_RUN=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) REPO="$2"; shift 2 ;;
    --target-path) TARGET_PATH="$2"; shift 2 ;;
    --prev-marker) PREV_MARKER="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "::error::unknown argument: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ -z "$REPO" ]]; then
  echo "::error::--repo is required" >&2
  usage >&2
  exit 1
fi
if [[ -z "$TARGET_PATH" ]]; then
  echo "::error::--target-path is required" >&2
  usage >&2
  exit 1
fi
if [[ ! -d "$TARGET_PATH" ]]; then
  echo "::error::--target-path does not exist: $TARGET_PATH" >&2
  exit 1
fi

CONFIG="$CATALOG_ROOT/catalog/onboard-defaults.json"
if [[ ! -f "$CONFIG" ]]; then
  echo "::error::config not found: $CONFIG" >&2
  exit 1
fi
if ! jq -e . "$CONFIG" > /dev/null 2>&1; then
  echo "::error::invalid JSON in $CONFIG" >&2
  exit 1
fi
# Gueltiges JSON ist nicht genug. `{}` parst fehlerfrei, und jeder Lesevorgang
# darauf liefert dann `null` — was die spaeteren jq-Ausdruecke als "Schalter
# aus" weiterreichen. Die Go-Seite hat dieselbe Luecke (C-1) und dieselbe
# Pruefung; siehe domain.SupportedDefaultsSchema fuer die Messung, was ein
# leeres File am Branch-Schutz anrichtet.
SUPPORTED_DEFAULTS_SCHEMA=1
CONFIG_SCHEMA=$(jq -r '._schema_version // "fehlt"' "$CONFIG")
if [[ "$CONFIG_SCHEMA" != "$SUPPORTED_DEFAULTS_SCHEMA" ]]; then
  echo "::error::$CONFIG: _schema_version ist ${CONFIG_SCHEMA}, unterstuetzt wird ${SUPPORTED_DEFAULTS_SCHEMA} — die Datei ist leer, abgeschnitten oder aus einer anderen Fassung" >&2
  exit 1
fi

# Tier 2 decision: apply only when no marker is preserved from the snapshot.
APPLY_TIER_2=0
if [[ -z "$PREV_MARKER" ]]; then
  APPLY_TIER_2=1
fi

MODIFIED_CATEGORIES=()

# --- Tier 1: Branch Protection (always) ---

# Fetch repo metadata to know the default branch
REPO_META=$(gh api "/repos/$REPO" 2>/dev/null) || {
  echo "::error::failed to fetch /repos/$REPO" >&2
  exit 2
}
DEFAULT_BRANCH=$(echo "$REPO_META" | jq -r '.default_branch')

# Fetch existing branch protection, or "missing" on 404.
# NB: `gh api` prints the HTTP error body to STDOUT on a 4xx (e.g. the 404
# "Branch not protected" JSON), so the fallback must live OUTSIDE the
# command substitution — otherwise BP_CURRENT becomes "<error-body>missing",
# the `== "missing"` sentinel never matches, and the garbage is fed to jq
# --argjson (invalid JSON) which silently skips applying branch protection.
# Only a 404 means "not protected"; any other read failure must abort, or the
# later PUT would replace live protection with the catalog defaults.
BP_ERR=$(mktemp)
if BP_CURRENT=$(gh api "/repos/$REPO/branches/$DEFAULT_BRANCH/protection" 2>"$BP_ERR"); then
  :
elif grep -qiE 'HTTP 404|Branch not protected|Not Found' "$BP_ERR"; then
  BP_CURRENT="missing"
else
  echo "::error::failed to read branch protection for $REPO@$DEFAULT_BRANCH: $(cat "$BP_ERR")" >&2
  rm -f "$BP_ERR"
  exit 2
fi
rm -f "$BP_ERR"

# Target shape from config (drop the _target hint).
BP_TARGET=$(jq -c '.branch_protection | del(._target)' "$CONFIG")

BP_DIFF=$(diff_branch_protection "$BP_CURRENT" "$BP_TARGET")

if [[ -n "$BP_DIFF" ]]; then
  # The owner controls required checks when the catalog default is null.
  # Strip read-only URLs. A null GET app_id means any app (-1 on PUT).
  if [[ "$BP_CURRENT" != missing ]]; then
    BP_TARGET=$(jq -ce --argjson current "$BP_CURRENT" '
      $current.required_status_checks as $s |
      if .required_status_checks != null or $s == null then .
      elif ($s.strict | type) != "boolean" then error("missing required_status_checks.strict")
      elif ($s.checks | type) == "array" then
        if ((($s.contexts // []) - [$s.checks[].context]) | length) != 0 then
          error("inconsistent status checks and contexts")
        else .required_status_checks = {
          strict: $s.strict,
          checks: [$s.checks[] | {context, app_id: (.app_id // -1)}]
        } end
      elif ($s.contexts | type) == "array" then
        .required_status_checks = ($s | {strict, contexts})
      else error("incomplete required_status_checks response") end
    ' <<< "$BP_TARGET")
  fi
  if (( DRY_RUN )); then
    echo "::notice::dry-run: would PUT branch protection ($BP_DIFF)" >&2
  else
    echo "$BP_TARGET" | gh api -X PUT \
      "/repos/$REPO/branches/$DEFAULT_BRANCH/protection" \
      --input - > /dev/null
  fi
  MODIFIED_CATEGORIES+=("branch_protection")
fi

# --- Tier 1: delete_branch_on_merge (always) ---

DEL_BRANCH_TARGET=$(jq -r '.merge_hygiene.delete_branch_on_merge' "$CONFIG")
DEL_BRANCH_CURRENT=$(echo "$REPO_META" | jq -r '.delete_branch_on_merge')

if [[ "$DEL_BRANCH_CURRENT" != "$DEL_BRANCH_TARGET" ]]; then
  if (( DRY_RUN )); then
    echo "::notice::dry-run: would PATCH delete_branch_on_merge=$DEL_BRANCH_TARGET" >&2
  else
    jq -nc --argjson v "$DEL_BRANCH_TARGET" '{delete_branch_on_merge:$v}' \
      | gh api -X PATCH "/repos/$REPO" --input - > /dev/null
  fi
  MODIFIED_CATEGORIES+=("delete_branch_on_merge")
fi

# --- Tier 1: topics additive (always) ---

# A topics read failure must abort: treating it as "no topics" would compute
# the union from an empty list and the later PUT would wipe every existing
# topic on the target repo.
TOPICS_RESPONSE=$(gh api "/repos/$REPO/topics" 2>/dev/null) || {
  echo "::error::failed to read topics for $REPO" >&2
  exit 2
}
CURRENT_TOPICS=$(echo "$TOPICS_RESPONSE" | jq -c '.names')
ADDITIVE=$(jq -c '.topics_additive' "$CONFIG")
NEW_TOPICS=$(compute_topics_union "$CURRENT_TOPICS" "$ADDITIVE")

if [[ "$NEW_TOPICS" != "$CURRENT_TOPICS" ]]; then
  if (( DRY_RUN )); then
    echo "::notice::dry-run: would PUT topics=$NEW_TOPICS" >&2
  else
    jq -nc --argjson n "$NEW_TOPICS" '{names:$n}' \
      | gh api -X PUT "/repos/$REPO/topics" --input - > /dev/null
  fi
  MODIFIED_CATEGORIES+=("topics")
fi

# --- Tier 2: merge_hygiene + repo_settings (first-onboard-only) ---

if (( APPLY_TIER_2 )); then
  MERGE_TARGET=$(jq -c '.merge_hygiene | del(.delete_branch_on_merge)' "$CONFIG")
  REPO_SETTINGS_TARGET=$(jq -c '.repo_settings' "$CONFIG")

  CURRENT_MERGE=$(echo "$REPO_META" | jq -c '{allow_squash_merge,allow_merge_commit,allow_rebase_merge,allow_auto_merge,squash_merge_commit_title,squash_merge_commit_message}')
  CURRENT_REPO_SETTINGS=$(echo "$REPO_META" | jq -c '{has_wiki,has_projects,has_issues,has_discussions}')

  MERGE_DIFF=$(diff_merge_hygiene "$CURRENT_MERGE" "$MERGE_TARGET")
  RS_DIFF=$(diff_repo_settings "$CURRENT_REPO_SETTINGS" "$REPO_SETTINGS_TARGET")

  if [[ -n "$MERGE_DIFF" || -n "$RS_DIFF" ]]; then
    PATCH_PAYLOAD=$(jq -nc \
      --argjson mh "$MERGE_TARGET" \
      --argjson rs "$REPO_SETTINGS_TARGET" \
      '$mh + $rs')
    if (( DRY_RUN )); then
      echo "::notice::dry-run: would PATCH /repos/$REPO with $PATCH_PAYLOAD" >&2
    else
      echo "$PATCH_PAYLOAD" | gh api -X PATCH "/repos/$REPO" --input - > /dev/null
    fi
    [[ -n "$MERGE_DIFF" ]] && MODIFIED_CATEGORIES+=("merge_hygiene")
    [[ -n "$RS_DIFF" ]] && MODIFIED_CATEGORIES+=("repo_settings")
  fi
fi

# --- Lock mutation ---

LOCK_PATH="$TARGET_PATH/.github/onboard.lock.json"
if [[ -f "$LOCK_PATH" ]]; then
  # Decide marker value: preserve prev, or write now().
  if [[ -n "$PREV_MARKER" ]]; then
    MARKER="$PREV_MARKER"
  else
    MARKER=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
  fi

  if (( DRY_RUN )); then
    echo "::notice::dry-run: would mutate lock — schema_version=2, defaults_applied_at=$MARKER" >&2
  else
    tmp=$(mktemp)
    jq --arg ts "$MARKER" \
       '.schema_version = 2 | .defaults_applied_at = $ts' \
       "$LOCK_PATH" > "$tmp"
    mv "$tmp" "$LOCK_PATH"
  fi
elif (( APPLY_TIER_2 )) && ! (( DRY_RUN )); then
  # Ohne Lock-Datei kann der Marker nicht festgehalten werden — und das war
  # bisher lautlos (Audit H-15). Tier 2 ist zu diesem Zeitpunkt bereits auf
  # GitHub angewandt; der Marker ist genau das, was ihn beim naechsten Lauf
  # davon abhaelt, es erneut zu tun.
  #
  # Folge ohne Hinweis: jeder weitere Sweep wendet Tier 2 wieder an und
  # ueberschreibt die bewussten Aenderungen des Eigentuemers an den
  # Komfortfeldern (Merge-Strategie, has_wiki, has_issues, ...). Die Zusage
  # "owner overrides to comfort fields are respected after the first onboard"
  # waere gebrochen, ohne dass es jemand sieht.
  #
  # Nur bei tatsaechlich angewandtem Tier 2: wurde ein vorhandener Marker
  # durchgereicht, gab es nichts anzuwenden und nichts zu verlieren.
  # Der Go-Zwilling meldet dasselbe (defaults.mutateLock).
  {
    printf '::warning::no .github/onboard.lock.json in %s: tier-2 defaults were applied to %s but the ' "$TARGET_PATH" "$REPO"
    printf 'defaults_applied_at marker could NOT be recorded. Every later run will '
    printf 're-apply them and overwrite owner changes to the comfort fields. '
    printf 'Render the onboarding files first, or re-run once the lock exists.\n'
  } >&2
fi

# Outputs
categories_csv=$(IFS=,; echo "${MODIFIED_CATEGORIES[*]:-}")
if (( DRY_RUN )); then
  echo "defaults_applied=false"
  echo "tier_2_applied=false"
  echo "would_change=$categories_csv"

  # Spec §Dry-run: emit markdown diff table to step summary if available.
  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
      echo "## apply-repo-defaults (dry-run)"
      echo ""
      echo "**Repo:** \`$REPO\`"
      echo ""
      if [[ -n "$categories_csv" ]]; then
        echo "**Would change:** \`$categories_csv\`"
      else
        echo "**Would change:** _nothing — already in sync_"
      fi
    } >> "$GITHUB_STEP_SUMMARY"
  fi
else
  echo "defaults_applied=true"
  if (( APPLY_TIER_2 )); then
    echo "tier_2_applied=true"
  else
    echo "tier_2_applied=false"
  fi
  echo "modified=$categories_csv"
fi
