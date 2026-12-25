# App Store privacy answers

These describe the launch build with the real server. App/PrivacyInfo.xcprivacy matches them.

**Tracking:** No. No ads, no analytics.

All collected data: **linked to the user**, not used for tracking, purpose **App Functionality** only.

| Apple data type | What it is here |
|---|---|
| Email Address | sign-in codes |
| Name | display name shown to friends |
| User ID | account id |
| Other User Content | entry time, time zone, approached yes/no, posted flag; invites, friends, blocks, reactions, reports |
| Other Data Types | birth date |

**Not collected** (stays on the device or is never read): contacts the user saves, whether they got one, selfies, location, health or heart rate, address book, photo library, diagnostics.

Before submitting: check the hosting and email providers' terms for any logging that changes these answers, and check the privacy report Xcode makes from the archive (includes the Supabase library).

## Age rating

Answer the App Store Connect questionnaire like this, and check each answer against the question as shown:

| Question | Answer |
|---|---|
| Age assurance | Yes |
| Parental controls | No |
| User-generated content | Yes |
| Social media | Yes (friends see and react to posted days) |
| Messaging and chat | No |
| Advertising | No |
| Unrestricted web access | No |
| Shared location | No |
| Dating and relationships | No |
| Contests | Frequent (the leaderboard is always there). A judgement call |
| Mature or suggestive themes | Infrequent |
| Gambling and everything else | No / None |

Then override to **16+**. The terms require 14+; Apple says an app whose licence sets a higher minimum age than the calculated rating [must override it](https://developer.apple.com/help/app-store-connect/manage-app-information/set-an-app-age-rating/). [Rating values](https://developer.apple.com/help/app-store-connect/reference/app-information/age-ratings-values-and-definitions/).

## Export compliance
The app uses only the standard encryption built into iOS (HTTPS).
