#!/bin/bash
# Builds both apps for the simulator, launches them, and saves screenshots.
set -euo pipefail
OUT="${1:-build/screenshots}"
DERIVED=build/simulator
mkdir -p "$OUT"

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

shoot() { # scheme, udid, app path, bundle id, output name
  echo "$(date +%T) building $1"
  xcodebuild build -quiet -project Lifting.xcodeproj -scheme "$1" \
    -destination "id=$2" -derivedDataPath "$DERIVED"
  echo "$(date +%T) booting the simulator"
  xcrun simctl bootstatus "$2" -b >/dev/null
  echo "$(date +%T) installing and launching"
  xcrun simctl install "$2" "$3"
  xcrun simctl launch "$2" "$4"
  sleep 15
  xcrun simctl io "$2" screenshot "$OUT/$5.png"
  # A crashed app would leave the home screen in the picture, so check it is still running.
  # Read the whole list first: with pipefail, `grep -q` closing the pipe early looks like a failure.
  local running; running=$(xcrun simctl spawn "$2" launchctl list)
  grep -q "$4" <<<"$running" || { echo "$4 is not running"; exit 1; }
  xcrun simctl shutdown "$2"
}

phone=$(pick iphonesimulator iOS '^iPhone \d+ Pro$')
watch=$(pick watchsimulator watchOS '^Apple Watch Series \d+ \(46mm\)$')
# One simulator at a time: booting both while building hung the build machine.
shoot Lifting "$phone" "$DERIVED/Build/Products/Debug-iphonesimulator/Lifting.app" com.schran.lifting iphone
shoot LiftingWatch "$watch" "$DERIVED/Build/Products/Debug-watchsimulator/LiftingWatch.app" com.schran.lifting.watchkitapp watch
