#!/usr/bin/env bash
# Checks check-test-names.sh on the repository and on a copy with a renamed test.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/.github/workflows" "$tmp/UITests"
echo 'run: xcodebuild -only-testing:IOIUITests/AppTests/testA' > "$tmp/.github/workflows/app.yml"
echo '      SLOW_TESTS: testA' >> "$tmp/.github/workflows/app.yml"
echo 'final class AppTests { func testA() {} }' > "$tmp/UITests/A.swift"
bash "$root/scripts/check-test-names.sh" "$tmp" >/dev/null
echo 'final class AppTests { func testRenamed() {} }' > "$tmp/UITests/A.swift"
if bash "$root/scripts/check-test-names.sh" "$tmp" 2>/dev/null; then echo "a renamed test was not caught" >&2; exit 1; fi
bash "$root/scripts/check-test-names.sh"
