# Running IOI on a real iPhone and Apple Watch

Checked against Apple's pages on 25 December 2026. No step here has been tried on a real device yet, so if something differs, fix this page.

Some words: **Xcode** is Apple's app for building apps. A **simulator** is a pretend iPhone or Watch on your Mac. **Signing** is Xcode stamping the app with your Apple Account so your device will open it. A **bundle ID** is the app's unique name, like `com.yourname.app`. A **scheme** is what to build, picked in the bar at the top of Xcode.

Your iPhone needs iOS 18 or later and your Watch watchOS 11 or later. The Mac downloads take a few hours. The rest fits in one sitting.

## 0. Pick your Xcode first

On the iPhone open **Settings > General > About** and read the iOS version. On the Watch, the same path gives the watchOS version. ([Apple's version table](https://developer.apple.com/support/xcode/))

| Your devices run | Install | Mac needs | Trade-off |
|---|---|---|---|
| iOS and watchOS 26.5 or older | **Xcode 26.6** | macOS Tahoe 26.2 or later 26.x | Same Xcode as GitHub Actions |
| anything newer (26.6+ or 27) | **Xcode 27.3** | macOS Tahoe 26.6 or later | Newer compiler (Swift 6.4) than GitHub Actions. This project has not been built with it |

Install only one. There isn't room for both. If your Mac can't install macOS Tahoe, you can't build this app on it.

## 1. Get the Mac ready

### Free up space

15 to 20 GB free is not enough. **Aim for 60 GB free before you start** (an estimate with headroom, not an Apple figure). Look in **System Settings > General > Storage**, and move large files to an external drive or delete them.

| What | Download | On disk | Source |
|---|---|---|---|
| macOS Tahoe | Software Update shows it | Apple publishes no figure. It also needs temporary room | |
| Xcode | 2.3 GB (26.6), 2.1 GB (27.3), Apple silicon | about 4 to 9 GB | [download sizes](https://xcodereleases.com), [one measurement of 26.2](https://news.ycombinator.com/item?id=46485548) |
| iOS simulator | | about 8 GB, plus about 4 GB of cache | [measured, iOS 26](https://www.macsonar.com/blog/how-much-space-do-ios-simulators-take) |
| watchOS simulator | | about 4 GB | same |
| Device support files and builds | | several GB | estimate |

### Update macOS

1. Back up the Mac.
2. Open **System Settings > General > Software Update** and install **macOS Tahoe**. ([how to upgrade](https://support.apple.com/en-us/122727))
3. If it offers macOS 27 first, **don't take it** if you want Xcode 26.6, which does not support it. Look for Tahoe under the other updates.

Done when **Apple menu > About This Mac** says Tahoe.

### Install Xcode

1. Sign in at [developer.apple.com/download/all](https://developer.apple.com/download/all/) with your Apple Account (free is fine. Accept the developer agreement).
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

You should see your password asked for (nothing shows as you type), two long downloads, and last a line starting `Xcode 26.6` or `Xcode 27.3`.

([Apple: downloading Xcode components](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components))

With 8 GB of memory, close your browser and other apps while building, and run one simulator at a time.

## 2. Get the project and test it

No copy of the code yet? Run `git clone https://github.com/ioiapp/ioi-app.git`. Then `cd` into the folder. Every command below runs from there. The block below installs the same XcodeGen as CI (2.49.1, checksum checked) into your home folder and generates `IOI.xcodeproj`. Run it once. It ends with a line saying the project was created.

```sh
mkdir -p ~/ioi-tools
XCODEGEN_VERSION=2.49.1 \
XCODEGEN_SHA256=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b \
RUNNER_TEMP=~/ioi-tools bash scripts/ci-setup.sh
```

Later, regenerate with `~/ioi-tools/xcodegen/bin/xcodegen generate`.

Only want it on your phone? Skip to section 3. The tests below take a long while: GitHub splits the iPhone ones in two and each half takes about 25 minutes, so allow most of an hour.

Package tests and privacy checks (GitHub runs these on Linux, so they are untried on a Mac):

```sh
for p in IOICore SpikeDetector IOIBackend WalkBy; do swift test --package-path Packages/$p || break; done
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

On a Mac you can also run `bash scripts/ci-test-xcodebuild.sh && bash scripts/testflight-test.sh`, which GitHub runs to check the build scripts. Each ends with `ok`.

**A pass:** every `swift test` reports no failures (skipped tests are normal: some want a local server, and the store pictures only run when asked). The scripts print no `FAIL`. Both test runs end with `** TEST SUCCEEDED **`. Both builds end with `** BUILD SUCCEEDED **`. The store check says `built app: ok (4 binaries)`. The last command prints two matching lines.

## 3. Install on your iPhone and Watch

### Free account or paid?

| | Free Apple Account ("Personal Team") | Apple Developer Program ([99 USD a year](https://developer.apple.com/programs/whats-included/)) |
|---|---|---|
| iPhone app, Watch app, both widgets, Lock Screen button ([App Groups and Data Protection](https://developer.apple.com/help/account/reference/supported-capabilities-ios/)) | Yes | Yes |
| HealthKit (heart-rate catch) | [Yes](https://developer.apple.com/help/account/reference/supported-capabilities-watchos) | Yes |
| How long an install lasts | **7 days**, then build and run again | [Usually up to a year](https://developer.apple.com/documentation/technotes/tn3125-inside-code-signing-provisioning-profiles) |
| Limits | [3 devices, 3 apps per device, 10 App IDs per 7 days](https://developer.apple.com/help/account/basics/about-your-developer-account) | Much higher |
| TestFlight and App Store | No | Yes |

The free account is enough for everything on this page. If you pay for the program, [TestFlight](testflight.md) can put the app on your phone without a cable. This app uses 4 App IDs (app, iPhone widget, Watch app, watch widget) and one app group. A free account needs you to be [at least 13 in Canada and the US, and up to 16 in some countries](https://developer.apple.com/register). Enrolling in the paid program requires being [the legal age of majority](https://developer.apple.com/help/account/membership/program-enrollment/).

### Set your own bundle ID

`com.example.ioi` is a placeholder and won't sign. Pick your own, keep it the same every time, and use it in the first line. The rest puts it in `project.yml`, builds the project, and takes it straight out so it is never committed:

```sh
MYID=com.yourname123.ioi
sed -i '' "s/BUNDLE_ID: com.example.ioi/BUNDLE_ID: $MYID/" project.yml
~/ioi-tools/xcodegen/bin/xcodegen generate
sed -i '' "s/BUNDLE_ID: $MYID/BUNDLE_ID: com.example.ioi/" project.yml
git diff project.yml
open IOI.xcodeproj
```

`git diff` should print nothing, and Xcode opens. Using a real server? Don't run this block. Set `MYID`, then run [step 8 of the server guide](../supabase/README.md#8-point-the-app-at-it), which includes it.

### Choose your team

1. In Xcode open **Xcode > Settings > Apple Accounts** (called Accounts in older versions) and add your Apple Account.
2. Click the blue **IOI** project at the top of the left sidebar. For each of the targets **IOIApp**, **IOIWidget**, **IOIWatch** and **IOIWatchWidget**, open **Signing & Capabilities**, keep "Automatically manage signing" on and choose your name under **Team**. If a **Set Up Signing** button shows, click it and keep the bundle ID that is filled in. ([Apple: signing for devices](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices))

**IOIApp** and **IOIWidget** list the app group `group.` plus your bundle ID. If it shows red, press the refresh button under **App Groups**. Xcode then registers it.

You're done when none of the four shows a red error. Every time you regenerate, do both of these sections again.

### Pair and turn on Developer Mode

1. Unlock the iPhone, connect it to the Mac with a cable, tap **Trust** and enter your passcode. Keep the Watch paired to that iPhone, unlocked and nearby.
2. In Xcode pair the devices: **Window > Devices and Simulators** (Xcode 26) or [Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) (Xcode 27).
3. On each device: **Settings > Privacy & Security**, scroll down to **Developer Mode**, turn it on and tap **Restart**. After the restart, on the iPhone swipe up, tap **Enable** and enter your passcode. On the Watch tap **Turn On**. The switch only appears after pairing has started. ([Apple: Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device))

The first time, Xcode spends a long while preparing the Watch. Keep it charged and on the same Wi-Fi as the Mac. You're done when both devices can be picked in the menu next to the scheme, at the top of Xcode.

### Install

1. Choose scheme **IOIApp** and your iPhone, then press Run (the triangle, top left). The app opens on the phone.
2. If the iPhone says the developer is untrusted: **Settings > General > VPN & Device Management**, tap your account and trust it. Run again.
3. Choose scheme **IOIWatch** and your Watch, then press Run. The app opens on your wrist. It can take several minutes the first time.

**For the heart-rate version:** before running, use **Product > Scheme > Edit Scheme > Run > Build Configuration > Development**, for both schemes. The normal Debug build contains no HealthKit at all.

**For the widget:** touch and hold the watch face, choose Edit, add a complication and pick the IOI app's one. One tap logs an IOI and shows Undo.

**For the iPhone button and widget:** open the app once and sign in. Lock Screen: touch and hold it, **Customize**, tap one of the two bottom buttons' minus, then **+**, and pick **Log an IOI**. Control Center: open it, touch and hold, **Add a Control**. Home Screen: touch and hold, **Edit > Add Widget**, pick the IOI app.

After 7 days on a free account the app stops opening. Plug in and Run again. **Don't delete the app first**, or you lose its data.

## 4. Test what simulators can't prove

### Get ready (once)

- Open the iPhone app and sign in. On demo data: tap **Set up IOI**, use a made-up email such as `me@example.com` and the code `123456`. With a real server, use your own email. **Allow** notifications when asked.
- Open the Watch app once too.
- **On demo data, don't swipe the iPhone app away.** It forgets your sign-in when fully closed, so Siri and the Action button would say "Not logged". Just go to the Home Screen. (**Set up IOI** with the same email brings your entries back.)
- You get one log per 30 seconds and 10 a day. If something says "Already logged", wait and repeat.

### The 10-minute check

- [ ] **Watch to phone, phone locked.** Lock the iPhone, wait a minute, tap **Log an IOI** on the Watch. The Watch buzzes and says "Logged". Within a minute or so "Finish your entry?" shows up. Unlock: one entry on Today, with the time you tapped.
- [ ] **Haptics.** Turn silent mode on. Tap **Log an IOI** on the Watch, tap **OK**, and straight away tap **Log an IOI** again: a success buzz, then a different one with "Already logged". Tap **Log an IOI** on the iPhone: you feel a tap when the mark lands.
- [ ] **Recap sound.** Start music in another app, then play your day: soft notes play over the music, which doesn't stop. With silent mode on there is no sound. Close, Replay and leaving the app stop or restart the tune in step with the picture. Share the video and listen to it: the same tune, in time.
- [ ] **Double tap** (Series 9, Ultra 2 and newer watches that have the gesture. Otherwise skip). On the Watch app's first screen, pinch finger and thumb twice: it logs. Do it again on the "Logged" screen: it closes it, and never undoes.
- [ ] **Siri on iPhone.** Say "Hey Siri, log an IOI" (Siri in English. Say the letters). It answers "Logged." and the entry is on Today. If it doesn't know the app, open the app, wait a few minutes and retry.
- [ ] **Siri on Watch.** Same words to your wrist. It answers "Logged." and the entry reaches the iPhone.
- [ ] **Action button** (iPhone 15 Pro or any newer model that has one. Otherwise skip). **Settings > Action Button**, swipe to **Shortcut**, tap to choose one and pick the IOI app's **Log an IOI** shortcut. Lock the phone and hold the button: "Logged." On an Apple Watch Ultra, try **Settings > Action Button** there too and note whether Log an IOI is offered. We don't know yet.
- [ ] **Lock Screen and Control Center button.** Lock the phone and use the **Log an IOI** button (no Face ID should be asked for). Unlock: one entry on Today, and on the watch count. Note whether the button looks normal on the locked screen. Sign out in the app: the button reads "Open IOI to log".
- [ ] **Home Screen widget.** Tap **Log an IOI** on it: the mark appears there and on Today, without the app opening. Lock the phone and swipe right on the Lock Screen: no marks or numbers. Sign out: the marks are gone.
- [ ] **Camera.** On Today tap **Finish** on an entry, then **Yes, I did**, **No**, **Take selfie**. It asks for the camera once and uses the front one. The selfie is **not** in the Photos app.
- [ ] **Save the video.** Tap **Play your day**, and at the end **Share > Save Video**. Allow adding to Photos. The video is in Photos, plays, and has no selfie or contact in it.
- [ ] **VoiceOver** (the screen reader) on the iPhone: ask Siri to "turn on VoiceOver". Swipe right to move, double-tap to press. Log one entry and finish it: every button says what it does, and nothing traps you. Then "Hey Siri, turn off VoiceOver".
- [ ] **VoiceOver** on the Watch: **Settings > Accessibility > VoiceOver**. Log and **Undo**: both are read out. With VoiceOver on, Undo stays for 30 seconds instead of 10. Turn it off.

For any failure write down: which check, date and time, iOS and watchOS versions, what you did, what each screen said, and take screenshots.

### The watch face button

Add it first (see **For the widget** in section 3).

- [ ] **One tap.** Press the crown to go back to the watch face, then tap the button on the watch face. The app opens, you feel a buzz, it says "Logged" with **Undo** under it, and one entry reaches the iPhone. You never tap **Log an IOI**.
- [ ] **Twice.** Tap the button again within 30 seconds: it says "Already logged" and nothing is added.
- [ ] **Elsewhere.** Repeat once from the Smart Stack (turn the crown on the face) and once on a tinted face. The ring is visible and it logs the same way.

### Invite links

Skip this with only one iPhone: it takes two. Needs a real server ([server guide](../supabase/README.md)) and two accounts in the same age group. On the first phone open **Friends > Invite a friend > Share invite code** (**Share invite link** once there is an invite page) and send it in Messages to the second. Make a new code each time: one works once. Note whether the `ioi://` link can be tapped at all, and try it in any other chat app you use.

| Second phone | Tap the link | Expected |
|---|---|---|
| App installed, signed in | | The app opens with the code filled in. Nothing is sent until you tap **Add friend**. |
| App installed, signed out | | The first screen says you opened an invite. Set up or sign in, then the code is offered. Nothing is sent before **Add friend**. |
| App not installed | | Nothing opens. The message still shows the code. Install, set up, then **Friends > I have a code** and type it. |

If `INVITE_PAGE` is set in `project.yml`, the message carries a web address instead. Without the app it opens a page showing the code. With it, the page's **Open in IOI** button opens the app.

### Two people, two phones

Skip this with only one iPhone. Also needs a real server. Call the phones A and B, each signed in with its own email, both 18 or over (or both 14 to 17). A free Apple Account installs on 3 devices, so both phones and one Watch fit.

- [ ] **Invite.** A shares a code. B types it under **Friends > I have a code** and taps **Add friend**. B sees "Request sent".
- [ ] **Accept.** A opens **Friends**, taps **1 friend request**, then **Accept**. Each sees the other under **Your friends**.
- [ ] **Board.** Both log one entry and finish it. On **Board**, both names show on both phones with the same points.
- [ ] **React.** A taps **Play your day** and posts it. B opens **Friends**, plays it and taps a reaction. A reopens the app and sees B's name and the reaction. No selfie or contact shows on B.
- [ ] **Weekly card.** A taps B's name on **Friends**, then **I did this**. B taps A's name and sees the same card, with no sign of A's tick. B taps **I did this**. Both now read "You both did it this week" once reopened.
- [ ] **Block.** B taps the button beside A's name, then **Block**. A is gone from B's friends, feed and board, and B from A's once A reopens the app. A is not told.
- [ ] **Unblock.** B opens **You > Blocked people > Unblock**. They are still not friends.

### If you have longer

| # | Test and steps | Expected |
|---|---|---|
| 1 | **Out of range.** Turn Wi-Fi off on the iPhone and leave it far away (turn it off if you can't get far enough). Log on the Watch. | "Will sync" on the Watch. Back together, open both apps: one entry with the original time, and the label goes. |
| 2 | **Phone off.** Switch the iPhone off, log twice (30 s apart), switch it on, unlock, open both apps (sign in again on demo data). | Both entries, original times, no duplicates. |
| 3 | **Undo, phone near.** Log, tap Undo within 10 seconds. | No entry left on either device. The Watch count goes back. A notification may still be there. |
| 4 | **Undo, phone away.** As test 1, but tap Undo before reconnecting. | The entry never stays on the phone. |
| 5 | **Camera refused.** Turn camera access off in Settings, then finish another entry and answer **Yes, I did**. | "Camera is off" and a way into Settings. |
| 6 | **Notification tap.** Tap "Finish your entry?". | The app opens that entry's next question. |
| 7 | **App closed** (real server only). Swipe the iPhone app away, log on the Watch, then use Siri or the Action button on the locked phone. | All arrive, once each. |

### Heart-rate tests (Development build)

The thresholds are provisional. A missing prompt is a useful result, not necessarily a bug.

| # | Test and steps | Expected | Also write down if it fails |
|---|---|---|---|
| 8 | **Permissions.** Tap Start session and allow Health and Motion. | A running timer and "Catch on". After a minute without a reading it says "No heart rate". If you refuse, a message says it is off and why. | The exact message |
| 9 | **No prompt while moving.** After 4 minutes of a session, walk briskly or climb stairs. | No question. | What you were doing when it asked |
| 10 | **Prompt.** Sit still for at least 5 minutes, then raise your pulse without moving your wrist (hard leg squeeze for about a minute). | A buzz and "Catch an IOI?" if your pulse rose by about 15 quickly (well under a minute) and stayed up for at least a minute. **Yes, log it** saves an entry timed when the watch asked, about a minute after the jump. | Resting and peak heart rate from the Health app |
| 11 | **Prompt expiry and cooldown.** Ignore a prompt for 2 minutes, then repeat test 10 within 15 minutes. | It disappears, and no second prompt comes. | Times of both |
| 12 | **90 minute session and battery.** Charge to 100%, start a session, wear the Watch normally, wrist down most of the time. Note battery at 0, 45 and 90 minutes. | The session ends by itself at 90 minutes. No workout is saved in the Fitness app. | Watch model and battery health, percentages, when the app stopped. No target is set yet. Flag more than 30% used |
