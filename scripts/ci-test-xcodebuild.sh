#!/usr/bin/env bash
# Checks ci-xcodebuild.sh against a stand-in xcodebuild.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
printf '#!/bin/sh\ncat "$FAKE_LOG"\nexit "$FAKE_STATUS"\n' > "$tmp/xcodebuild"
chmod +x "$tmp/xcodebuild"

run() { # status, log text
  printf '%s\n' "$2" > "$tmp/log"
  : > "$tmp/summary"
  got=0
  PATH="$tmp:$PATH" FAKE_LOG="$tmp/log" FAKE_STATUS="$1" GITHUB_STEP_SUMMARY="$tmp/summary" \
    bash "$here/ci-xcodebuild.sh" test > /dev/null || got=$?
  [ "$got" = "$1" ] || { echo "exit status $got, wanted $1"; exit 1; }
}
has() { grep -qF -- "$1" "$tmp/summary" || { echo "summary lacks: $1"; cat "$tmp/summary"; exit 1; }; }

run 65 "Compiling
$PWD/App/A.swift:3:5: error: cannot find 'x' in scope
/r/UITests/AppTests.swift:9: error: -[IOIUITests.AppTests testEntries] : missing button
Test Case '-[IOIUITests.AppTests testEntries]' failed (31.000 seconds).
"
has "App/A.swift:3:5: error: cannot find 'x' in scope"
has "testEntries] : missing button"
has "testEntries]' failed (31.000 seconds)"

run 70 "something else went wrong"
has "something else went wrong"

run 0 "error: printed by a passing run"
[ ! -s "$tmp/summary" ] || { echo "a passing run wrote a summary"; exit 1; }
echo ok
