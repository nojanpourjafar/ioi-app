#!/usr/bin/env bash
# Checks testflight.sh against a made-up archive and a stand-in xcodebuild. Needs macOS.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export RUNNER_TEMP=$tmp
cd "$tmp" # so a generated entitlements file in the repository can't change the result
unset BUNDLE_ID BUILD_NUMBER APPLE_TEAM_ID SERVER_URL SERVER_KEY STORE DRY_RUN ASC_KEY ASC_KEY_ID ASC_ISSUER_ID

plist() { # file, keys as JSON
  printf '%s' "$2" | plutil -convert binary1 -o "$1" -
}
bundle() { # dir, name, bundle ID, extra JSON keys
  mkdir -p "$1"
  cp /bin/ls "$1/$2"
  plist "$1/Info.plist" "{\"CFBundleExecutable\":\"$2\",\"CFBundleIdentifier\":\"$3\",\"CFBundleShortVersionString\":\"0.1.0\",\"CFBundleVersion\":\"7.1\"$4}"
}
app=$tmp/good.xcarchive/Products/Applications/IOIApp.app
bundle "$app" IOIApp a.b.c ',"ITSAppUsesNonExemptEncryption":false,"CFBundleURLTypes":[{"CFBundleURLName":"a.b.c"}],"AppGroup":"group.a.b.c","NSCameraUsageDescription":"x","NSPhotoLibraryAddUsageDescription":"x","CFBundleIconName":"AppIcon"'
bundle "$app/PlugIns/IOIWidget.appex" IOIWidget a.b.c.widget ',"AppGroup":"group.a.b.c"'
bundle "$app/Watch/IOIWatch.app" IOIWatch a.b.c.watchkitapp ',"WKCompanionAppBundleIdentifier":"a.b.c","CFBundleIconName":"AppIcon"'
bundle "$app/Watch/IOIWatch.app/PlugIns/IOIWatchWidget.appex" IOIWatchWidget a.b.c.watchkitapp.widget ''
for dir in "$app" "$app/Watch/IOIWatch.app"; do touch "$dir/PrivacyInfo.xcprivacy" "$dir/Assets.car"; done
touch "$app/PlugIns/IOIWidget.appex/PrivacyInfo.xcprivacy"
BUNDLE_ID=a.b.c bash "$here/testflight.sh" sign "$tmp/good.xcarchive" > "$tmp/out" 2>&1 || { cat "$tmp/out"; echo "signing failed"; exit 1; }

check() { BUNDLE_ID=a.b.c BUILD_NUMBER=7.1 bash "$here/testflight.sh" check "$1" > "$tmp/out" 2>&1; }
check "$tmp/good.xcarchive" || { cat "$tmp/out"; echo "a good archive failed"; exit 1; }

broken() { # expected message, command run inside a copy of the app
  rm -rf "$tmp/bad.xcarchive"
  cp -R "$tmp/good.xcarchive" "$tmp/bad.xcarchive"
  (cd "$tmp/bad.xcarchive/Products/Applications/IOIApp.app" && eval "$2")
  if check "$tmp/bad.xcarchive"; then echo "passed despite: $2"; exit 1; fi
  grep -qF -- "$1" "$tmp/out" || { echo "wanted '$1' for: $2"; cat "$tmp/out"; exit 1; }
}
broken "missing from the archive" 'rm -rf Watch'
broken "WKCompanionAppBundleIdentifier" 'plutil -replace WKCompanionAppBundleIdentifier -string com.example.ioi Watch/IOIWatch.app/Info.plist'
broken "CFBundleVersion" 'plutil -replace CFBundleVersion -string 1 Watch/IOIWatch.app/PlugIns/IOIWatchWidget.appex/Info.plist'
broken "ITSAppUsesNonExemptEncryption" 'plutil -remove ITSAppUsesNonExemptEncryption Info.plist'
broken "no NSCameraUsageDescription" 'plutil -remove NSCameraUsageDescription Info.plist'
broken "no privacy manifest" 'rm Watch/IOIWatch.app/PrivacyInfo.xcprivacy'
broken "no app icon" 'rm Assets.car'
broken "missing from the archive" 'rm -rf PlugIns/IOIWidget.appex'
broken "no privacy manifest" 'rm PlugIns/IOIWidget.appex/PrivacyInfo.xcprivacy'
broken "no app group entitlement" 'codesign --force --sign - PlugIns/IOIWidget.appex'
broken "data protection entitlement is missing" 'printf "<plist version=\"1.0\"><dict><key>com.apple.security.application-groups</key><array><string>group.a.b.c</string></array></dict></plist>" > "$tmp/group.plist" && codesign --force --sign - --entitlements "$tmp/group.plist" PlugIns/IOIWidget.appex'
broken "health or photo-read key" 'plutil -insert NSHealthShareUsageDescription -string x Watch/IOIWatch.app/Info.plist'

refuses() { # expected message, command
  if (eval "$2") > "$tmp/out" 2>&1; then echo "did not refuse: $2"; exit 1; fi
  grep -qF -- "$1" "$tmp/out" || { echo "wanted '$1' for: $2"; cat "$tmp/out"; exit 1; }
}
script=$here/testflight.sh
refuses "APPLE_TEAM_ID is not set" 'BUILD_NUMBER=1 bash "$script" archive'
refuses "your own bundle ID" 'BUILD_NUMBER=1 APPLE_TEAM_ID=ABCDE12345 bash "$script" archive'
refuses "secret key" 'BUILD_NUMBER=1 DRY_RUN=true SERVER_KEY=sb_secret_x bash "$script" archive'
url=https://abcdefghijkl.supabase.co key=sb_publishable_abcdefghij0123456789
store="BUILD_NUMBER=1 DRY_RUN=true STORE=true"
refuses "set both SERVER_URL and SERVER_KEY" "$store"' bash "$script" archive'
refuses "set both SERVER_URL and SERVER_KEY" 'BUILD_NUMBER=1 DRY_RUN=true SERVER_URL=$url bash "$script" archive'
refuses "set both SERVER_URL and SERVER_KEY" 'BUILD_NUMBER=1 DRY_RUN=true SERVER_KEY=$key bash "$script" archive'
for bad in http://abcdefghijkl.supabase.co https://your-project.supabase.co https://api.example.com https://127.0.0.1 https://ci.invalid; do
  refuses "not a real server's address" "$store SERVER_URL=$bad"' SERVER_KEY=$key bash "$script" archive'
done
for bad in sb_publishable_ sb_publishable_... sb_publishable_your_key_goes_here_please; do
  refuses "looks like a placeholder" "$store"' SERVER_URL=$url'" SERVER_KEY=$bad"' bash "$script" archive'
done
refuses "secret key" "$store"' SERVER_URL=$url SERVER_KEY=eyJhbGciOiJIUzI1NiJ9 bash "$script" archive'

# Legal pages still to be filled in never reach the store.
printf 'let companyName = "[COMPANY NAME]"\n' > "$tmp/Legal.swift"
refuses "still have placeholders" 'bash "$script" legal "$tmp/Legal.swift"'
printf 'let companyName = "A Company"\n' > "$tmp/Legal.swift"
bash "$script" legal "$tmp/Legal.swift" || { echo "refused filled-in legal pages"; exit 1; }

# The built app is checked too: the server it names, and no demo left in it once it names one.
served() { # address, extra command run inside the app
  rm -rf "$tmp/served.xcarchive"
  cp -R "$tmp/good.xcarchive" "$tmp/served.xcarchive"
  (cd "$tmp/served.xcarchive/Products/Applications/IOIApp.app" &&
    plutil -insert ServerURL -string "$1" Info.plist && plutil -insert ServerKey -string "$key" Info.plist && eval "${2:-:}" &&
    BUNDLE_ID=a.b.c bash "$here/testflight.sh" sign "$tmp/served.xcarchive")
}
served "$url"
STORE=true check "$tmp/served.xcarchive" || { cat "$tmp/out"; echo "a good store archive failed"; exit 1; }
refuses "set both SERVER_URL and SERVER_KEY" 'STORE=true BUNDLE_ID=a.b.c bash "$script" check "$tmp/good.xcarchive"'
served https://your-project.supabase.co
refuses "not a real server's address" 'BUNDLE_ID=a.b.c bash "$script" check "$tmp/served.xcarchive"'
served "$url" 'echo taylor@example.com > leftover'
refuses "demo data in a build with a server" 'BUNDLE_ID=a.b.c bash "$script" check "$tmp/served.xcarchive"'
bash "$here/check-demo.sh" "$tmp/good.xcarchive" present > "$tmp/out" 2>&1 && { echo "found a demo that isn't there"; exit 1; }
printf 'taylor@example.com casey@example.com' > "$tmp/served.xcarchive/leftover"
bash "$here/check-demo.sh" "$tmp/served.xcarchive" present > "$tmp/out" 2>&1 || { cat "$tmp/out"; echo "missed the demo"; exit 1; }

refuses "ASC_KEY is not set" 'bash "$script" upload "$tmp/good.xcarchive"'

# A stand-in xcodebuild: the key is readable only by us while it runs, and gone afterwards.
mkdir "$tmp/bin"
cat > "$tmp/bin/xcodebuild" <<'FAKE'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  if [ "$1" = -authenticationKeyPath ]; then stat -f %Lp "$2" > "$RUNNER_TEMP/mode"; fi
  shift
done
[ -z "${ASC_KEY:-}" ] || { echo "the key is in xcodebuild's environment"; exit 3; }
exit "${FAKE_STATUS:-0}"
FAKE
chmod +x "$tmp/bin/xcodebuild"
for status in 0 70; do
  got=0
  PATH="$tmp/bin:$PATH" FAKE_STATUS=$status APPLE_TEAM_ID=ABCDE12345 ASC_KEY_ID=KEY123 ASC_ISSUER_ID=issuer \
    ASC_KEY="-----BEGIN PRIVATE KEY----- not a real one" bash "$script" upload "$tmp/good.xcarchive" > "$tmp/out" 2>&1 || got=$?
  [ "$got" = "$status" ] || { cat "$tmp/out"; echo "upload exit $got, wanted $status"; exit 1; }
  [ "$(cat "$tmp/mode")" = 600 ] || { echo "the key file was not private"; exit 1; }
  [ -z "$(find "$tmp" -name '*.p8' -o -name 'signing.*')" ] || { echo "signing files left behind"; exit 1; }
done

# The archive is signed ad-hoc so the upload can keep the entitlements. The age range one only once it is on.
entitled() { codesign -d --entitlements - --xml "$1" 2>/dev/null; }
[[ $(entitled "$app") != *declared-age-range* ]] || { echo "age range signed while switched off"; exit 1; }
printf '#!/usr/bin/env bash\nmkdir -p build && cp -R "$RUNNER_TEMP/good.xcarchive" build/IOI.xcarchive\n' > "$tmp/bin/xcodebuild"
mkdir Generated
printf '%s' '{"com.apple.developer.declared-age-range":true}' | plutil -convert xml1 -o Generated/App.entitlements - # codesign only reads XML
refuses "not signed with the Declared Age Range" 'BUNDLE_ID=a.b.c bash "$script" check "$tmp/good.xcarchive"'
PATH="$tmp/bin:$PATH" DRY_RUN=true BUNDLE_ID=a.b.c BUILD_NUMBER=7.1 bash "$script" archive > "$tmp/out" 2>&1 ||
  { cat "$tmp/out"; echo "signing the archive failed"; exit 1; }
signed=build/IOI.xcarchive/Products/Applications/IOIApp.app
codesign --verify --deep --strict "$signed" || { echo "the signature is broken"; exit 1; }
[[ $(entitled "$signed") == *declared-age-range* ]] || { echo "the age range entitlement is not in the signature"; exit 1; }
for dir in "$signed" "$signed/PlugIns/IOIWidget.appex"; do
  [[ $(entitled "$dir") == *">group.a.b.c<"* ]] || { echo "no app group in the signature of $dir"; exit 1; }
done
[[ $(entitled "$signed/PlugIns/IOIWidget.appex") == *NSFileProtectionComplete* ]] ||
  { echo "the widget's data protection is not in the signature"; exit 1; }
echo ok
