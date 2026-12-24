#!/bin/bash
# Tests needs-mac.sh and retry.sh on Linux, with a throwaway repo and a made-up GitHub.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail() { echo "FAILED: $1"; exit 1; }

# needs-mac.sh
git init -q "$work/repo"
cd "$work/repo"
commit() { git add -A; git -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m t; }
commit
expect_mac() { # true or false, then changed files
  local want=$1 file; shift
  for file in "$@"; do mkdir -p "$(dirname "$file")"; echo "$RANDOM$RANDOM" > "$file"; done
  commit
  [ "$(GITHUB_EVENT_NAME=pull_request "$here/needs-mac.sh" 2>/dev/null)" = "needs-mac=$want" ] || fail "needs-mac should be $want for: $*"
}
expect_mac false README.md Packages/Progression/Sources/Progression/Coach.swift scripts/release.sh
expect_mac true App/ContentView.swift
expect_mac true README.md Watch/ContentView.swift
expect_mac false Packages/WorkoutCore/Tests/WorkoutCoreTests/Gym.swift scripts/test-packages.sh
expect_mac true Packages/WorkoutCore/Sources/WorkoutCore/Event.swift
expect_mac true Packages/Progression/Package.swift
expect_mac true project.yml
expect_mac true scripts/screenshots.sh
expect_mac true .github/workflows/ci.yml
expect_mac true Something/New.txt

# retry.sh, against a stand-in for gh. Each test sets how many attempts find no machine.
mkdir "$work/bin"
cat > "$work/bin/sleep" <<'S'
#!/bin/bash
S
cat > "$work/bin/gh" <<'S'
#!/bin/bash
attempt=$(cat "$STATE")
stuck=$([ "$attempt" -le "$NO_MACHINE_FOR" ] && echo yes || echo no)
answer() { jq -r "$jq" <<<"$1"; }
if [ "$1 $2" = "workflow run" ]; then echo handed-over >> "$STATE.log"; exit; fi
if [ "$2" = -X ]; then echo $((attempt + 1)) > "$STATE"; echo restart >> "$STATE.log"; exit; fi
path=$2 jq=$4
case "$path" in
  */annotations) if [ "$ENDS" = cancelled ]; then answer '[{"message":"The run was canceled by a person."}]'
    else answer '[{"message":"The job was not acquired by Runner of type hosted even after multiple attempts"}]'; fi ;;
  */jobs*) if [ $stuck = yes ]; then answer '{"jobs":[{"id":1,"conclusion":"success","steps":[1]},{"id":2,"conclusion":"cancelled","steps":[]},{"id":3,"conclusion":"skipped","steps":[]}]}'
    else answer '{"jobs":[{"id":2,"conclusion":"failure","steps":[1,2]}]}'; fi ;;
  */workflows/7/runs*) answer "{\"workflow_runs\":[{\"id\":$NEWEST}]}" ;;
  */pulls*) answer "$OPEN_PULLS" ;;
  */actions/runs/99) conclusion=$ENDS; [ $stuck = yes ] && conclusion=failure
    answer "{\"status\":\"completed\",\"conclusion\":\"$conclusion\",\"run_attempt\":$attempt,\"event\":\"$EVENT\",\"workflow_id\":7,\"head_branch\":\"a/b\",\"head_repository\":{\"full_name\":\"o/r\"}}" ;;
  *) echo "unexpected: $*" >&2; exit 1 ;;
esac
S
chmod +x "$work/bin/"*
expect_retry() { # name, restarts wanted, exit status wanted, then settings
  local name=$1 want=$2 status=0 code=$3; shift 3
  echo 1 > "$work/state"; : > "$work/state.log"
  env PATH="$work/bin:$PATH" STATE="$work/state" GITHUB_REPOSITORY=o/r RUN=99 NO_MACHINE_FOR=0 ENDS=success \
    NEWEST=99 EVENT=push OPEN_PULLS='[]' "$@" "$here/retry.sh" > "$work/out" 2>&1 || status=$?
  [ "$status" = "$code" ] || { cat "$work/out"; fail "$name: exit $status"; }
  [ "$(grep -c restart "$work/state.log" || true)" = "$want" ] || { cat "$work/out"; fail "$name: wrong number of restarts"; }
}
expect_retry "keeps trying until a machine is free" 3 0 NO_MACHINE_FOR=3
expect_retry "leaves a real failure alone" 0 0 ENDS=failure
expect_retry "stops at a real failure after a retry" 1 0 NO_MACHINE_FOR=1 ENDS=failure
expect_retry "leaves a run cancelled by hand alone" 0 0 NO_MACHINE_FOR=1 ENDS=cancelled
expect_retry "stops when a newer run exists" 0 0 NO_MACHINE_FOR=3 NEWEST=100
expect_retry "stops when the pull request is closed" 0 0 NO_MACHINE_FOR=3 EVENT=pull_request
expect_retry "retries an open pull request" 2 0 NO_MACHINE_FOR=2 EVENT=pull_request OPEN_PULLS='[{}]'
expect_retry "gives up in the end" 44 1 NO_MACHINE_FOR=999
expect_retry "rejects a bad run ID" 0 1 RUN='1/../2'
echo "Script tests passed."
