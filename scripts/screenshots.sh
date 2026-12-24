#!/bin/bash
# Builds both apps for the simulator, tests the phone's screens, and saves a picture of every screen.
# All data in them is made up.
set -euo pipefail
OUT="${1:-build/screenshots}"
DERIVED=build/simulator
mkdir -p "$OUT/phone" "$OUT/watch"

PHONE_SCREENS="first1 first2 first3 first4 today today-lighter today-gentle today-back today-photos warmup ready lifting
  rest-start rest rest-over order picked machine pair finding questions all-done bonus nothing next-time
  history history-detail tabs-rest tabs-over progress settings log log-disconnect popup
  sheet-weight sheet-set sheet-station sheet-wrong sheet-hurts sheet-busy sheet-skip sheet-why sheet-short sheet-end
  sheet-delete sheet-days sheet-back sheet-earlier sheet-advice sheet-weights sheet-base sheet-next"
WATCH_SCREENS="idle warmup ready lifting rest-start rest rest-over pair just-done fix machine finding bonus questions all-done finished"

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

shoot() { # udid, bundle id, folder, prefix, screens
  local id=$1 bundle=$2 folder=$3 prefix=$4; shift 4
  for screen in "$@"; do
    xcrun simctl launch --terminate-running-process "$id" "$bundle" -demo "$prefix$screen" >/dev/null
    sleep 4
    xcrun simctl io "$id" screenshot --type=jpeg "$folder/$screen.jpg" 2>/dev/null
    # A crashed app would leave the home screen in the picture, so check it is still running.
    # Read the whole list first: with pipefail, `grep -q` closing the pipe early looks like a failure.
    local running; running=$(xcrun simctl spawn "$id" launchctl list)
    grep -q "$bundle" <<<"$running" || { echo "$bundle crashed on $screen"; failed=1; }
  done
}

failed=0
phone=$(pick iphonesimulator iOS '^iPhone \d+ Pro$')
watch=$(pick watchsimulator watchOS '^Apple Watch Series \d+ \(46mm\)$')

# Both builds first, so that one run shows every compile error.
xcodebuild build-for-testing -quiet -project Lifting.xcodeproj -scheme Lifting -destination "id=$phone" -derivedDataPath "$DERIVED" \
  -IDEBuildingContinueBuildingAfterErrors=YES ONLY_ACTIVE_ARCH=YES || failed=1
xcodebuild build -quiet -project Lifting.xcodeproj -scheme LiftingWatch -destination "id=$watch" -derivedDataPath "$DERIVED" \
  -IDEBuildingContinueBuildingAfterErrors=YES ONLY_ACTIVE_ARCH=YES || failed=1
[ $failed = 0 ] || exit 1

xcrun simctl bootstatus "$phone" -b >/dev/null
xcrun simctl install "$phone" "$DERIVED/Build/Products/Debug-iphonesimulator/Lifting.app"
# shellcheck disable=SC2086
shoot "$phone" com.schran.lifting "$OUT/phone" "" $PHONE_SCREENS
if ! xcodebuild test-without-building -project Lifting.xcodeproj -scheme Lifting -destination "id=$phone" \
  -derivedDataPath "$DERIVED" -parallel-testing-enabled NO >build/tests.log 2>&1; then failed=1; fi
grep -E "error:|Test Case .*(passed|failed)|\*\* TEST" build/tests.log || tail -30 build/tests.log
xcrun simctl shutdown "$phone"

xcrun simctl bootstatus "$watch" -b >/dev/null
xcrun simctl install "$watch" "$DERIVED/Build/Products/Debug-watchsimulator/LiftingWatch.app"
# shellcheck disable=SC2086
shoot "$watch" com.schran.lifting.watchkitapp "$OUT/watch" watch- $WATCH_SCREENS
xcrun simctl shutdown "$watch"
exit $failed
