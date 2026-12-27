#!/usr/bin/env bash
# Only the trusted default-branch workflow may change issue state.
set -euo pipefail
[[ "$CHECK_NAME" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.\ /-]{0,119}$ ]] || exit 1
case "$RESULT" in success|failure|timed_out|action_required|startup_failure) ;; *) exit 0 ;; esac
title="CI auf ${DEFAULT_BRANCH:-main} · $CHECK_NAME"
issue=$(gh issue list --state open --label ci-nightly --limit 100 --json number,title |
  jq -r --arg title "$title" 'map(select(.title == $title))[0].number // empty')
body="[$RESULT]($RUN_URL) · $GITHUB_SHA"
if [[ -n "${REPORT_DETAIL:-}" ]]; then
  body="$body · $REPORT_DETAIL"
fi
if [[ "$RESULT" == success ]]; then
  if [[ -n "$issue" ]]; then gh issue close "$issue" --comment "$body"; fi
elif [[ -n "$issue" ]]; then
  gh issue comment "$issue" --body "$body"
else
  if ! gh api "repos/$GH_REPO/labels/ci-nightly" >/dev/null 2>&1; then
    gh label create ci-nightly --color B60205 || gh api "repos/$GH_REPO/labels/ci-nightly"
  fi
  gh issue create --label ci-nightly --title "$title" --body "$body"
fi
