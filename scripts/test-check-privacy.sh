#!/usr/bin/env bash
# Plants each violation in a throwaway copy and requires check-privacy.sh to fail on it.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# A minimal clean tree, so the test does not depend on what the repo currently holds.
base=$tmp/base
mkdir -p "$base/App" "$base/Shared" "$base/Widget" "$base/Watch" "$base/WatchWidget" "$base/App/Recap" "$base/Packages/IOICore/Sources/IOIWire" "$base/Packages/IOIBackend/Sources"
cp "$root/project.yml" "$base/"
echo '// swift-tools-version: 6.0' > "$base/Packages/IOIBackend/Package.swift"
printf '#if HEART_CATCH\nimport HealthKit\n#endif\n// import PhotosUI\n' > "$base/Watch/Gated.swift"
"$root/scripts/check-privacy.sh" "$base" >/dev/null || { echo "clean tree was rejected" >&2; exit 1; }

plant() { # name, expected message, file, text
  rm -rf "$tmp/case" && cp -R "$base" "$tmp/case"
  printf '%b\n' "$4" >> "$tmp/case/$3"
  out=$("$root/scripts/check-privacy.sh" "$tmp/case" 2>&1) && { echo "NOT CAUGHT: $1" >&2; exit 1; }
  grep -qF "FAIL: $2" <<<"$out" || { printf 'WRONG FAILURE: %s\n%s\n' "$1" "$out" >&2; exit 1; }
  echo "caught: $1"
}

wire=Packages/IOICore/Sources/IOIWire/A.swift
plant "IOIPrivate in IOIWire" "IOIWire refers" "$wire" 'import IOIPrivate'
plant "IOIPrivate in IOIBackend" "IOIBackend refers" Packages/IOIBackend/Sources/A.swift '@testable import struct IOIPrivate.Contact'
plant "IOIPrivate in backend manifest" "IOIBackend refers" Packages/IOIBackend/Package.swift '.product(name: "IOIPrivate", package: "IOICore")'
plant "IOIPrivate on the watch" "IOIPrivate outside" Watch/A.swift 'import IOIPrivate'
plant "IOIPrivate in the recap" "IOIPrivate outside" App/Recap/A.swift 'import IOIPrivate'
plant "PhotosUI" "photo-library" App/A.swift 'import PhotosUI'
plant "library read key" "photo-library" project.yml '        NSPhotoLibraryUsageDescription: x'
plant "ungated HealthKit" "HealthKit code" Watch/A.swift 'import HealthKit'
plant "ungated HealthKit in the widget" "HealthKit code" WatchWidget/A.swift 'import HealthKit'
plant "ungated HealthKit in the phone widget" "HealthKit code" Widget/A.swift 'import HealthKit'
plant "HealthKit in the #else branch" "HealthKit code" Watch/A.swift '#if HEART_CATCH\n#else\nlet s = HKHealthStore()\n#endif'
plant "HealthKit under a negated flag" "HealthKit code" Watch/A.swift '#if !HEART_CATCH\nimport HealthKit\n#endif'
plant "HealthKit entitlement" "HealthKit key" App/A.entitlements '<key>com.apple.developer.healthkit</key>'
plant "HEART_CATCH for every build" "HEART_CATCH enabled" project.yml 'settings:\n  base:\n    SWIFT_ACTIVE_COMPILATION_CONDITIONS: HEART_CATCH'
plant "WALK_BY for every build" "WALK_BY enabled" project.yml 'settings:\n  base:\n    SWIFT_ACTIVE_COMPILATION_CONDITIONS: WALK_BY'
plant "Bluetooth text for every build" "Bluetooth text" project.yml '        NSBluetoothAlwaysUsageDescription: x'
mkdir -p "$base/App/WalkBy"
plant "IOIPrivate in walk-by" "walk-by refers" App/WalkBy/A.swift 'import IOIPrivate'
plant "development plist for every build" "Development files" project.yml '    settings:\n      base:\n        INFOPLIST_FILE: Development/Watch-Info.plist'
plant "development files as sources" "Development files" project.yml '    sources:\n      - Development/Watch.entitlements'

rm -rf "$tmp/case" && cp -R "$base" "$tmp/case" && rm -rf "$tmp/case/Packages/IOICore"
if "$root/scripts/check-privacy.sh" "$tmp/case" >/dev/null 2>&1; then echo "NOT CAUGHT: missing IOIWire" >&2; exit 1; fi
echo "caught: missing IOIWire"
