# Said Hello

Said Hello is an iPhone and Apple Watch app for logging indicators of interest (IOIs): the glance across the room, the smile you weren't sure about. You tap your watch when it happens, and at the end of the day the app plays it all back.

I built it around one question: did you go say hello? An IOI is worth 1 point and an approach is worth 3 more, however it goes.

It's a work in progress and not on the App Store yet. Right now it runs on demo data with made up friends, so you can try it without an account or a server.

## How it works

1. **Log it.** One tap on the watch or phone. You get 10 seconds to undo.
2. **Finish it later.** The phone asks if you approached, if you got a contact, and if you want a selfie for the recap. You can skip any of it.
3. **Watch your day.** Your entries turn into a short animated recap that you can post to friends or export as a vertical video.
4. **Compare weeks.** The leaderboard shows IOIs and approaches for you and your friends, and resets every Monday.

## What stays on your phone

Instagram handles, phone numbers and selfies never get uploaded, and they never show up in a recap you share. The types that hold contacts live in a separate module that the server code isn't allowed to import, and a script checks that on every push.

Friends always see your name, counts and score. They only see the times of a day if you post it.

The app is for ages 14 and up. Teens and adults are kept apart in the database itself, so they can't add each other.

## Running it

You need Xcode 26.6 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
xcodegen generate
open IOI.xcodeproj
```

Pick the `IOIApp` scheme and an iPhone simulator, then run. To see the app with a week of data and some friends in it, choose "I have an account" and sign in with `alex@example.com` and the code `123456`.

To run the tests from the terminal:

```sh
xcodebuild test -project IOI.xcodeproj -scheme IOIApp -destination "platform=iOS Simulator,name=iPhone 17"
swift test --package-path Packages/IOICore
bash scripts/check-privacy.sh
```

GitHub Actions runs the phone, watch, package and database tests on every push that touches them.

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

## Known limits

- There's no live server yet. Set `SERVER_URL` and `SERVER_KEY` in `project.yml` to a Supabase project with the migrations in `supabase` applied, and sign up creates real accounts. Leave them empty and the app runs on demo data.
- The heart rate prompt ("did you just catch an IOI?") is only in the `Development` build. It hasn't been tuned on a real wrist.
- The app has only run in simulators so far, not on a real iPhone or Apple Watch.
- The policies in `store` are drafts and haven't been reviewed by a lawyer.
