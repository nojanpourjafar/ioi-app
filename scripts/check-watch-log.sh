#!/usr/bin/env bash
# Compiles and runs the watch log's own checks (Watch/Checks.swift), which no Xcode target builds.
# The packages involved import nothing from Apple, so plain swiftc on Linux is enough.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT

module() { # name, sources folder
  swiftc -swift-version 6 -parse-as-library -static -emit-library -emit-module -module-name "$1" \
    -emit-module-path "$out/$1.swiftmodule" -I "$out" -o "$out/lib$1.a" "$2"/*.swift
}
module IOIWire Packages/IOICore/Sources/IOIWire
module IOICore Packages/IOICore/Sources/IOICore
module SpikeDetector Packages/SpikeDetector/Sources/SpikeDetector
swiftc -swift-version 6 -parse-as-library -D WATCH_CHECKS -D HEART_CATCH -I "$out" -L "$out" -o "$out/checks" \
  Watch/WatchLog.swift Watch/HeartRules.swift Watch/Checks.swift -lIOICore -lIOIWire -lSpikeDetector

result=$("$out/checks")
echo "$result"
# The program exits 0 even when a check fails, and stops early without this line.
grep -qE '^[1-9][0-9]* checks, 0 failures$' <<<"$result"
