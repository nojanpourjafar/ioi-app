# App Review notes

Do not paste this until every line is true in the build you submit (see launch-checklist.md). Notes field limit: 4000 bytes. Also tick "Sign-in required" and put [REVIEW EMAIL] and [REVIEW CODE] (the 24 digits from "App Review account" in supabase/README.md; never write them here) in the user name and password fields ([Apple](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)).

---

The app, IOI, is a self-reflection log for social confidence, named after what it logs. Users record that they noticed interest (an "indicator of interest", or IOI) and whether they went over to say hello. It is not a dating app: there is no messaging, no browsing and no profile of the other person. The one thing that matches two people is walk-by, below.

Walk-by (Today > Open walk-by): for users who confirm they are 18 or older. Two people near each other, both with the walk-by screen open and switched on, can each press "I like them". Only if both pressed within 20 seconds do both iPhones show the other's display name. The phones talk over Bluetooth and nothing about who matched reaches our server; a match adds an ordinary entry to each user's own log. A match can be blocked; it has no report button. To try it on one device: tick "I am 18 or older", Continue, tick "Practice person", Switch on, then press "I like them".

Privacy of third parties: nothing about the other person is uploaded (no name, photo, description or location). A contact the user chooses to save for themselves stays on the iPhone, as do selfies, which show only the user. So does a walk-by match's display name, shown for 24 hours.

Ages: 14+. The first screens ask for date of birth; under 14 cannot continue. Users aged 14-17 and 18+ cannot connect with each other. This is enforced by the server. Walk-by does not go through the server: it relies on the user confirming they are 18 or older.

Social features: friends join only by invite code (or an ioi:// link carrying one) and must be accepted. Friends see name and counts by day, and a leaderboard compares them; entry times only for days the user posts. Reactions are four fixed emoji. There is no free text apart from the display name, which is filtered. Every friend, friend request and posted recap has report and block ("•••"). Reporting a person also blocks them; reporting a recap hides it. Friends can work out roughly when a user logs by watching the daily count; the consent text and privacy policy say what friends see. An email alerts us to new reports; we read them within 24 hours and remove content or close accounts. Contact details are in the app under You > Contact. Account deletion: You > Delete account.

Recap: the day plays as a short animation that can be saved or shared as a video. The saved or shared video contains no selfie or contact; a user's own selfies show only in the on-screen recap on their phone.

An account is needed because friends and scores are the core of the app and teens and adults must be kept apart.

Age: on iOS 26 and later the app asks for the Declared Age Range; otherwise the date of birth decides.

Logging: the Log button on iPhone, "Add an earlier one" (up to 48 hours back), and "Log an IOI" through Siri, Shortcuts or the iPhone Action button. The App Shortcut also runs from a locked iPhone: it only adds an entry and replies without names or counts.

Apple Watch: one tap logs an entry, which is sent to the paired iPhone. Siri/Shortcuts work on the watch, and a watch face complication opens the app.

Sign-in uses a 6-digit code sent by email; users have no passwords. So you need no inbox, the review account alone has a password: type it into the same code field. The server accepts a password for no other account.

This build has no heart-rate features and no HealthKit code or entitlement.

Sign in (no inbox needed): 1. Tap "I have an account". 2. Enter [REVIEW EMAIL], tap "Send code". 3. Type [REVIEW CODE] in the code field (longer than 6 digits, this is expected), tap "Verify". 4. The account has a test friend with a posted day (Friends tab) to try reactions, report and block. Account deletion: You > Delete account (this removes the review account).
