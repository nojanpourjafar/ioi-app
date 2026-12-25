# Launch checklist, in order

Any open box means do not submit. (lawyer) marks items for a lawyer; nothing here is legal advice. Apple pages checked 2026-12-25.

## Done in the repository (not yet tried on a real device or hosted server)

- Listing text, privacy answers, review notes, privacy policy, terms and support text (`store/`), with placeholders.
- Web pages for privacy, terms, support and account deletion (`store/site/`), not published.
- App Store images (`store/screenshots/`): iPhone 1206x2622 and 1320x2868, Apple Watch 416x496, made from simulator captures. Rebuild with `node store/screenshots/make.mjs`.
- In the app: age screen, consent, privacy, rules and contact, report, block, account deletion, privacy manifests.
- Daily job that deletes reports older than 12 months (`supabase/migrations/20261226000000_purge_old_reports_daily.sql`).

## Still to build before submission

- [ ] Retake every file in `store/screenshots/captures/` from a current store build, then run `make.mjs`. They still show the old name, "saved on this phone", the old watch button and 12-hour watch time.
- [ ] Declared Age Range entitlement in `project.yml`; without it the age request fails silently. Steps: `docs/testflight.md`, "Later: Apple's age range".
- [ ] Ask for the age range again at launch where Apple says age checks are required (it is only asked at sign-up).
- [ ] Set up the review sign-in and a test friend with a posted day: "App Review account" in `supabase/README.md`. Apple [requires demo account details](https://developer.apple.com/app-store/review/guidelines/) (2.1(a)).
- [ ] Say in the report sheet that reporting a person also blocks them.
- [ ] Show a note when the app erased its copy before the server confirmed an account deletion (the privacy policy says to sign in again or write to us).
- [ ] Set up the email alert for new reports: "Set up the alert" in `supabase/README.md`. The terms promise a look within 24 hours.
- [ ] Walk-by, or take its button off Today: try it between two real iPhones. Its age check is a tick box, not the birth date (lawyer). A match can be blocked but not reported. Check whether other Bluetooth apps can read the iPhone's name while it is on. Choose the dating answer in `privacy-labels.md`.

## Only you can do

- [ ] 1. Decide who is the seller. A company is recommended. An individual's legal name is shown on the store; a minor needs a parent, guardian or company to [enrol](https://developer.apple.com/help/account/membership/program-enrollment/).
- [ ] 2. Confirm: the name "IOI" (no app has exactly this name in the US or Canadian store on 25 Dec 2026, but IOI Properties Group and IOI Corporation publish many "IOI ..." apps, and I.O.I is a music group: search the USPTO and CIPO trademark databases first), US only, rating 16+ with a 14+ floor in the app, selfies stay on the phone.
- [ ] 3. Join the Apple Developer Program ($99 a year), accept the agreements, declare [trader status](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/).
- [ ] 4. Choose the real bundle ID (replaces `com.example.ioi`), give the team ID, and turn on the [Declared Age Range](https://developer.apple.com/documentation/declaredagerange) capability for the App ID.
- [ ] 5. Set up a support email.
- [ ] 6. Fill in every placeholder in the table below, in `store/`, `store/site/` and `App/Screens/Legal.swift`.
- [ ] 7. Lawyer: privacy policy, terms (including the liability and governing law gap), teen consent and [age assurance laws](https://developer.apple.com/support/age-assurance/), whether entries are sensitive data (lawyer).
- [ ] 8. Publish `store/site/` and put the privacy and support URLs in the listing and App Store Connect.
- [ ] 9. Create the Supabase project and an email (SMTP) provider; apply the migrations and the `delete-account` function; paste the code email template; confirm the `purge-old-reports` job runs.
- [ ] 10. Put the server URL and publishable key in the build you submit, and check it is not running the built-in demo.
- [ ] 11. Test on a real iPhone and Apple Watch: sign up, age range (sandbox), log, camera, invite link, video export, report, block, delete account, review sign-in.
- [ ] 12. Retake the captures from that build into `store/screenshots/captures/` and rebuild the images.
- [ ] 13. In App Store Connect: paste `listing.md`, answer the privacy and age rating questions from `privacy-labels.md`, paste `review-notes.md` with the real review sign-in, upload the images, set price and US storefront, submit.
- [ ] 14. Every day after launch: read reports and act within 24 hours.
- [ ] 15. Later: before the first significant update or age rating change, check Apple's age assurance page for the update-consent steps. From April 2027 an app built with the iOS 27.1 SDK also needs [iPhone Duo screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications).

## Placeholders, all of them

| Placeholder | What goes there | Who supplies it | Where |
|---|---|---|---|
| [COMPANY NAME] | legal name of the seller | you, after step 1 | Legal.swift, privacy, terms, listing, site |
| [ADDRESS] | postal address | you | Legal.swift, privacy, site |
| [SUPPORT EMAIL] | monitored inbox | you, step 5 | Legal.swift, privacy, terms, support, site |
| [EMAIL PROVIDER] | company that sends the codes | you, step 9 | Legal.swift, privacy, site |
| [PERIOD] | how long server backups are kept | you, from the Supabase plan | Legal.swift, privacy, site |
| [DATE] | date the policy and terms take effect | you, at publishing | Legal.swift, privacy, terms, site |
| [LIABILITY AND GOVERNING LAW] | two terms clauses | a lawyer | Legal.swift, terms, site |
| [YEAR] | copyright year | you | listing |
| [PRIVACY URL], [SUPPORT URL] | published page addresses | you, step 8 | listing |
| [REVIEW EMAIL], [REVIEW CODE] | review sign-in | a developer builds it, you create the account | review notes |
