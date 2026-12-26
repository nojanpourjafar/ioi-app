#!/usr/bin/env bash
# Installs the pinned XcodeGen and generates the project.
# Needs XCODEGEN_VERSION, XCODEGEN_SHA256 and RUNNER_TEMP.
set -euo pipefail
# The checksum below still has the last word.
curl -fsSL --retry 4 --retry-all-errors -o "$RUNNER_TEMP/xcodegen.zip" "https://github.com/yonaskolb/XcodeGen/releases/download/$XCODEGEN_VERSION/xcodegen.zip"
echo "$XCODEGEN_SHA256  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP"
xcodebuild -version
"$RUNNER_TEMP/xcodegen/bin/xcodegen" generate
# The project is generated, so the exact versions of the libraries are kept with the package that uses them.
mkdir -p IOI.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
cp Packages/IOIBackend/Package.resolved IOI.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/
