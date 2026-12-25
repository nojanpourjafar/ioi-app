# Said Hello

Said Hello is an iPhone and Apple Watch app for logging indicators of interest (IOIs): the glance across the room, the smile you weren't sure about. You tap your watch when it happens, and at the end of the day the app plays it all back.

![Five iPhone screens: today's count, the approach question, the recap, the friends feed and the leaderboard](docs/images/iphone.png)

I built it around one question: did you go say hello? An IOI is worth 1 point and an approach is worth 3 more, however it goes.

It's a work in progress and not on the App Store yet. Right now it runs on demo data with made up friends, so you can try it without an account or a server.

## How it works

<img src="docs/images/watch.png" alt="Two Apple Watch screens: the Log IOI button and the logged confirmation with Undo" width="320" align="right">

1. **Log it.** One tap on the watch or phone. You get 10 seconds to undo.
2. **Finish it later.** The phone asks if you approached, if you got a contact, and if you want a selfie for the recap. You can skip any of it.
3. **Watch your day.** Your entries turn into a short animated recap that you can post to friends or export as a vertical video.
4. **Compare weeks.** The leaderboard shows IOIs and approaches for you and your friends, and resets every Monday.

If the watch can't reach your phone, it keeps the entry and sends it again until the phone confirms it's saved.

## What stays on your phone

Instagram handles, phone numbers and selfies never get uploaded. Your selfies play in your own recap on your phone, but they're left out of the exported video and the version your friends see. Contacts never show up in a recap at all.

The types that hold contacts live in a separate module that the server code isn't allowed to import, and a script checks that on every push that touches the app.

Friends always see your name, counts and score. They only see the times of a day if you post it.

The app is for ages 14 and up. Teens and adults can't add each other, and the database enforces that using the birth date each person enters.

## Try it

You need a Mac with Xcode 26.6 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/nojanpourjafar/ioi-app.git
cd ioi-app
xcodegen generate
open IOI.xcodeproj
```

Pick the `IOIApp` scheme and an iPhone simulator, then run. There are two ways in:

- **Start fresh:** tap "Set up Said Hello" and use any made up email. The demo shows you the code on screen.
- **See a full week:** tap "I have an account" and sign in with `alex@example.com` and the code `123456`.

To put it on your own iPhone and Apple Watch, follow [the device guide](docs/device-testing.md). It covers which Xcode you need, signing and what to test.

## Tests

```sh
xcodebuild test -project IOI.xcodeproj -scheme IOIApp -destination "platform=iOS Simulator,name=iPhone 17"
swift test --package-path Packages/IOICore
bash scripts/check-privacy.sh
```

The first command taps through the app the way a person would, from sign up to deleting the account. GitHub Actions also tests the watch app, the packages and the database, and saves screenshots of the phone and watch screens from each run.

## Where things are

| Folder | What's in it |
|---|---|
| `App` | The iPhone app: screens, storage and the recap |
| `Watch`, `WatchWidget` | The watch app and its watch face shortcut |
| `Packages/IOICore` | Entries, scoring and day rules, with no Apple frameworks |
| `Packages/IOIBackend` | The demo server and the Supabase client |
| `Packages/SpikeDetector` | Finds heart rate jumps while you're standing still |
| `supabase` | Tables, access rules and their tests |
| `design` | Mockups, icon and style notes |

## What's left

- **Live server:** sign up is written for Supabase but nothing is hosted yet. Set `SERVER_URL` and `SERVER_KEY` (the publishable key, never a secret one) in `project.yml` to a project with the migrations in `supabase` applied. Leave them empty for demo data.
- **Real devices:** the app has only run in simulators so far, not on an iPhone or Apple Watch.
- **Heart rate prompt:** "did you just catch an IOI?" is only in the `Development` build and hasn't been tuned on a real wrist.
- **Policies:** the drafts in `store` haven't been reviewed by a lawyer.
