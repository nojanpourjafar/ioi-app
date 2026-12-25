# Running Said Hello on a real iPhone and Apple Watch

Checked against Apple's pages on 25 December 2026. No step here has been tried on a real device yet, so if something differs, fix this page.

Your iPhone needs iOS 18 or later and your Watch watchOS 11 or later. The Mac downloads take a few hours; the rest fits in one sitting.

## 0. Pick your Xcode first

On the iPhone open **Settings > General > About** and read the iOS version. On the Watch, the same path gives the watchOS version. ([Apple's version table](https://developer.apple.com/support/xcode/))

| Your devices run | Install | Mac needs | Trade-off |
|---|---|---|---|
| iOS and watchOS 26.5 or older | **Xcode 26.6** | macOS Tahoe 26.2 or later 26.x | Same Xcode as GitHub Actions |
| anything newer (26.6+ or 27) | **Xcode 27.3** | macOS Tahoe 26.6 or later | Newer compiler (Swift 6.4) than GitHub Actions; this project has not been built with it |

Install only one. There isn't room for both.

## 1. Get the Mac ready

### Free up space

19 GB is not enough. **Aim for 60 GB free before you start** (an estimate with headroom, not an Apple figure). Look in **System Settings > General > Storage**, and move large files to an external drive or delete them.

| What | Download | On disk | Source |
|---|---|---|---|
| macOS Tahoe | Software Update shows it | Apple publishes no figure; it also needs temporary room | |
| Xcode | 2.3 GB (26.6), 2.1 GB (27.3), Apple silicon | about 4 to 9 GB | [download sizes](https://xcodereleases.com), [one measurement of 26.2](https://news.ycombinator.com/item?id=46485548) |
| iOS simulator | | about 8 GB, plus about 4 GB of cache | [measured, iOS 26](https://www.macsonar.com/blog/how-much-space-do-ios-simulators-take) |
| watchOS simulator | | about 4 GB | same |
| Device support files and builds | | several GB | estimate |

### Update macOS

1. Back up the Mac.
2. Open **System Settings > General > Software Update** and install **macOS Tahoe**. ([how to upgrade](https://support.apple.com/en-us/122727))
3. If it offers macOS 27 first, **don't take it** if you want Xcode 26.6, which does not support it. Look for Tahoe under the other updates.

### Install Xcode

1. Sign in at [developer.apple.com/download/all](https://developer.apple.com/download/all/) with your Apple Account (free is fine; accept the developer agreement).
2. Download the Xcode version from step 0, the Apple silicon `.xip`.
3. Double-click it to unpack, move `Xcode.app` to Applications, then delete the `.xip` and empty the Bin.
4. In Terminal:

```sh
sudo xcode-select -s /Applications/Xcode.app
sudo xcodebuild -license accept
sudo xcodebuild -runFirstLaunch
xcodebuild -downloadPlatform iOS
xcodebuild -downloadPlatform watchOS
xcodebuild -version
```

([Apple: downloading Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components))

With 8 GB of memory, close your browser and other apps while building, and run one simulator at a time.

## 2. Run all the tests on the Mac

From the repository folder. The first block installs the same XcodeGen as CI (2.49.1, checksum checked) into your home folder and generates `IOI.xcodeproj`. Run it once.

```sh
mkdir -p ~/ioi-tools
XCODEGEN_VERSION=2.49.1 \
XCODEGEN_SHA256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b \
RUNNER_TEMP=~/ioi-tools bash scripts/ci-setup.sh
```

Later, regenerate with `~/ioi-tools/xcodegen/bin/xcodegen generate`.

Package tests and privacy checks (GitHub runs these on Linux, so they are untried on a Mac):

```sh
for p in IOICore SpikeDetector IOIBackend; do swift test --package-path Packages/$p || break; done
bash scripts/check-privacy.sh && bash scripts/test-check-privacy.sh && bash scripts/test-rename-screenshots.sh
```

iPhone and Watch tests:

```sh
xcodebuild test -project IOI.xcodeproj -scheme IOIApp \
  -destination "platform=iOS Simulator,name=iPhone 17,OS=26.5"

watch=$(xcrun simctl list devices available -j | jq -er '[.devices["com.apple.CoreSimulator.SimRuntime.watchOS-26-5"][] | select(.name == "Apple Watch Series 11 (46mm)")][0].udid')
xcodebuild test -project IOI.xcodeproj -scheme IOIWatch -destination "platform=watchOS Simulator,id=$watch" \
  -retry-tests-on-failure -test-iterations 2
```

On Xcode 27.3 you have newer simulators. Use `OS=latest` in the first command, and in the `watch=` line replace `26-5` with your watchOS version (see `xcrun simctl list runtimes`). GitHub Actions remains the check on 26.5.

The store build and the heart-rate build:

```sh
xcodebuild build -project IOI.xcodeproj -scheme IOIApp -configuration Release \
  -destination "generic/platform=iOS Simulator" -derivedDataPath build/release
bash scripts/check-privacy.sh --app build/release/Build/Products/Release-iphonesimulator/IOIApp.app

xcodebuild build -project IOI.xcodeproj -scheme IOIWatch -configuration Development \
  -destination "generic/platform=watchOS Simulator" -derivedDataPath build/development
plutil -p build/development/Build/Products/Development-watchsimulator/IOIWatch.app/Info.plist | grep -E 'NSHealthShare|workout-processing'
```

**A pass:** every `swift test` reports no failures; the scripts print no `FAIL`; both test runs end with `** TEST SUCCEEDED **`; both builds end with `** BUILD SUCCEEDED **`; the store check says `built app: ok (3 binaries)`; the last command prints two matching lines.

## 3. Install on your iPhone and Watch

### Free account or paid?

| | Free Apple Account ("Personal Team") | Apple Developer Program ([99 USD a year](https://developer.apple.com/programs/whats-included/)) |
|---|---|---|
| iPhone app, Watch app, watch face widget | Yes | Yes |
| HealthKit (heart-rate catch) | [Yes](https://developer.apple.com/help/account/reference/supported-capabilities-watchos) | Yes |
| How long an install lasts | **7 days**, then build and run again | [Usually up to a year](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) |
| Limits | [3 devices, 3 apps per device, 10 App IDs per 7 days](https://developer.apple.com/help/account/basics/about-your-developer-account) | Much higher |
| TestFlight and App Store | No | Yes |

The free account is enough for everything on this page. This app uses 3 App IDs (app, Watch app, widget). Enrolling in the paid programme requires being [the legal age of majority](https://developer.apple.com/help/account/membership/program-enrollment/).

### Set your own bundle ID and team

`com.example.ioi` is a placeholder and won't sign.

1. In `project.yml`, change only `BUNDLE_ID: com.example.ioi` to something unique to you, like `com.yourname123.saidhello`. Keep it the same every time.
2. Run `~/ioi-tools/xcodegen/bin/xcodegen generate`.
3. **Change `project.yml` back straight away**, so your ID is never committed. The generated project keeps it, and Git ignores that project.
4. `open IOI.xcodeproj`. In **Xcode > Settings > Apple Accounts** (called Accounts in older versions), add your Apple Account.
5. Select the project, then for each of **IOIApp**, **IOIWatch** and **IOIWatchWidget** open **Signing & Capabilities**, keep "Automatically manage signing" on and choose your team. Don't type a bundle ID here. ([Apple: signing for devices](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices))

Every time you regenerate, repeat steps 1 to 5.

### Pair and turn on Developer Mode

1. Unlock the iPhone, connect it to the Mac with a cable and tap **Trust**. Keep the Watch paired to that iPhone, unlocked and nearby.
2. In Xcode pair the devices: **Window > Devices and Simulators** (Xcode 26) or [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) (Xcode 27).
3. On each device: **Settings > Privacy & Security > Developer Mode**, turn it on, restart, then confirm. The switch only appears after pairing has started. ([Apple: Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device))

The first time, Xcode spends a long while preparing the Watch. Keep it charged and on the same Wi-Fi as the Mac.

### Install

1. Choose scheme **IOIApp** and your iPhone, then press Run.
2. If the iPhone says the developer is untrusted: **Settings > General > VPN & Device Management**, tap your account and trust it. Run again.
3. Choose scheme **IOIWatch** and your Watch, then press Run.

**For the heart-rate version:** before running, use **Product > Scheme > Edit Scheme > Run > Build Configuration > Development**, for both schemes. The normal Debug build contains no HealthKit at all.

**For the widget:** touch and hold the watch face, choose Edit, add a complication and pick Said Hello. It only opens the app.

After 7 days on a free account the app stops opening. Plug in and Run again. **Don't delete the app first**, or you lose its data.

## 4. Test what simulators can't prove

### Before you start

- On the iPhone choose **Set up Said Hello** and register a made-up email such as `me@example.com`, code `123456`. This gives an empty account and is the only path that asks for notification permission. **Allow** it.
- With no server set, the app runs on demo data that forgets your session when the app is fully restarted. Choose **I have an account** and use the same email again (it may ask for your name again). Your entries are still on the phone.
- For the same reason, **don't swipe the iPhone app away** during tests 1 to 6: just go to the Home Screen. Delivery to a fully closed app can only be judged once a real server is set in `project.yml`.
- The app allows one log per 30 seconds and 10 a day. Deleted and undone ones don't count.

For any failure write down: test number, date and time, iOS and watchOS versions, build (Debug or Development), what you did, what each screen said, and take screenshots.

| # | Test and steps | Expected | Also write down if it fails |
|---|---|---|---|
| 1 | **Normal delivery.** iPhone app open. Log on the Watch. | Watch says "Logged". Entry appears on Today within seconds, with the tap time. | How long you waited; whether reopening the app made it appear |
| 2 | **Phone locked.** Open the app, go Home, lock the iPhone, wait 2 minutes, log on the Watch. | Watch says "Logged". "Finish your entry?" arrives within a minute or so (on the Watch or the iPhone). After unlocking, one entry with the tap time. | Whether it showed up only after opening the app |
| 3 | **Out of range.** Turn Wi-Fi off on the iPhone and leave it far away (turn it off if you can't get far enough). Log on the Watch. | "Will sync", and "Will sync" on the Watch home screen. Back together, open both apps: one entry with the original time, and the label goes. | Distance, Wi-Fi and Bluetooth state, how long the label stayed |
| 4 | **Phone off.** Switch the iPhone off, log twice (30 s apart), switch it on, unlock, open both apps, sign in again. | Both entries, original times, no duplicates. | Which were missing or doubled |
| 5 | **Undo, phone near.** Log, tap Undo within 10 seconds. | No entry left on either device; the Watch count goes back. A "Finish your entry?" notification may still be there. | Counts on both |
| 6 | **Undo, phone away.** As test 3, but tap Undo before reconnecting. Reconnect. | The entry never stays on the phone. | Counts on both, whether a notification appeared |
| 7 | **Haptics.** Silent mode on. Log on the Watch; tap Log on the iPhone. | A success tap on the wrist; a single medium tap from the phone. | Watch haptic strength and iPhone System Haptics settings |
| 8 | **Camera.** Finish an entry, reach "Selfie for the recap?", take one. Then check the Photos app. Turn camera access off in Settings and try on another entry. | Front camera, permission asked once, selfie appears in your recap but not in Photos. With access off: "Camera is off" and a way into Settings. | Which screen, rotation or black preview |
| 9 | **Recap export.** Play your day, save or share the video. | The file plays, and contains no selfie or contact. | The error text and your free storage |
| 10 | **Notification tap.** After test 2, tap the notification on the iPhone. | The app opens that entry's next question. | Where you tapped (phone or Watch) and what opened |

### Heart-rate tests (Development build)

The thresholds are provisional. A missing prompt is a useful result, not necessarily a bug.

| # | Test and steps | Expected | Also write down if it fails |
|---|---|---|---|
| 11 | **Permissions.** Tap Start session and allow Health and Motion. | A running timer and "Heart-rate catch on". If you refuse, a message says it is off and why. | The exact message |
| 12 | **No prompt while moving.** After 4 minutes of a session, walk briskly or climb stairs. | No question. | What you were doing when it asked |
| 13 | **Prompt.** Sit still for at least 5 minutes, then raise your pulse without moving your wrist (hard leg squeeze for about a minute). | A buzz and "Catch an IOI?" if your pulse rose by about 15 within 90 seconds and stayed up for at least 25. **Yes, log it** saves an entry timed at the jump. | Resting and peak heart rate from the Health app |
| 14 | **Prompt expiry and cooldown.** Ignore a prompt for 2 minutes, then repeat test 13 within 15 minutes. | It disappears, and no second prompt comes. | Times of both |
| 15 | **90 minute session and battery.** Charge to 100%, start a session, wear the Watch normally, wrist down most of the time. Note battery at 0, 45 and 90 minutes. | The session ends by itself at 90 minutes. No workout is saved in the Fitness app. | Watch model and battery health, percentages, when the app stopped. No target is set yet; flag more than 30% used |
