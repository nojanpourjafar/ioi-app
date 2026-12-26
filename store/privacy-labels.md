# App Store privacy answers

These describe the launch build with the real server. App/PrivacyInfo.xcprivacy matches them.

**Tracking:** No. No ads, no analytics.

All collected data: **linked to the user**, not used for tracking, purpose **App Functionality** only.

| Apple data type | What it is here |
|---|---|
| Email Address | sign-in codes |
| Name | display name shown to friends. Also kept in blocks and safety reports |
| User ID | account id |
| Contacts | the friend list in the app: friendships, friend requests, blocks, invites. Apple's definition names a "social graph". The phone's address book is never read |
| Other User Content | entry time, time zone, time logged, approached yes/no, posted flag. Reactions, weekly card ticks (week, card, friend), reports, wrong-code times, invite codes used. After a delete, the entry's random ID and day, for up to 13 months |
| Other Data Types | birth date, and whether the age range from iOS matches it |

**Not collected** (stays on the device or is never read): phone numbers and names the user saves as contacts, whether they got one, selfies, how awkward they expected and found an approach, the recap video and its tune, what the widget shows, location, health or heart rate, address book, photo library, diagnostics.

The report alert email holds only a count and a time. The invite web page sends nothing: the code sits after the `#`, which browsers do not send to the server.

Privacy manifests: the app declares UserDefaults (`CA92.1`). The widget and watch code use none of the required reason APIs (searched 25 December 2026). Check the built archive too.

The Supabase library (2.56.0, sign-in, database and function parts) sends its own name and version with requests, ships no privacy manifest and uses none of the required reason APIs (source searched 26 December 2026). The host's logs are not crash reports: the app sends none.

Checked 2026-12-26 against [App privacy details](https://developer.apple.com/app-store/app-privacy-details/).

**IP address:** the host's sign-in records and logs can hold it and the device type. It is used only to run and protect the service, not to locate or follow anyone, so no extra data type is listed. Apple says to declare by how you use it. A judgement call (lawyer).

Before submitting: check the hosting and email providers' terms for any logging that changes these answers, and check the privacy report Xcode makes from the archive (includes the Supabase library).

## Age rating

Answer the App Store Connect questionnaire like this, and check each answer against the question as shown:

| Question | Answer |
|---|---|
| Age assurance | Yes |
| Parental controls | No |
| User-generated content | Yes |
| Social media | Yes (friends see and react to posted days) |
| Messaging and chat | No (only four fixed emoji and posted days, friends only). A judgement call |
| Advertising | No |
| Unrestricted web access | No |
| Shared location | No |
| Dating and relationships | No |
| Contests | Frequent (the leaderboard is always there). A judgement call |
| Mature or suggestive themes | Infrequent (it is about approaching strangers). A judgement call |
| Health or wellness topics | No (it logs, it gives no advice) |
| Gambling and everything else | No / None |

Then override to **16+**. The terms require 14+. Apple says an app whose licence sets a higher minimum age than the calculated rating [must override it](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/). [Rating values](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/). Checked 2026-12-25: social media or frequent contests calculate to 13+, so the override is still needed.

## Export compliance
The app uses only the standard encryption built into iOS (HTTPS).
