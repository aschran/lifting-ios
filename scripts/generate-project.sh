#!/bin/bash
# Downloads a pinned XcodeGen, checks its hash, and generates Lifting.xcodeproj.
set -euo pipefail
VERSION=2.49.1
SHA256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
dir="${RUNNER_TEMP:-$(mktemp -d)}/xcodegen-$VERSION"
mkdir -p "$dir"
curl -fsSL --retry 3 -o "$dir/xcodegen.zip" \
  "https://github.com/yonaskolb/XcodeGen/releases/download/$VERSION/xcodegen.zip"
echo "$SHA256  $dir/xcodegen.zip" | shasum -a 256 -c -
unzip -qo "$dir/xcodegen.zip" -d "$dir"
"$dir/xcodegen/bin/xcodegen" generate
