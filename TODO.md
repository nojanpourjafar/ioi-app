# To do

Shared list. Take a line by putting your name on it and pushing. Done? Delete the line.

`main` is what works. `next` is what's being tested before it goes into `main`.

## Being worked on

- [ ] Bug hunt and polish across every screen, the Watch, the server and the builds (Nojan, on `next`)

## Up for grabs

**Walk-by**
- [ ] Try it between two real iPhones, both owned by adults: does it match, how far apart, how fast
- [ ] Set `nearRSSI` in `Packages/WalkBy/Sources/WalkBy/Tuning.swift` from what those phones measure. It's a guess right now
- [ ] A changed copy of the app can find out that you pressed. Needs a better idea before walk-by goes in the public app

**The app**
- [ ] Try it on a real iPhone and Apple Watch with [these steps](docs/device-testing.md). Nobody has yet
- [ ] Heart rate: record some real Apple Watch sessions and check how often it asks about nothing

**Before the App Store** (all of it is in the [launch checklist](store/launch-checklist.md))
- [ ] Apple Developer account
- [ ] Supabase project and something to send the sign-in emails ([how](supabase/README.md))
- [ ] Fill in the `[COMPANY NAME]` style blanks in `store/` and `App/Screens/Legal.swift`
- [ ] A lawyer reads the terms and the privacy policy

## Trying walk-by

With two iPhones, follow [docs/walk-by.md](docs/walk-by.md).

In Xcode, choose **Product > Scheme > Edit Scheme > Run** and set the build configuration to **Development**. Sign up as someone 18 or over and tap **Open walk-by**. In a simulator, tick **Practice person** and it plays the other phone.
