# IOI

IOI is an iPhone and Apple Watch app for people 14 and up who want to be a little braver about saying hello. [Run it on your Mac](#run-it) without a server.

You know when someone smiles at you, and you only think of saying hello an hour later? Tap your Apple Watch when it happens. Your iPhone asks "Did you approach?", which means did you say hello. Then play your whole day back like a tiny movie, and share it with friends if you like.

![Five iPhone screens: today's count, the approach question, the recap, the friends feed and the leaderboard](docs/images/iphone.png)

It started as a dumb idea and then we kept building it. It isn't on the App Store yet. Everything runs on fake data for now, so go ahead and break it.

## The whole thing in 30 seconds

<img src="docs/images/demo.gif" alt="The iPhone app: logging an IOI, saying yes to the approach question, the recap playing and the leaderboard" width="240" align="right">

- **Note one.** One tap on your wrist. An IOI is an indicator of interest: a glance, a smile, whatever you count.
- **Say hello, or don't.** A no is fine.
- **Watch your day.** A short recap you can post to friends or save as a video.
- **Change your mind.** Take back today's or yesterday's post with Stop sharing, or remove a selfie and keep the entry.
- **Do the card.** Each week you and each friend get the same small kind thing to do, like thanking someone by name. Your tick shows only once you've both done it.
- **Your week, with friends.** 1 point for noticing, 3 more if you approached. The board resets every Monday, so a bad week doesn't matter.

An approach scores the same if it ends in a no. A look or a smile is not an invitation, and a no, or no reply, ends it. Under 18, don't approach adults. 18 or over, never approach anyone under 18.

<img src="docs/images/watch.png" alt="Two Apple Watch screens: the log button and the logged confirmation with Undo" width="320">

## What we won't do

- **Upload their number.** Contacts and selfies stay on your phone. A script checks our code for this, because we don't trust ourselves either.
- **Show your friends everything.** They see your name, your score and your counts by day, including days before you connected. They only see the times if you post that day.
- **Mix teens and adults.** It's 14 and up, and the two groups can't add each other. That goes by the birth date you enter, so don't lie about it.

## Run it

You need a Mac with Xcode 26.6 and [Homebrew](https://brew.sh). Xcode is Apple's free app for building apps. Never used it? The App Store may give you a newer one, so check [which version to get](docs/device-testing.md#0-pick-your-xcode-first) and then [follow these install steps](docs/device-testing.md#install-xcode). They also download the pretend iPhone and Watch (the simulators), and you need both. Then install Homebrew and type these into the Terminal app:

```sh
brew install xcodegen
git clone https://github.com/ioiapp/ioi-app.git
cd ioi-app
xcodegen generate
open IOI.xcodeproj
```

Xcode opens. In the bar at the top, pick `IOIApp` and then any iPhone, and press the triangle to run it. The first time takes a few minutes and needs the internet. A pretend iPhone appears on your screen. Then either:

- tap **Set up IOI**, give a birthday that makes you 14 or older and make up an email. The demo shows you the code.
- tap **I have an account**, type `alex@example.com`, tap **Send code** and enter `123456`. This skips to an account with a week of history and some fake friends.

Want it on your real phone and watch? [Here's how with Xcode](docs/device-testing.md), or [through TestFlight](docs/testflight.md) if your Mac can't run it (that one needs Apple's paid developer account). We haven't tried it on real ones yet, so you might be first.

## Test it

```sh
xcodebuild test -project IOI.xcodeproj -scheme IOIApp -destination "platform=iOS Simulator,name=iPhone 17"
for p in IOICore SpikeDetector IOIBackend WalkBy; do swift test --package-path Packages/$p || break; done
bash scripts/check-privacy.sh
```

The first one taps through the app like a person would. It takes a while, go get a snack.

## Where stuff lives

| Folder | What's in it |
|---|---|
| `App` | The iPhone app |
| `Watch`, `WatchWidget` | The watch app and its watch face button |
| `Widget` | The iPhone's Home Screen widget and Lock Screen button |
| `Packages/IOICore` | Points, days, limits and the weekly card |
| `Packages/IOIBackend` | The fake server, and the real one for later |
| `Packages/SpikeDetector` | Notices when your heart jumps |
| `Packages/WalkBy` | The walk-by check between two iPhones |
| `supabase` | The database and who's allowed to see what |
| `design` | Mockups and the icon |

## What's not done

- **There's no server.** Sign up works, but only on fake data. [Here's how to hook up a real one](supabase/README.md).
- **It's never been on a real wrist.** Simulators only so far.
- **Walk-by is switched off.** Two people 18 or over walk past each other and each presses. Only if both did do both iPhones show the same colour and word. Only the Development build has it. It has never run between two real phones, and any nearby Bluetooth program could find out that you pressed.
- **The heart rate thing is a guess.** If your heart rate goes up while you're still and stays up for about a minute, a test build asks if you just caught one. We checked it against public heart recordings, not Apple Watches: it asked a couple of times a day about nothing, and missed most stressful moments. It can't tell a crush from coffee or stairs.
- **No lawyer has read our policies.** We'll get to it before launch.

What we're on and what's up for grabs is in [TODO.md](TODO.md). Want to help? Read [CONTRIBUTING.md](CONTRIBUTING.md), it's short.
