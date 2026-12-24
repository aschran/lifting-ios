#!/bin/bash
# Archives, signs and exports the app for TestFlight. Needs ASC_KEY_PATH, ASC_KEY_ID,
# ASC_ISSUER_ID and BUILD_NUMBER.
#
# The archive is built unsigned, so no development certificate is ever created. The apps then get
# an ad-hoc signature, only to carry their entitlements into the export step, which re-signs them
# with Apple's cloud-managed distribution certificate.
set -euo pipefail
ARCHIVE=build/Lifting.xcarchive
APP="$ARCHIVE/Products/Applications/Lifting.app"
LOG="$RUNNER_TEMP/export.log"

xcodebuild archive -quiet -project Lifting.xcodeproj -scheme Lifting \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" CODE_SIGNING_ALLOWED=NO

codesign --force --sign - "$APP/PlugIns/LiftingPopUp.appex"
codesign --force --sign - --entitlements Config/LiftingWatch.entitlements "$APP/Watch/LiftingWatch.app"
codesign --force --sign - --entitlements Config/Lifting.entitlements "$APP"

# Signing output names the certificate holder, and this log is public. Show filtered errors only.
if ! xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath build/export \
  -exportOptionsPlist Config/ExportOptions.plist -allowProvisioningUpdates \
  -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" \
  -authenticationKeyIssuerID "$ASC_ISSUER_ID" >"$LOG" 2>&1; then
  echo "Export failed:"
  grep -iE 'error:|EXPORT FAILED' "$LOG" | scripts/redact.sh | sort -u
  exit 1
fi

rm -rf build/ipa && mkdir -p build/ipa
unzip -q build/export/*.ipa -d build/ipa
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' build/ipa/Payload/Lifting.app/PlugIns/LiftingPopUp.appex/Info.plist)
echo "Pop-up: build $build"
[ "$build" = "$BUILD_NUMBER" ]
for app in build/ipa/Payload/Lifting.app build/ipa/Payload/Lifting.app/Watch/LiftingWatch.app; do
  codesign --verify --strict "$app"
  codesign -d --entitlements - --xml "$app" 2>/dev/null >"$RUNNER_TEMP/entitlements.plist"
  value=$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.healthkit' "$RUNNER_TEMP/entitlements.plist")
  build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$app/Info.plist")
  echo "$(basename "$app"): build $build, signed, HealthKit entitlement = $value"
  [ "$value" = true ] && [ "$build" = "$BUILD_NUMBER" ]
done
