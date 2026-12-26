#!/usr/bin/env bash
# Checks ci-xcodebuild.sh against a stand-in xcodebuild.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# The workflow sets these for the real xcodebuild; the cases below set their own.
unset CI_ARCHS CI_PACKAGES
printf '#!/bin/sh\necho "$*" > "$(dirname "$0")/args"\ncat "$FAKE_LOG"\nexit "$FAKE_STATUS"\n' > "$tmp/xcodebuild"
chmod +x "$tmp/xcodebuild"

run() { # status, log text
  printf '%s\n' "$2" > "$tmp/log"
  : > "$tmp/summary"
  got=0
  PATH="$tmp:$PATH" FAKE_LOG="$tmp/log" FAKE_STATUS="$1" GITHUB_STEP_SUMMARY="$tmp/summary" \
    bash "$here/ci-xcodebuild.sh" test > "$tmp/out" || got=$?
  [ "$got" = "$1" ] || { echo "exit status $got, wanted $1"; exit 1; }
}
has() { grep -qF -- "$1" "$tmp/summary" || { echo "summary lacks: $1"; cat "$tmp/summary"; exit 1; }; }

run 65 "Compiling
error: audit on Today: Contrast failed: Board
$PWD/App/A.swift:3:5: error: cannot find 'x' in scope
/r/UITests/AppTests.swift:9: error: -[IOIUITests.AppTests testEntries] : missing button
Test Case '-[IOIUITests.AppTests testEntries]' failed (31.000 seconds).
"
has "App/A.swift:3:5: error: cannot find 'x' in scope"
has "testEntries] : missing button"
has "testEntries]' failed (31.000 seconds)"
has "audit on Today"
grep -n -e "error:" "$tmp/summary" | head -n 1 | grep -q "App/A.swift" || { echo "audit lines came first"; exit 1; }
grep -qF "::error title=xcodebuild failed::App/A.swift" "$tmp/out" || { echo "no annotation"; exit 1; }

run 70 "something else went wrong"
has "something else went wrong"

ok="Test Case '-[W.WatchTests testTap]' passed (25.000 seconds)."
run 0 "error: printed by a passing run
$ok"
[ ! -s "$tmp/summary" ] || { echo "a passing run wrote a summary"; exit 1; }
run 0 "Test Case '-[W.WatchTests testTap]' failed (43.000 seconds).
Test Case '-[W.WatchTests testTap]' passed (25.000 seconds)."
has "Passed only on a retry"
has "testTap]' failed"

# A test run in which nothing passed is a failure; a build is not a test run.
printf '%s\n' "Executed 0 tests, with 0 failures" > "$tmp/log"
for action in test test-without-building build; do
  got=0
  PATH="$tmp:$PATH" FAKE_LOG="$tmp/log" FAKE_STATUS=0 GITHUB_STEP_SUMMARY="$tmp/summary" \
    bash "$here/ci-xcodebuild.sh" "$action" > "$tmp/out" || got=$?
  [ "$got" = "$([ $action = build ] && echo 0 || echo 1)" ] || { echo "$action with no test: exit $got"; exit 1; }
done

CI_ARCHS=arm64 run 0 "$ok"
grep -qx 'test ARCHS=arm64 COMPILER_INDEX_STORE_ENABLE=NO' "$tmp/args" || { echo "CI_ARCHS not passed on"; exit 1; }
CI_ARCHS= run 0 "$ok"
grep -qx test "$tmp/args" || { echo "added settings without CI_ARCHS"; exit 1; }
CI_PACKAGES="a b" run 0 "$ok"
grep -qx 'test -clonedSourcePackagesDirPath a b' "$tmp/args" || { echo "CI_PACKAGES not passed on"; exit 1; }
echo ok
