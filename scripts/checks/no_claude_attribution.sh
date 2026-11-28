#!/usr/bin/env bash
# Fails if any commit in the range names Claude or Anthropic as author, committer or co-author,
# so the repo's Contributors list stays the owner's alone.
# Usage: scripts/checks/no_claude_attribution.sh [range]   (default: all commits)
set -euo pipefail
range="${1:-HEAD}"
bad="$(git log --format='%H%x09%an <%ae>%x09%cn <%ce>%x09%(trailers:key=Co-authored-by,valueonly,separator=%x2C)' "$range" \
  | grep -iE 'claude|anthropic' || true)"
bad+="$(git log --format='%H %B' "$range" | grep -iE 'co-authored-by:.*(claude|anthropic)|generated with \[?claude' || true)"
if [[ -n "$bad" ]]; then
  echo "FOUND  Claude attribution in:"
  echo "$bad"
  exit 1
fi
echo "CLEAN  no Claude attribution"
