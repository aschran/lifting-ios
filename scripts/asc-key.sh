#!/bin/bash
# Writes the App Store Connect key to a temporary file and tells later steps where it is.
# Needs ASC_PRIVATE_KEY and ASC_KEY_ID. Delete $RUNNER_TEMP/keys afterwards.
set -euo pipefail
umask 077
mkdir -p "$RUNNER_TEMP/keys"
printf '%s\n' "$ASC_PRIVATE_KEY" > "$RUNNER_TEMP/keys/AuthKey_$ASC_KEY_ID.p8"
echo "ASC_KEY_PATH=$RUNNER_TEMP/keys/AuthKey_$ASC_KEY_ID.p8" >> "$GITHUB_ENV"
