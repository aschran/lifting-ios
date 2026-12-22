#!/bin/bash
# Keeps restarting the workflow run $RUN while the only thing wrong is that no machine was free.
# Restarts made with a workflow's own token don't trigger workflows, so this waits and checks itself.
# Before the 6-hour job limit it hands over to a new copy.
set -euo pipefail
repo="repos/$GITHUB_REPOSITORY"
MAX_ATTEMPTS=45 # GitHub allows 50 restarts
HAND_OVER_AFTER=$((4 * 3600))
[[ "$RUN" =~ ^[0-9]+$ ]] || { echo "Not a run ID"; exit 1; }

get() { gh api "$repo/$1" --jq "$2"; }

# True only if every job that failed never got a machine.
no_machine_was_free() {
  local jobs id
  jobs=$(get "actions/runs/$RUN/jobs?per_page=100" \
    '.jobs[] | select(.conclusion != null and .conclusion != "success" and .conclusion != "skipped")
     | "\(.id) \(.steps | length)"')
  [ -n "$jobs" ] || return 1
  while read -r id steps; do
    [ "$steps" = 0 ] || return 1
    local why; why=$(get "check-runs/$id/annotations" '.[].message')
    grep -q "not acquired by Runner" <<<"$why" || return 1
  done <<<"$jobs"
}

# False once a newer run replaces this one, or its pull request is closed.
still_wanted() {
  local branch newest open
  [ "$(get "actions/runs/$RUN" .head_repository.full_name)" = "$GITHUB_REPOSITORY" ] || return 1
  branch=$(get "actions/runs/$RUN" '.head_branch | @uri')
  newest=$(get "actions/workflows/$(get "actions/runs/$RUN" .workflow_id)/runs?branch=$branch&per_page=1" '.workflow_runs[0].id')
  [ "$newest" = "$RUN" ] || return 1
  if [ "$(get "actions/runs/$RUN" .event)" = pull_request ]; then
    open=$(get "pulls?state=open&head=${GITHUB_REPOSITORY%%/*}:$branch" length)
    [ "$open" -gt 0 ] || return 1
  fi
}

while true; do
  while [ "$(get "actions/runs/$RUN" .status)" != completed ]; do
    if [ "$SECONDS" -gt "$HAND_OVER_AFTER" ]; then
      echo "Handing over to a new copy of this job."
      gh workflow run retry.yml --repo "$GITHUB_REPOSITORY" --ref main -f run="$RUN"
      exit
    fi
    sleep 60
  done
  if [ "$(get "actions/runs/$RUN" .conclusion)" = success ]; then echo "It worked."; exit; fi
  if ! no_machine_was_free; then echo "Not caused by a lack of machines, so not retrying."; exit; fi
  if ! still_wanted; then echo "A newer run replaced it, or its pull request is closed."; exit; fi

  attempt=$(get "actions/runs/$RUN" .run_attempt)
  if [ "$attempt" -ge "$MAX_ATTEMPTS" ]; then echo "Still no machine after $attempt attempts."; exit 1; fi
  minutes=$((attempt * 5 < 60 ? attempt * 5 : 60))
  echo "$(date -u +%H:%M) No machine was free on attempt $attempt. Trying again in $minutes minutes."
  sleep $((minutes * 60))
  # Someone may have restarted or replaced it in the meantime.
  [ "$(get "actions/runs/$RUN" .run_attempt)" = "$attempt" ] || continue
  still_wanted || continue
  gh api -X POST "$repo/actions/runs/$RUN/rerun-failed-jobs" --silent
  sleep 60
done
