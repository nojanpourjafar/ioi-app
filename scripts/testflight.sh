#!/usr/bin/env bash
# Builds the app for TestFlight. Run from the repository folder, after XcodeGen.
#   testflight.sh archive          unsigned archive in build/IOI.xcarchive, then checked
#   testflight.sh sign <archive>   ad hoc signatures that carry the entitlements into the upload
#   testflight.sh check <archive>  what App Store Connect would refuse, plus the privacy checks
#   testflight.sh upload <archive> signs in Apple's cloud and uploads (needs the API key)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

die() { echo "error: $*" >&2; exit 1; }
need() { for name in "$@"; do [ -n "${!name:-}" ] || die "$name is not set (see docs/testflight.md)"; done; }

# XcodeGen writes this from project.yml. The age range key is in it once that is switched on (docs/testflight.md).
entitlements=Generated/App.entitlements
age_range=com.apple.developer.declared-age-range
wants_age_range() { grep -qs "$age_range" "$entitlements"; }

check_team() {
  need APPLE_TEAM_ID
  [[ $APPLE_TEAM_ID =~ ^[A-Z0-9]{10}$ ]] || die "APPLE_TEAM_ID should be 10 capital letters and digits"
}

# A real project's address and publishable key: not missing, not an example left in place, not a secret.
check_server() { # address, key
  # An old service_role key doesn't start with sb_secret_, so only the publishable form is let in.
  [[ -z $2 || $2 == sb_publishable_* ]] ||
    die "SERVER_KEY is not the publishable key (sb_publishable_...). Never use a secret key here."
  [ -n "$1" ] && [ -n "$2" ] ||
    die "set both SERVER_URL and SERVER_KEY. An App Store build needs them; a demo build for TestFlight has neither."
  local fake='example|your|placeholder|xxx|localhost|\.(invalid|test|local)/?$'
  [[ $1 =~ ^https://[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]+/?$ ]] && ! grep -qiE "$fake" <<<"$1" ||
    die "SERVER_URL is not a real server's address (https://<project>.supabase.co), it looks like a placeholder"
  [[ $2 =~ ^sb_publishable_[A-Za-z0-9_-]{20,}$ ]] && ! grep -qiE "$fake" <<<"$2" ||
    die "SERVER_KEY looks like a placeholder, copy the whole publishable key"
}

# The company, address and dates in the app's legal pages are filled in by hand before release.
check_legal() { # Legal.swift
  [ -f "$1" ] || die "no legal pages at $1"
  if grep -n '= "\[' "$1" >&2; then die "the legal pages still have placeholders, fill them in before a store build"; fi
}

archive() {
  local bundle=${BUNDLE_ID:-com.example.ioi}
  need BUILD_NUMBER
  [[ $bundle =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || die "BUNDLE_ID is not a bundle ID: $bundle"
  # Before the long build. check() looks again at what was built.
  if [ "${STORE:-false}" = true ] || [ -n "${SERVER_URL:-}${SERVER_KEY:-}" ]; then
    check_server "${SERVER_URL:-}" "${SERVER_KEY:-}"
  fi
  [ "${STORE:-false}" != true ] || check_legal "$here/../App/Screens/Legal.swift"
  if [ "${DRY_RUN:-false}" != true ]; then
    check_team
    [[ $bundle != com.example.* ]] || die "set the BUNDLE_ID variable to your own bundle ID"
  fi
  # Command-line settings win over project.yml for every target.
  local settings=("BUNDLE_ID=$bundle" "CURRENT_PROJECT_VERSION=$BUILD_NUMBER" CODE_SIGNING_ALLOWED=NO)
  [ -z "${APPLE_TEAM_ID:-}" ] || settings+=("DEVELOPMENT_TEAM=$APPLE_TEAM_ID")
  [ -z "${SERVER_URL:-}" ] || settings+=("SERVER_URL=$SERVER_URL")
  [ -z "${SERVER_KEY:-}" ] || settings+=("SERVER_KEY=$SERVER_KEY")
  bash "$here/ci-xcodebuild.sh" archive -project IOI.xcodeproj -scheme IOIApp -configuration Release \
    -destination "generic/platform=iOS" -archivePath build/IOI.xcarchive "${settings[@]}"
  BUNDLE_ID=$bundle sign build/IOI.xcarchive
  BUNDLE_ID=$bundle check build/IOI.xcarchive
}

value() { local out; out=$(plutil -extract "$2" raw -o - "$1" 2>/dev/null) && printf "%s" "$out" || true; } # plist, key path; plutil prints errors on stdout
expect() { # plist, key path, wanted
  local got
  got=$(value "$1" "$2")
  [ "$got" = "$3" ] || die "$1: $2 is '$got', wanted '$3'"
}

# An unsigned archive carries no entitlements and the upload can only keep what a signature holds, so sign it
# with no identity (ad-hoc), inside out. Without this the widget would never see the day. The file XcodeGen
# writes still says $(BUNDLE_ID), so the lists are made here: keep them the same as in project.yml.
sign() {
  local bundle=${BUNDLE_ID:-com.example.ioi}
  local app=$1/Products/Applications/IOIApp.app
  local group="<key>com.apple.security.application-groups</key><array><string>group.$bundle</string></array>"
  local protect="<key>com.apple.developer.default-data-protection</key><string>NSFileProtectionComplete</string>"
  local age="" dir plist
  ! wants_age_range || age="<key>$age_range</key><true/>"
  plist=$(mktemp)
  for dir in "$app"/Frameworks/* "$app/Watch/IOIWatch.app/PlugIns/IOIWatchWidget.appex" "$app/Watch/IOIWatch.app"; do
    [ ! -e "$dir" ] || codesign --force --sign - "$dir"
  done
  printf '<plist version="1.0"><dict>%s%s</dict></plist>' "$group" "$protect" > "$plist"
  codesign --force --sign - --entitlements "$plist" "$app/PlugIns/IOIWidget.appex"
  printf '<plist version="1.0"><dict>%s%s</dict></plist>' "$group" "$age" > "$plist"
  codesign --force --sign - --entitlements "$plist" "$app"
  rm -f "$plist"
}

check() {
  local bundle=${BUNDLE_ID:-com.example.ioi}
  local app=$1/Products/Applications/IOIApp.app
  local watch=$app/Watch/IOIWatch.app
  local widget=$watch/PlugIns/IOIWatchWidget.appex
  local phone=$app/PlugIns/IOIWidget.appex
  local dir key
  for dir in "$app" "$phone" "$watch" "$widget"; do
    [ -f "$dir/Info.plist" ] || die "missing from the archive: $dir"
  done

  expect "$app/Info.plist" CFBundleIdentifier "$bundle"
  expect "$phone/Info.plist" CFBundleIdentifier "$bundle.widget"
  expect "$watch/Info.plist" CFBundleIdentifier "$bundle.watchkitapp"
  expect "$widget/Info.plist" CFBundleIdentifier "$bundle.watchkitapp.widget"
  expect "$watch/Info.plist" WKCompanionAppBundleIdentifier "$bundle"
  expect "$app/Info.plist" CFBundleURLTypes.0.CFBundleURLName "$bundle"
  expect "$app/Info.plist" ITSAppUsesNonExemptEncryption false

  local version build
  version=$(value "$app/Info.plist" CFBundleShortVersionString)
  build=$(value "$app/Info.plist" CFBundleVersion)
  [ -n "$version" ] && [ -n "$build" ] || die "the app has no version or build number"
  [ -z "${BUILD_NUMBER:-}" ] || [ "$build" = "$BUILD_NUMBER" ] || die "build number is $build, wanted $BUILD_NUMBER"
  for dir in "$phone" "$watch" "$widget"; do
    expect "$dir/Info.plist" CFBundleShortVersionString "$version"
    expect "$dir/Info.plist" CFBundleVersion "$build"
  done

  for key in NSCameraUsageDescription NSPhotoLibraryAddUsageDescription; do
    [ -n "$(value "$app/Info.plist" "$key")" ] || die "the app has no $key"
  done
  [ -f "$phone/PrivacyInfo.xcprivacy" ] || die "no privacy manifest in $phone"
  for dir in "$app" "$phone"; do
    expect "$dir/Info.plist" AppGroup "group.$bundle"
    [[ $(codesign -d --entitlements - --xml "$dir" 2>/dev/null) == *">group.$bundle<"* ]] || die "no app group entitlement on $dir"
  done
  [[ $(codesign -d --entitlements - --xml "$phone" 2>/dev/null) == *NSFileProtectionComplete* ]] ||
    die "the widget's data protection entitlement is missing"
  for dir in "$app" "$watch"; do
    [ -f "$dir/PrivacyInfo.xcprivacy" ] || die "no privacy manifest in $dir"
    [ -f "$dir/Assets.car" ] && [[ $(plutil -p "$dir/Info.plist") == *CFBundleIconName* ]] || die "no app icon in $dir"
  done
  if wants_age_range; then
    [[ $(codesign -d --entitlements - --xml "$app" 2>/dev/null) == *"$age_range"* ]] ||
      die "the app is not signed with the Declared Age Range entitlement"
  fi
  local url server_key
  url=$(value "$app/Info.plist" ServerURL)
  server_key=$(value "$app/Info.plist" ServerKey)
  if [ "${STORE:-false}" = true ] || [ -n "$url$server_key" ]; then
    check_server "$url" "$server_key"
    bash "$here/check-demo.sh" "$app" absent
  fi
  # No HealthKit or photo reading in anything that ships.
  bash "$here/check-privacy.sh" --app "$app"
  echo "archive ok: $bundle $version ($build)"
}

upload() {
  need ASC_KEY ASC_KEY_ID ASC_ISSUER_ID
  check_team
  [[ $ASC_KEY_ID =~ ^[A-Z0-9]+$ ]] || die "ASC_KEY_ID should only be capital letters and digits"
  [[ $ASC_KEY == *"BEGIN PRIVATE KEY"* ]] || die "ASC_KEY should be the whole .p8 file, BEGIN and END lines included"
  [ -d "$1" ] || die "no archive at $1"

  umask 077
  # Global, so the exit trap can see it.
  private=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/signing.XXXXXX")
  trap 'rm -rf "$private"' EXIT
  printf '%s\n' "$ASC_KEY" > "$private/AuthKey_$ASC_KEY_ID.p8"
  unset ASC_KEY
  cat > "$private/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$APPLE_TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict>
</plist>
PLIST
  xcodebuild -exportArchive -archivePath "$1" -exportOptionsPlist "$private/ExportOptions.plist" \
    -exportPath "$private/export" -allowProvisioningUpdates \
    -authenticationKeyPath "$private/AuthKey_$ASC_KEY_ID.p8" \
    -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID"
}

case ${1:-} in
  archive) archive ;;
  legal) check_legal "${2:?path to Legal.swift}" ;;
  sign) sign "${2:?path to the archive}" ;;
  check) check "${2:?path to the archive}" ;;
  upload) upload "${2:?path to the archive}" ;;
  *) die "usage: testflight.sh archive | legal <Legal.swift> | sign <archive> | check <archive> | upload <archive>" ;;
esac
