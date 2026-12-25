#!/usr/bin/env bash
# Builds the app for TestFlight. Run from the repository folder, after XcodeGen.
#   testflight.sh archive          unsigned archive in build/IOI.xcarchive, then checked
#   testflight.sh check <archive>  what App Store Connect would refuse, plus the privacy checks
#   testflight.sh upload <archive> signs in Apple's cloud and uploads (needs the API key)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)

die() { echo "error: $*" >&2; exit 1; }
need() { for name in "$@"; do [ -n "${!name:-}" ] || die "$name is not set (see docs/testflight.md)"; done; }

# XcodeGen writes this once project.yml gives the app entitlements (docs/testflight.md). Until then it isn't there.
entitlements=Generated/App.entitlements

# An unsigned archive carries no entitlements and the upload can only keep what a signature holds, so
# sign it with no identity (ad-hoc), inside out.
sign_adhoc() {
  local app=build/IOI.xcarchive/Products/Applications/IOIApp.app
  codesign --force --sign - "$app/Watch/IOIWatch.app/PlugIns/IOIWatchWidget.appex"
  codesign --force --sign - "$app/Watch/IOIWatch.app"
  codesign --force --sign - --entitlements "$entitlements" "$app"
}

check_team() {
  need APPLE_TEAM_ID
  [[ $APPLE_TEAM_ID =~ ^[A-Z0-9]{10}$ ]] || die "APPLE_TEAM_ID should be 10 capital letters and digits"
}

archive() {
  local bundle=${BUNDLE_ID:-com.example.ioi}
  need BUILD_NUMBER
  [[ $bundle =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]] || die "BUNDLE_ID is not a bundle ID: $bundle"
  # An old service_role key doesn't start with sb_secret_, so only the publishable form is let in.
  [[ -z ${SERVER_KEY:-} || $SERVER_KEY == sb_publishable_* ]] ||
    die "SERVER_KEY is not the publishable key (sb_publishable_...). Never use a secret key here."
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
  [ ! -f "$entitlements" ] || sign_adhoc
  BUNDLE_ID=$bundle check build/IOI.xcarchive
}

value() { local out; out=$(plutil -extract "$2" raw -o - "$1" 2>/dev/null) && printf "%s" "$out" || true; } # plist, key path; plutil prints errors on stdout
expect() { # plist, key path, wanted
  local got
  got=$(value "$1" "$2")
  [ "$got" = "$3" ] || die "$1: $2 is '$got', wanted '$3'"
}

check() {
  local bundle=${BUNDLE_ID:-com.example.ioi}
  local app=$1/Products/Applications/IOIApp.app
  local watch=$app/Watch/IOIWatch.app
  local widget=$watch/PlugIns/IOIWatchWidget.appex
  local dir key
  for dir in "$app" "$watch" "$widget"; do
    [ -f "$dir/Info.plist" ] || die "missing from the archive: $dir"
  done

  expect "$app/Info.plist" CFBundleIdentifier "$bundle"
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
  for dir in "$watch" "$widget"; do
    expect "$dir/Info.plist" CFBundleShortVersionString "$version"
    expect "$dir/Info.plist" CFBundleVersion "$build"
  done

  for key in NSCameraUsageDescription NSPhotoLibraryAddUsageDescription; do
    [ -n "$(value "$app/Info.plist" "$key")" ] || die "the app has no $key"
  done
  for dir in "$app" "$watch"; do
    [ -f "$dir/PrivacyInfo.xcprivacy" ] || die "no privacy manifest in $dir"
    [ -f "$dir/Assets.car" ] && [[ $(plutil -p "$dir/Info.plist") == *CFBundleIconName* ]] || die "no app icon in $dir"
  done
  if [ -f "$entitlements" ]; then
    [[ $(codesign -d --entitlements - --xml "$app" 2>/dev/null) == *com.apple.developer.declared-age-range* ]] ||
      die "the app is not signed with the Declared Age Range entitlement"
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
  check) check "${2:?path to the archive}" ;;
  upload) upload "${2:?path to the archive}" ;;
  *) die "usage: testflight.sh archive | check <archive> | upload <archive>" ;;
esac
