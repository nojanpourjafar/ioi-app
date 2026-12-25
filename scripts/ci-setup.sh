#!/usr/bin/env bash
# Installs the pinned XcodeGen and generates the project.
# Needs XCODEGEN_VERSION, XCODEGEN_SHA256 and RUNNER_TEMP.
set -euo pipefail
curl -fsSL -o "$RUNNER_TEMP/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"
echo "$XCODEGEN_SHA256  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP"
xcodebuild -version
"$RUNNER_TEMP/xcodegen/bin/xcodegen" generate
