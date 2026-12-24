#!/usr/bin/env bash
# Called only for a push of the current main SHA in this repository.
set -euo pipefail
case "$CHECK_NAME" in validate|integration|self-ci) ;; *) exit 1 ;; esac
title="CI auf main · $CHECK_NAME"
issue=$(gh issue list --state open --label ci-nightly --limit 100 --json number,title |
  jq -r --arg title "$title" 'map(select(.title == $title))[0].number // empty')
body="[$RESULT]($RUN_URL) · $GITHUB_SHA"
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
