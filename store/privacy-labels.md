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
Age assurance yes; user-generated content yes; social media yes; contests infrequent; mature or suggestive themes infrequent; messaging, location, advertising, web access, gambling no; then override to 16+. Confirm each against the questions App Store Connect shows.

## Export compliance
The app uses only the standard encryption built into iOS (HTTPS).
