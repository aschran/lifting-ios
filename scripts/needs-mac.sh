#!/bin/bash
# Prints needs-mac=true unless every changed file is one that Linux can check fully.
# Compares HEAD with its first parent. When in doubt, the answer is true.
set -euo pipefail
if [ "${GITHUB_EVENT_NAME:-pull_request}" != pull_request ] || ! changed=$(git diff --name-only HEAD^1 HEAD); then
  echo "needs-mac=true"
  exit
fi
# Package.swift must match the apps' minimum versions, so it does need a Mac.
if grep -vE '\.md$|^Packages/Progression/(Sources|Tests)/|^\.github/workflows/(testflight|retry)\.yml$|^scripts/(asc\.rb|asc-key\.sh|redact\.sh|release\.sh|retry\.sh|test-scripts\.sh)$' \
  <<<"$changed" >&2; then
  echo "needs-mac=true"
else
  echo "needs-mac=false"
fi
