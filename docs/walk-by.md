# Trying walk-by on two iPhones

Both owners must be 18 or over. Allow about half an hour.

**Set up.** Install on both iPhones with [these steps](device-testing.md#3-install-on-your-iphone-and-watch), scheme **IOIApp** with the build configuration set to **Development** (no Watch needed). On each: **Set up IOI** as an adult (demo code `123456`), then **Open walk-by**, tick **I am 18 or older**, **Continue**, **Switch on**, and allow Bluetooth. Leave **Practice person** off and the screen open.

Only a press that finds nobody counts toward the three an hour.

| Do | Should happen |
|---|---|
| 1 m apart, both press **I like them** | Within a few seconds both show **You both pressed** with the same colour and word |
| Only one presses | The other shows nothing. About 25 seconds later the presser reads "Your press ran out. Act normal." |
| Walk past each other at normal pace, each pressing on the way (5 times) | A match on both. Note how often, and how often only one shows it |
| Lock one iPhone, the other presses | No match |
| Turn Bluetooth off with walk-by on | "Walk-by can't hear anyone" |

**Signal strength**, for `nearRSSI` in [Tuning.swift](../Packages/WalkBy/Sources/WalkBy/Tuning.swift). Keep one iPhone on the cable, running from Xcode, and switch walk-by on on both. Xcode's console prints `walk-by signal -63` a few times a second. Nothing after 30 seconds? Only one of the two reads it, so put the other iPhone on the cable. Stand at 1, 2, 3, 5 and 10 m for 20 seconds each, facing each other, then again with your back to the other person. Write down the middle value of each. Set `nearRSSI` a little below the middle value at the farthest distance that should still match (more negative means farther).

**Write down:** date, both iPhone models and iOS versions, distance, seconds from the second press to the match, what each screen said, and the signal values.
