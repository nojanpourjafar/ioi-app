#!/usr/bin/env bash
# Starts booting a simulator so it warms up while the build runs, and puts its id in $SIM.
# By id: a watch's name also matches the iPhones paired with it.
# Usage: ci-boot.sh RUNTIME DEVICE_NAME, e.g. ci-boot.sh iOS-26-5 "iPhone 17"
set -euo pipefail
udid=$(xcrun simctl list devices available -j |
  jq -er --arg r "com.apple.CoreSimulator.SimRuntime.$1" --arg n "$2" '[.devices[$r][] | select(.name == $n)][0].udid') ||
  { echo "::error::no $2 simulator for $1 on this runner"; exit 1; }
# A fresh runner's simulator service sometimes refuses the first boot.
for try in 1 2 3; do
  xcrun simctl boot "$udid" && break
  [ "$try" != 3 ] || { echo "::error::the $2 simulator did not boot in 3 tries"; exit 1; }
  xcrun simctl shutdown "$udid" || true
  sleep 10
done
echo "SIM=$udid" >> "$GITHUB_ENV"
