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
- [ ] Declared Age Range entitlement in `project.yml`; without it the age request fails silently.
- [ ] Fix the age-range mapping so a 13 to 15 range does not block a 14 or 15 year old; ask again at launch where Apple says age checks are required.
- [ ] A review sign-in that works without an inbox, plus a test friend with a posted day.
- [ ] "I have an account" must not create an account for an unknown email.
- [ ] In-app privacy text matches `store/privacy-policy.md`; show the terms before "I agree".
- [ ] An email to you for every new report.

## Only you can do

- [ ] 1. Decide who is the seller. A company is recommended. An individual's legal name is shown on the store; a minor needs a parent, guardian or company to [enrol](https://developer.apple.com/help/account/membership/program-enrollment/).
- [ ] 2. Confirm: the name "Eyes Met" (search the store, then the USPTO and CIPO trademark databases for EYES MET, EYESMET and EYES MEET; eyesmet.com is registered to someone else unless you own it), US only, rating 16+ with a 14+ floor in the app, selfies stay on the phone.
- [ ] 3. Join the Apple Developer Program ($99 a year), accept the agreements, declare [trader status](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/).
- [ ] 4. Choose the real bundle ID (replaces `com.example.ioi`), give the team ID, and turn on the [Declared Age Range](https://developer.apple.com/documentation/declaredagerange) capability for the App ID.
- [ ] 5. Set up a support email.
- [ ] 6. Fill in [COMPANY NAME], [ADDRESS], [SUPPORT EMAIL], [EMAIL PROVIDER], [PERIOD], [DATE] and [YEAR] in `store/`, `store/site/` and `App/Screens/Legal.swift`.
- [ ] 7. Lawyer: privacy policy, terms (including the liability and governing law gap), teen consent and [age assurance laws](https://developer.apple.com/support/age-assurance/), whether entries are sensitive data (lawyer).
- [ ] 8. Publish `store/site/` and put the privacy and support URLs in the listing and App Store Connect.
- [ ] 9. Create the Supabase project and an email (SMTP) provider; apply the migrations and the `delete-account` function; paste the code email template; confirm the `purge-old-reports` job runs.
- [ ] 10. Put the server URL and publishable key in the build you submit, and check it is not running the built-in demo.
- [ ] 11. Test on a real iPhone and Apple Watch: sign up, age range (sandbox), log, camera, invite link, video export, report, block, delete account, review sign-in.
- [ ] 12. Retake the captures from that build into `store/screenshots/captures/` and rebuild the images.
- [ ] 13. In App Store Connect: paste `listing.md`, answer the privacy and age rating questions from `privacy-labels.md`, paste `review-notes.md` with the real review sign-in, upload the images, set price and US storefront, submit.
- [ ] 14. Every day after launch: read reports and act within 24 hours.
- [ ] 15. Later: before the first significant update or age rating change, check Apple's age assurance page for the update-consent steps. From April 2027 an app built with the iOS 27.1 SDK also needs [iPhone Duo screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications).
