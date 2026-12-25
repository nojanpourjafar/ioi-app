#!/usr/bin/env bash
# Starts booting a simulator so it warms up while the build runs, and puts its id in $SIM.
# By id: a watch's name also matches the iPhones paired with it.
# Usage: ci-boot.sh RUNTIME DEVICE_NAME, e.g. ci-boot.sh iOS-26-5 "iPhone 17"
set -euo pipefail
udid=$(xcrun simctl list devices available -j |
  jq -er --arg r "com.apple.CoreSimulator.SimRuntime.$1" --arg n "$2" '[.devices[$r][] | select(.name == $n)][0].udid')
xcrun simctl boot "$udid"
echo "SIM=$udid" >> "$GITHUB_ENV"
