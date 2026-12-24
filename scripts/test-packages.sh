#!/bin/bash
# Tests both packages on Linux or a Mac. The groups of WorkoutCore tests run side by side to save time.
set -euo pipefail
cd "$(dirname "$0")/../Packages"
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT
swift test --package-path Progression >"$logs/rules" 2>&1 & rules=$!
# Optimized, because the simulated workouts are many.
fast=(-c release -Xswiftc -enable-testing)
swift build --package-path WorkoutCore "${fast[@]}" --build-tests
wait $rules || { cat "$logs/rules"; exit 1; }
grep 'Test run with' "$logs/rules" | sed 's/^/Progression: /'
# Every suite, found in the test files, so a new one can't be forgotten.
suites=$(grep -rhoE '@Suite struct [A-Za-z]+' WorkoutCore/Tests | awk '{print $3}')
if grep -rLE '@Suite struct' WorkoutCore/Tests --include='*Tests.swift' | grep .; then echo "These have no @Suite"; exit 1; fi
pids=()
for suite in $suites; do
  swift test --package-path WorkoutCore "${fast[@]}" --skip-build --filter "WorkoutCoreTests\.$suite/" >"$logs/$suite" 2>&1 & pids+=("$!:$suite")
done
failed=0
for entry in "${pids[@]}"; do
  suite=${entry#*:}
  if wait "${entry%%:*}" && grep -qE 'Test run with [1-9][0-9]* tests? .* passed' "$logs/$suite"; then
    grep -E 'Test run with' "$logs/$suite" | sed "s/^/$suite: /"
  else
    echo "$suite FAILED"; grep -E 'recorded an issue|error:|Fatal' "$logs/$suite" || tail -30 "$logs/$suite"; failed=1
  fi
done
exit $failed
