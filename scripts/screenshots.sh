#!/bin/bash
# screenshots.sh build|start|phone|tests|watch|popup|large
#   build: both apps for the simulator. start: starts the phone simulator. phone, watch: a picture of every screen. tests: taps through the phone.
#   popup: the test of the pop-up at the top of the phone.
#   large: some phone screens with the largest ordinary text.
# Separate steps, so that one that hangs doesn't hide what the others found. All data is made up.
set -euo pipefail
OUT=build/screenshots
DERIVED=build/simulator
mkdir -p "$OUT/phone" "$OUT/large" "$OUT/watch"

PHONE_SCREENS="first1 first2 first3 first4 today today-lighter today-gentle today-back today-photos warmup ready lifting
  rest-start rest rest-over order dragging dragging-poor picked machine pair finding questions all-done bonus nothing next-time
  history history-detail tabs-rest tabs-over progress settings log log-disconnect popup popup-more popup-locked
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

# Background services of the simulator that the app doesn't use. With them, the simulator overloads this Mac for good:
# https://github.com/actions/runner-images/issues/15553. Only read when the simulator starts.
# Never add what the app needs: health, Siri's linkd (buttons of the pop-up), WatchConnectivity, testing, installing.
UNUSED="PosterBoard contacts.postersyncd apsd mediaanalysisd mediaanalysisd.service photoanalysisd assetsd.nebulad cloudphotod
  medialibraryd itunescloudd triald modelcatalogd modelmanagerd assistantd assistant_cdmd siriactionsd siriinferenced siriknowledged
  sirittsd corespeechd intelligenceplatformd intelligenceflowd intelligencecontextd intelligencetasksd knowledgeconstructiond
  generativeexperiencesd textunderstandingd spotlightknowledged spotlightknowledged.updater searchd hybridsearchd
  corespotlightservice suggestd parsecd biomesyncd voicebankingd translationd tipsd peopled remindd calaccessd
  dataaccess.dataaccessd email.maild icloudmailagent newsd homed homeeventsd weatherd findmy.findmylocated Maps.mapssyncd navd
  routined WebBookmarks.webbookmarksd SafariBookmarksSyncAgent gamed passd financed carkitd avatarsd sociallayerd geoanalyticsd
  amsengagementd ap.promotedcontentd ap.adprivacyd appstored ScreenTimeAgent ScreenTimeSettingsAgent FamilyControlsAgent
  familycircled fitcore fitnesscoachingd fitnessintelligenced activityawardsd activitysharingd diagnosticextensionsd
  managedassetsd rapportd cloudd"
# Draws every widget of the phone after a first start, and the pop-up.
WIDGETS="chronod liveactivitiesd"

quiet() { # udid, services...
  local id=$1 folder service; shift
  # The place isn't documented, and reports name these two.
  for folder in "/private/var/tmp/com.apple.CoreSimulator.SimDevice.$id" \
    "$HOME/Library/Developer/CoreSimulator/Devices/$id/data/var/db/com.apple.xpc.launchd"; do
    mkdir -p "$folder" || continue
    {
      echo '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>'
      for service in "$@"; do echo "<key>com.apple.$service</key><true/>"; done
      echo '</dict></plist>'
    } >"$folder/disabled.plist"
    plutil -lint -s "$folder/disabled.plist" || true
  done
}

# Stops those that run anyway.
hush() { # udid, services...
  local id=$1 running service count=0; shift
  running=$(limit 60 xcrun simctl spawn "$id" launchctl list | awk '$1 != "-" {print $3}') || { say "No list of services"; return 0; }
  for service in "$@"; do
    grep -qx "com.apple.$service" <<<"$running" || continue
    limit 20 xcrun simctl spawn "$id" launchctl bootout "system/com.apple.$service" >/dev/null 2>&1 || true
    count=$((count + 1))
  done
  say "$(wc -l <<<"$running" | tr -d ' ') services ran, of which $count unused ones"
}

boot() { # udid, app, bundle id, unused services...
  local id=$1 app=$2 bundle=$3; shift 3
  # This Mac is too small for two simulators at once.
  limit 90 xcrun simctl shutdown all || true
  quiet "$id" "$@"
  say "Starting the simulator"
  limit 480 xcrun simctl bootstatus "$id" -b >/dev/null || { say "Didn't start"; busy 15; exit 1; }
  hush "$id" "$@"
  settle 40
  # On a slow day everything after this takes hours and gives nothing. Better to stop now.
  sysctl -n vm.loadavg | awk '{exit !($2 < 25)}' || { say "This Mac is overloaded"; busy 25; exit 1; }
  limit 240 xcrun simctl install "$id" "$app" || limit 240 xcrun simctl install "$id" "$app" || { say "Didn't install"; busy 15; exit 1; }
  say "Installed"
  settle 8
  # The first start of an app can take minutes here. After that, it takes seconds.
  limit 240 xcrun simctl launch "$id" "$bundle" -demo first1 >/dev/null || say "The first start took too long"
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

# Whether the clock runs, and Start lights up 15 seconds after a set. One picture can't show that.
runs() { # udid, bundle id, folder, screen
  local time
  limit 60 xcrun simctl launch --terminate-running-process "$1" "$2" -demo "$4" >/dev/null || { failed=1; return; }
  sleep 6
  for time in 1 2 3; do
    limit 30 xcrun simctl io "$1" screenshot --type=png "$3/runs$time.png" >/dev/null 2>&1 || true
    sleep $((time * 6 - 3)) # after 3 and 9 more seconds
  done
  if cmp -s "$3/runs1.png" "$3/runs2.png" || cmp -s "$3/runs2.png" "$3/runs3.png"; then say "The clock STANDS STILL"; failed=1; else say "The clock runs"; fi
}

POPUP_TESTS="testTheTimerPopUp testTheTimerPopUpAfterZero"
choose() { local test; for test in $POPUP_TESTS; do echo "-$1-testing:LiftingUITests/WorkoutUITests/$test"; done; }
run_tests() { # name, which tests...
  local name=$1; shift
  rm -rf /tmp/lifting-shots; mkdir -p /tmp/lifting-shots # simulated apps can write here
  limit $((DEADLINE - SECONDS - 60)) xcodebuild test-without-building -project Lifting.xcodeproj -scheme Lifting -destination "id=$phone" \
    -derivedDataPath "$DERIVED" -parallel-testing-enabled NO -test-timeouts-enabled YES "$@" \
    -default-test-execution-time-allowance 300 -maximum-test-execution-time-allowance 400 >"$OUT/$name.log" 2>&1 || failed=1
  cp -R /tmp/lifting-shots "$OUT/$name"
  grep -E "error:|Test Case .*(passed|failed)|\*\* TEST" "$OUT/$name.log" || tail -30 "$OUT/$name.log"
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
  # As TestFlight gets it: without the demos, for real devices, and with the same version in all three.
  xcodebuild build -scheme Lifting -configuration Release -destination "generic/platform=iOS" "${common[@]}" CODE_SIGNING_ALLOWED=NO || failed=1
  app="$DERIVED/Build/Products/Release-iphoneos/Lifting.app"
  for part in "$app" "$app/Watch/LiftingWatch.app" "$app/PlugIns/LiftingPopUp.appex"; do
    /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$part/Info.plist" || failed=1
  done | uniq | awk '{print "Version " $0} END {exit NR != 1}' || { say "Different versions"; failed=1; }
  say "Release built"
  ;;
start)
  # Nothing else on this Mac needs its search index.
  sudo -n mdutil -a -i off >/dev/null 2>&1 || true
  # shellcheck disable=SC2086
  boot "$phone" "$DERIVED/Build/Products/Debug-iphonesimulator/Lifting.app" com.schran.lifting $UNUSED $WIDGETS
  ;;
phone)
  # shellcheck disable=SC2086
  shoot "$phone" com.schran.lifting "$OUT/phone" "" $PHONE_SCREENS
  ;;
tests)
  # shellcheck disable=SC2046
  run_tests tests $(choose skip)
  ;;
popup)
  # The pop-up needs the service that also draws all widgets, so it goes on its own.
  # shellcheck disable=SC2086
  boot "$phone" "$DERIVED/Build/Products/Debug-iphonesimulator/Lifting.app" com.schran.lifting $UNUSED
  # shellcheck disable=SC2046
  run_tests popup $(choose only)
  ;;
large)
  # shellcheck disable=SC2086
  boot "$phone" "$DERIVED/Build/Products/Debug-iphonesimulator/Lifting.app" com.schran.lifting $UNUSED $WIDGETS
  limit 60 xcrun simctl ui "$phone" content_size extra-extra-extra-large
  # shellcheck disable=SC2086
  shoot "$phone" com.schran.lifting "$OUT/large" "" $LARGE_SCREENS
  ;;
watch)
  # shellcheck disable=SC2086
  boot "$watch" "$DERIVED/Build/Products/Debug-watchsimulator/LiftingWatch.app" com.schran.lifting.watchkitapp $UNUSED $WIDGETS
  shoot "$watch" com.schran.lifting.watchkitapp "$OUT/watch" watch- $WATCH_SCREENS
  runs "$watch" com.schran.lifting.watchkitapp "$OUT/watch" watch-rest-start
  ;;
esac
[[ $1 == start || $1 == phone ]] || limit 90 xcrun simctl shutdown all || true # the tests go on with the phone
exit $failed
