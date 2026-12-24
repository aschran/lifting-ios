#!/bin/bash
# screenshots.sh build|start|phone|tests|watch|large
#   build: both apps for the simulator. start: starts the phone simulator. phone, watch: a picture of every screen. tests: taps through the phone.
#   large: some phone screens with the largest ordinary text.
# Separate steps, so that one that hangs doesn't hide what the others found. All data is made up.
set -euo pipefail
OUT=build/screenshots
DERIVED=build/simulator
mkdir -p "$OUT/phone" "$OUT/large" "$OUT/watch"

PHONE_SCREENS="first1 first2 first3 first4 today today-lighter today-gentle today-back today-photos warmup ready lifting
  rest-start rest rest-over order picked machine pair finding questions all-done bonus nothing next-time
  history history-detail tabs-rest tabs-over progress settings log log-disconnect popup popup-more
  sheet-weight sheet-set sheet-station sheet-wrong sheet-hurts sheet-hurt-after sheet-busy sheet-skip sheet-why sheet-short sheet-end
  sheet-delete sheet-days sheet-back sheet-earlier sheet-advice sheet-weights sheet-base sheet-next
  long-ready long-lifting bodyweight-ready"
LARGE_SCREENS="today rest lifting pair questions next-time sheet-set sheet-station sheet-busy"
WATCH_SCREENS="idle warmup ready lifting rest-start rest rest-over pair just-done fix machine finding bonus questions all-done finished
  long-ready long-rest bodyweight-ready bodyweight-rest bodyweight-lifting"

# Newest simulator matching a name that this Xcode's SDK supports.
pick() { # sdk, runtime platform, device name pattern
  local sdk; sdk=$(xcrun --sdk "$1" --show-sdk-version)
  xcrun simctl list devices available --json | ruby -rjson -e '
    sdk, platform, pattern = Gem::Version.new(ARGV[0]), ARGV[1], Regexp.new(ARGV[2])
    found = JSON.parse($stdin.read)["devices"].flat_map do |runtime, devices|
      m = runtime.match(/#{platform}-(\d+)-(\d+)/) or next []
      version = Gem::Version.new("#{m[1]}.#{m[2]}")
      next [] if version > sdk
      devices.select { |d| d["name"] =~ pattern }.map { |d| [version, d["name"], d["udid"]] }
    end
    best = found.max or abort "no simulator matches #{pattern}"
    warn "Using #{best[1]}, #{platform} #{best[0]}"
    puts best[2]' "$sdk" "$2" "$3"
}

# Simulator commands sometimes hang for ever.
limit() { local seconds=$1; shift; perl -e 'alarm shift; exec @ARGV or die' "$seconds" "$@"; }
say() { echo "$(date -u +%H:%M:%S) $*"; }

# What keeps this Mac busy.
busy() {
  say "Load $(sysctl -n vm.loadavg), free memory$(memory_pressure -Q | awk -F: '/free/{print $2}')"
  ps -Aceo %cpu,rss,comm -r | sed -n "1,${1:-6}p"
}

# A simulator that has just started for the first time keeps the whole Mac busy for minutes.
settle() { # longest wait in quarter minutes
  local i
  for ((i = 0; i < $1; i++)); do
    sysctl -n vm.loadavg | awk '{exit !($2 < 8)}' && break
    ((i % 4)) || busy
    sleep 15
  done
  say "Settled"
}

boot() { # udid, app, bundle id
  # This Mac is too small for two simulators at once.
  limit 90 xcrun simctl shutdown all || true
  say "Starting the simulator"
  limit 480 xcrun simctl bootstatus "$1" -b >/dev/null || { say "Didn't start"; busy 15; exit 1; }
  settle 40
  # On a slow day everything after this takes hours and gives nothing. Better to stop now.
  sysctl -n vm.loadavg | awk '{exit !($2 < 25)}' || { say "This Mac is overloaded"; busy 25; exit 1; }
  limit 240 xcrun simctl install "$1" "$2" || limit 240 xcrun simctl install "$1" "$2" || { say "Didn't install"; busy 15; exit 1; }
  say "Installed"
  settle 8
  # The first start of an app can take minutes here. After that, it takes seconds.
  limit 240 xcrun simctl launch "$1" "$3" -demo first1 >/dev/null || say "The first start took too long"
  sleep 5
}

used() { ps -o time= -p "$1" | awk -F: '{print int(($1 * 60 + $2) * 100)}'; }

# Waits until a screen has been drawn and hardly uses the processor. Simulated apps are ordinary processes of this Mac.
rest() { # pid; sets `busy` if that takes too long
  local before after=0 i calm=0
  busy=""
  sleep 2
  for ((i = 0; i < 12; i++)); do
    before=$(used "$1") || return 0; sleep 1; after=$(used "$1") || return 0 # it crashed
    # Drawn (over 0.3 s of work so far), and then under 0.12 s per second, twice in a row.
    if ((${after:-0} > 30 && ${after:-0} - ${before:-0} < 12)); then ((++calm < 2)) || return 0; else calm=0; fi
  done
  busy=" KEEPS WORKING ($((${after:-0} - ${before:-0}))% of a processor, $(ps -o rss= -p "$1" | tr -d ' ') KB)"
}

shoot() { # udid, bundle id, folder, prefix, screens
  local id=$1 bundle=$2 folder=$3 prefix=$4 pid busy; shift 4
  for screen in "$@"; do
    # Stops by itself, because a step that is cut off leaves the Mac busy and its pictures behind.
    if ((SECONDS > DEADLINE)); then say "No time for $screen"; failed=1; continue; fi
    pid=$(limit 60 xcrun simctl launch --terminate-running-process "$id" "$bundle" -demo "$prefix$screen" | awk '{print $NF}') \
      || { say "$screen didn't start"; failed=1; busy; continue; }
    rest "$pid"
    limit 30 xcrun simctl io "$id" screenshot --type=jpeg "$folder/$screen.jpg" >/dev/null 2>&1 || { say "No picture of $screen"; failed=1; }
    if ps -p "$pid" >/dev/null; then
      say "$screen$busy"; [ -z "$busy" ] || failed=1
    else
      say "$screen CRASHED"; failed=1
    fi
  done
  limit 30 xcrun simctl terminate "$id" "$bundle" || true
}

# Kept with the pictures, because the log of a job that dies is lost.
exec > >(tee -a "$OUT/report.txt") 2>&1
DEADLINE=$((${MINUTES:-30} * 60))
failed=0
say "$1"
[ "$1" = build ] || busy 8
phone=$(pick iphonesimulator iOS '^iPhone \d+ Pro$')
watch=$(pick watchsimulator watchOS '^Apple Watch Series \d+ \(46mm\)$')

case "$1" in
build)
  # Both, so that one run shows every compile error.
  common=(-quiet -project Lifting.xcodeproj -derivedDataPath "$DERIVED" -IDEBuildingContinueBuildingAfterErrors=YES ONLY_ACTIVE_ARCH=YES)
  xcodebuild build-for-testing -scheme Lifting -destination "id=$phone" "${common[@]}" || failed=1
  say "Phone app built"
  xcodebuild build -scheme LiftingWatch -destination "id=$watch" "${common[@]}" || failed=1
  say "Watch app built"
  ;;
start) boot "$phone" "$DERIVED/Build/Products/Debug-iphonesimulator/Lifting.app" com.schran.lifting ;;
phone)
  # shellcheck disable=SC2086
  shoot "$phone" com.schran.lifting "$OUT/phone" "" $PHONE_SCREENS
  ;;
tests)
  rm -rf /tmp/lifting-shots; mkdir -p /tmp/lifting-shots # simulated apps can write here
  limit $((DEADLINE - 60)) xcodebuild test-without-building -project Lifting.xcodeproj -scheme Lifting -destination "id=$phone" \
    -derivedDataPath "$DERIVED" -parallel-testing-enabled NO -test-timeouts-enabled YES \
    -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 400 >"$OUT/tests.log" 2>&1 || failed=1
  cp -R /tmp/lifting-shots "$OUT/tests"
  grep -E "error:|Test Case .*(passed|failed)|\*\* TEST" "$OUT/tests.log" || tail -30 "$OUT/tests.log"
  ;;
large)
  boot "$phone" "$DERIVED/Build/Products/Debug-iphonesimulator/Lifting.app" com.schran.lifting
  limit 60 xcrun simctl ui "$phone" content_size extra-extra-extra-large
  # shellcheck disable=SC2086
  shoot "$phone" com.schran.lifting "$OUT/large" "" $LARGE_SCREENS
  ;;
watch)
  boot "$watch" "$DERIVED/Build/Products/Debug-watchsimulator/LiftingWatch.app" com.schran.lifting.watchkitapp
  # shellcheck disable=SC2086
  shoot "$watch" com.schran.lifting.watchkitapp "$OUT/watch" watch- $WATCH_SCREENS
  ;;
esac
[[ $1 == start || $1 == phone ]] || limit 90 xcrun simctl shutdown all || true # the tests go on with the phone
exit $failed
