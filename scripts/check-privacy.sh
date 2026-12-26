#!/usr/bin/env bash
# Static privacy checks. With --app <path.app>, also inspects a built store app.
#   usage: check-privacy.sh [repo-root] | check-privacy.sh --app <path.app>
set -euo pipefail

fail=0
report() { # message, matches
  if [ -n "$2" ]; then
    printf 'FAIL: %s\n%s\n' "$1" "$2" >&2
    fail=1
  fi
}

if [ "${1:-}" = "--app" ]; then
  app=${2:?path to .app}
  [ -d "$app" ] || { echo "FAIL: no app at $app" >&2; exit 1; }
  binaries=0
  while IFS= read -r plist; do
    bundle=$(dirname "$plist")
    name=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist" 2>/dev/null) || continue
    binaries=$((binaries + 1))
    linked=$(otool -L "$bundle/$name")
    report "$bundle links HealthKit" "$(grep -i 'HealthKit' <<<"$linked" || true)"
    keys=$(plutil -p "$plist")
    report "$bundle has a health or photo-read key" "$(grep -E 'NSHealth|NSPhotoLibraryUsageDescription' <<<"$keys" || true)"
    report "$bundle asks for Bluetooth, which only walk-by uses" "$(grep 'NSBluetooth' <<<"$keys" || true)"
  done < <(find "$app" -name Info.plist)
  # The phone app and its widget, the embedded watch app and its widget.
  [ "$binaries" -ge 4 ] || { echo "FAIL: expected phone, watch and both widget binaries, found $binaries" >&2; exit 1; }
  [ "$fail" = 0 ] && echo "built app: ok ($binaries binaries)"
  exit "$fail"
fi

cd "${1:-$(dirname "$0")/..}"
[ -f project.yml ] || { echo "FAIL: project.yml not found" >&2; exit 1; }

# Prints "file:line:text" for matches outside // comments.
search() { # regex, paths...
  local regex=$1
  shift
  find "$@" -type f \( -name '*.swift' -o -name '*.plist' -o -name '*.entitlements' -o -name '*.yml' \) \
    -not -path '*/.build/*' -print0 |
    xargs -0 awk -v re="$regex" '{ line = $0; sub(/(^|[^:])\/\/.*/, "", line); if (line ~ re) print FILENAME ":" FNR ":" $0 }' /dev/null
}

# 1. Upload-side modules never see contact details.
wire=Packages/IOICore/Sources/IOIWire
[ -d "$wire" ] || { echo "FAIL: $wire is missing" >&2; exit 1; }
report "IOIWire refers to IOIPrivate" "$(search 'IOIPrivate' "$wire")"
report "selfies in upload code" "$(search '[Ss]elfie' "$wire" Packages/IOIBackend/Sources)"
backend=Packages/IOIBackend
if [ -d "$backend/Sources" ]; then
  report "IOIBackend refers to IOIPrivate" "$(search 'IOIPrivate' "$backend/Sources" "$backend/Package.swift")"
elif grep -q 'IOIBackend' project.yml; then
  echo "FAIL: project.yml uses IOIBackend but $backend/Sources is missing" >&2
  exit 1
else
  echo "note: IOIBackend is not part of the project yet"
fi

# Nor do the targets and files that send, show to friends or draw outside the app.
outside=()
for dir in Shared Widget Watch WatchWidget App/Recap App/Intents; do
  if [ -d "$dir" ]; then outside+=("$dir"); fi
done
report "IOIPrivate outside the phone app's own screens" "$(search 'IOIPrivate' "${outside[@]}")"
# Walk-by sends bytes to other phones, so the same holds for it.
for dir in Packages/WalkBy/Sources App/WalkBy; do
  [ -d "$dir" ] && report "walk-by refers to IOIPrivate" "$(search 'IOIPrivate' "$dir")"
done

# 2. No photo-library access (saving from the share sheet, the add-only key, is allowed).
report "photo-library access" "$(search 'PhotosUI|import +Photos([^A-Za-z]|$)|PHPhotoLibrary|PHAsset|PHPicker|PhotosPicker|UIImagePickerController|NSPhotoLibraryUsageDescription' project.yml App Shared Widget Watch WatchWidget Packages)"

# 3. No HealthKit outside the development configuration.
# The development build's own keys and entitlement live in Development/, which nothing else may use.
report "HealthKit key or entitlement" "$(search '[Hh]ealth[Kk]it|NSHealth' project.yml; find App Shared Widget Watch WatchWidget -type f \( -name '*.plist' -o -name '*.entitlements' \) -exec grep -HniE 'healthkit|NSHealth' {} + || true)"
report "HealthKit code outside #if HEART_CATCH" "$(find App Shared Widget Watch WatchWidget Packages -type f -name '*.swift' -not -path '*/.build/*' -print0 | xargs -0 awk '
  FNR == 1 { depth = 0; open = 0 }
  { line = $0; sub(/\/\/.*/, "", line) }
  line ~ /^[ \t]*#if/ { depth++; gated[depth] = (line ~ /^[ \t]*#if +HEART_CATCH([ \t]*&&[^|]*)?[ \t]*$/); open += gated[depth]; next }
  line ~ /^[ \t]*#(else|elseif)/ { open -= gated[depth]; gated[depth] = 0; next }
  line ~ /^[ \t]*#endif/ { open -= gated[depth]; gated[depth] = 0; depth--; next }
  !open && line ~ /import +HealthKit|(^|[^A-Za-z0-9_])HK[A-Z][a-z]/ { print FILENAME ":" FNR ":" $0 }
' /dev/null)"
# HEART_CATCH and WALK_BY may only be switched on under the Development configuration.
for flag in HEART_CATCH WALK_BY; do
  report "$flag enabled outside Development" "$(awk -v flag="$flag" '
    /^[^ #]/ { section = $1 }
    /^    [A-Za-z]+:/ { config = $1 }
    { line = $0; sub(/#.*/, "", line) }
    line ~ flag && !(section == "settings:" && config == "Development:") { print "project.yml:" FNR ":" $0 }
  ' project.yml)"
done
report "Bluetooth text in every build" "$(search 'NSBluetooth' project.yml)"
report "Development files used outside Development" "$(awk '
  /^ *[A-Za-z]+: *$/ { key = $1 }
  { line = $0; sub(/#.*/, "", line) }
  line ~ /Development\// && key != "Development:" { print "project.yml:" FNR ":" $0 }
' project.yml)"

[ "$fail" = 0 ] && echo "static privacy checks: ok"
exit "$fail"
