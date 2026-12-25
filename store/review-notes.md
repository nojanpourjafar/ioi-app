# App Review notes

Do not paste this until every line is true in the build you submit (see launch-checklist.md). Notes field limit: 4000 bytes. Also tick "Sign-in required" and put [REVIEW EMAIL] and [REVIEW CODE] (the 24 digits from "App Review account" in supabase/README.md. Never write them here) in the user name and password fields ([Apple](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information)).

---

IOI is a private log that helps shy people get braver about saying a kind hello. Users note that someone showed interest (a smile, a glance: an "indicator of interest") and whether they went over. Points reflect only the user's own actions. It has no pick-up techniques or scripts, is not a dating app, and has no matching, discovery, messaging, location or profile of anyone else. Other people are never rated, named or photographed, and nothing about them is uploaded. The rules say a no ends it: never follow, pressure or record anyone.

Ages: 14+. Date of birth is asked first. Under 14 cannot continue, and that locks this install: delete and reinstall to try another date. On iOS 26 and later the app also asks for the Declared Age Range. Users 14-17 and 18+ cannot connect. The server enforces this.

Sign in (no inbox needed): 1. Tap "I have an account". 2. Enter [REVIEW EMAIL], tap "Send code". 3. Type [REVIEW CODE] in the code field (longer than 6 digits, expected), tap "Verify". Everyone else signs in with an emailed 6-digit code. Only this account has a password. It has a test friend with a posted day (Friends tab) to try reactions, report and block.

Logging:
- "Log an IOI" on iPhone. "Add an earlier one" (up to 48 hours back).
- Siri, Shortcuts, Action button, Lock Screen and Control Center button, Home Screen widget. Logging while locked only adds an entry and says no names or counts. The widget is blank while locked.
- Apple Watch: the app button, Siri, or a watch face / Smart Stack complication that opens the app and logs in one tap, with Undo.
- A local notification may ask to finish an entry logged away from the app.
- Opt-in: a silent 8:30 pm notification that the day is ready.

Features:
- Follow-up: did you approach, an optional 1-5 "how awkward" guess and result (iPhone only), an optional contact the user types for themselves and, after an approach, an optional selfie of the user. Contact and selfie never leave the iPhone.
- Recap: the day as a short animation with a tune made in the app (silent switch respected). Save or share as video. No selfie or contact in the file. A past day with nothing shows a quiet card.
- Friends tab, and Today from Monday to Wednesday: "Play last week" replays my week, with friends' posted days. The shared video has only my own.
- Board: weekly and all-time points among accepted friends.
- Weekly card: tap a friend's name. Both get one small kind thing to do, from a fixed list in the app. Either can tick it, and a friend's tick shows only once both have. Skipping it costs nothing and nobody is told.
- Invites: a one-time 10-character code, shared as text with an ioi:// link (or a web page showing the code). The other person must accept.

Safety (1.2): no free text except the display name, which the server filters. Reactions are four fixed emoji. Each friend, request and posted recap has report and block ("•••"). Reporting a person also blocks them. Reporting a recap hides it. An email alerts us to new reports. We review within 24 hours and remove content or close accounts. Contact: You > Contact.

Privacy: friends see name and counts by day even without posting, and can infer roughly when a user logs. Consent screen and policy say so. Exact times only for posted days.

Account: needed for friends, the board and keeping teens and adults apart. Delete in app: You > Delete account (this removes the review account).

This build has no heart-rate features and no HealthKit code or entitlement.
