#!/usr/bin/env bash
# Installs the built Watch app and opens it once, because the first launch on a fresh watch simulator
# can hang for minutes and would fail whichever test came first. Never fails itself: the tests decide.
# Usage: ci-warm.sh, with $SIM set by ci-boot.sh, after build-for-testing.
set -uo pipefail
app=$(find build ~/Library/Developer/Xcode/DerivedData -path '*-watchsimulator/IOIWatch.app' -prune 2>/dev/null | head -n 1)
[ -n "$app" ] || { echo "no built Watch app to open"; exit 0; }
id=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl install "$SIM" "$app"
for try in 1 2 3; do
  # alarm: a hung launch never returns.
  if perl -e 'alarm 120; exec @ARGV' xcrun simctl launch "$SIM" "$id" -uiTest; then
    sleep 5
    break
  fi
  echo "launch $try did not finish"
done
xcrun simctl terminate "$SIM" "$id" || true
exit 0
