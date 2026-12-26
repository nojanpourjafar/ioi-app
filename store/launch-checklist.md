# Launch checklist, in order

Any open box means do not submit. (lawyer) marks items for a lawyer. Nothing here is legal advice. Apple pages checked 2026-12-25.

## Done in the repository (not yet tried on a real device or hosted server)

- Listing text, privacy answers, review notes, privacy policy, terms and support text (`store/`), with placeholders.
- Web pages for privacy, terms, support, account deletion and invites (`store/site/`), not published.
- App Store images (`store/screenshots/`): iPhone 1206x2622 and 1320x2868, Apple Watch 416x496, made from simulator captures. Rebuild with `node store/screenshots/make.mjs`. All are [accepted sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications).
- App preview video: the `preview` job makes 886x1920, 30 fps, H.264 with a silent stereo track, 15 to 30 seconds, which fits Apple's [preview rules](https://developer.apple.com/help/app-store-connect/reference/app-information/app-preview-specifications/) for 6.3" and 6.9". Watch it before uploading.
- In the app: age screen, consent, privacy, rules and contact, report, block, account deletion, privacy manifests.
- Daily job that deletes reports older than 12 months, and an email alert for new reports (needs setting up).

## Still to build before submission

- [ ] Retake every file in `store/screenshots/captures/` from the build you submit (`UITests/StoreShots.swift`), then run `make.mjs`.
- [ ] Declared Age Range entitlement in `project.yml`. Without it the age request fails silently. Steps: `docs/testflight.md`, "Later: Apple's age range". Once it is in the build, add to `review-notes.md` after "The entered birth date sets the age group.": "On iOS 26 and later the app also asks for the Declared Age Range.", and delete "This build has no Declared Age Range entitlement." Needed before release: Texas and, from 1 January 2027, California accounts share age through it.
- [x] Ask for the age range again at launch and at sign-in, where `isEligibleForAgeFeatures` says it is required. Still to do for Texas: parental consent, significant changes and revoked consent. See "Age laws" below.
- [ ] Demo world out of the store build (2.1(a), 2.5.19). In place: a build with a server compiles out `App/Screens/Demo.swift`, CI looks for demo people in one, and a TestFlight run ticked **For the App Store** stops without a real server address and publishable key. Left: the fake server's code in `Packages/IOIBackend` may still be compiled in, unreachable.
- [ ] Set up the review sign-in: "App Review account" in `supabase/README.md`. Apple [requires demo account details](https://developer.apple.com/app-store/review/guidelines/#app-completeness) (2.1(a)). Then fill the account, so the reviewer can try everything:
  1. Signed in as the review account, log 3 or 4 entries over two days (yesterday's through "Add an earlier one"), answer "Did you approach?" with yes on at least one, and post a day.
  2. Add two adult test accounts as its friends, each with a posted day.
  3. From a third adult account, enter the review account's invite code and leave the request waiting.
  4. While in review, post again from all three every week. Friends shows only the last two weeks. After each round of review, put back anything the reviewer blocked, reported or deleted.
- [ ] iPad: iPhone apps must also run there ([2.4.1](https://developer.apple.com/app-store/review/guidelines/#hardware-compatibility)). Once in iPad compatibility mode, try onboarding, the camera, the share sheet and the recap.
- [ ] Set up the email alert for new reports: "Set up the alert" in `supabase/README.md`. The terms promise a look within 24 hours.

## How a reviewer may read the app

The biggest risk. "IOI" and "indicator of interest" are also pick-up artist words, and an app that counts looks from strangers and awards points for walking over can read as a pick-up or dating game ([1.1](https://developer.apple.com/app-store/review/guidelines/#objectionable-content), [1.2](https://developer.apple.com/app-store/review/guidelines/#user-generated-content) on objectifying real people, [4.3(b)](https://developer.apple.com/app-store/review/guidelines/#spam) on dating apps), with teenagers in it. What lowers it: nobody else is named, rated, photographed or located. No lines or techniques. "a no ends it" and who not to approach in the consent screen and rules. Points count only the user's own actions. Teens and adults kept apart. The listing and notes say so. None of this guarantees approval. If it is rejected on this, the first things to offer are no points for noticing, or no leaderboard for 14 to 17.

Also possible: [5.1.1(v)](https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage) if the reviewer thinks a personal log should work without an account. The notes give the reason (friends and keeping ages apart).

## Age laws where the store sells it (United States)

Read 25 December 2026. Nothing here is legal advice.

Confirmed from official pages:

- Apple's [age assurance page](https://developer.apple.com/support/age-assurance/): where the law requires it, apps must check age through the Declared Age Range. Texas accounts made since 4 June 2026 share it now. California accounts made from 1 January 2027 will. Apple has paused Alabama. Utah and Louisiana are "coming soon". It also covers asking a parent again before a significant change, and apps stopping when a parent withdraws consent.
- [Texas SB 2420](https://capitol.texas.gov/tlodocs/89R/billtext/html/SB02420F.htm): developers check the age category and parental consent through the store, give the store an age rating, tell it before significant changes to the terms or privacy policy, use the data only for that and delete it after the check.
- [Utah HB 498](https://le.utah.gov/Session/2026/bills/enrolled/HB0498.xml): developer duties from 6 May 2027, and parents can sue.
- [Louisiana R.S. 51:1773](https://legis.la.gov/legis/Law.aspx?d=1428945): developer duties from 1 July 2027.

For a lawyer (from news and law firm summaries, or not read):

- Whether the Texas law is still in force: courts let it take effect while the appeal goes on.
- [California AB 1043](https://leginfo.legislature.ca.gov/faces/billNavClient.xhtml?bill_id=202520260AB1043), amended by AB 1856, from 1 January 2027: ask for the age signal and treat it as the main sign of age. The official text was not read.
- Alabama HB 161: dated 1 January 2027 and challenged in court.
- Other states' teen social media laws, and whether this app counts as social media under any of them.

## Only you can do

- [ ] 1. Decide who is the seller. A company is recommended. An individual's legal name is shown on the store. A minor needs a parent, guardian or company to [enrol](https://developer.apple.com/help/account/membership/program-enrollment/).
- [ ] 2. Confirm: the name "IOI" (no app has exactly this name in the US or Canadian store on 25 Dec 2026, but IOI Properties Group and IOI Corporation publish many "IOI ..." apps, and I.O.I is a music group: search the USPTO and CIPO trademark databases first), US only, rating 16+ with a 14+ floor in the app, selfies stay on the phone.
- [ ] 3. Join the Apple Developer Program ($99 a year), accept the agreements, declare [trader status](https://developer.apple.com/help/app-store-connect/manage-compliance-information/manage-european-union-digital-services-act-trader-requirements/).
- [ ] 4. Choose the real bundle ID (replaces `com.example.ioi`), give the team ID, and turn on the [Declared Age Range](https://developer.apple.com/documentation/declaredagerange) capability for the App ID.
- [ ] 5. Set up a support email.
- [ ] 6. Fill in every placeholder in the table below, in `store/`, `store/site/` and `App/Screens/Legal.swift`. A store build stops while `Legal.swift` has any.
- [ ] 7. Lawyer: privacy policy, terms, teen consent, the "Age laws" list above, and whether entries are sensitive data (lawyer).
- [ ] 8. Publish `store/site/` and put the privacy and support URLs in the listing and App Store Connect. First remove "Not on the App Store yet" from `store/site/index.html` (the notice and the page description).
- [ ] 8a. Once the site has an address, set `INVITE_PAGE` in `project.yml` to `https://…/invite.html` so shared invites link to it. Once there is a TestFlight or App Store link, put it in the `href` of the "Get IOI" button in `store/site/invite.html`.
- [ ] 9. Create the Supabase project and an email (SMTP) provider. Apply the migrations and the `delete-account` function. Paste the code email template. Confirm the `purge-old-reports` job runs.
- [ ] 10. Set `SERVER_URL` and `SERVER_KEY`, and make the build you submit with **For the App Store** ticked (`docs/testflight.md`).
- [ ] 11. Test on a real iPhone and Apple Watch: sign up, age range (sandbox), log, camera, invite link, video export, report, block, delete account, review sign-in.
- [ ] 12. In App Store Connect: paste `listing.md`, answer the privacy and age rating questions from `privacy-labels.md`, paste `review-notes.md` with the real review sign-in, upload the images, set price and US storefront, submit.
- [ ] Before the first real sign-up: in Supabase, Authentication > Audit Logs, turn off writing audit logs to the database, then run `delete from auth.audit_log_entries;`. Otherwise a deleted account's email stays in that table, and the policy says it is gone. Delete a test account and check the table.
- [ ] 13. Every day after launch: read reports and act within 24 hours.
- [ ] 14. Later: before the first significant update or age rating change, check Apple's age assurance page for the update-consent steps. From April 2027 an app built with the iOS 27.1 SDK also needs [iPhone Duo screenshots](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications).

## Later: invite links that open the app directly

Today the invite page's button uses `ioi://`, which shows an error in Safari when the app isn't installed and may do nothing inside other apps' browsers. A universal link (a normal `https` address that opens the app when installed and the page when not) needs all of these, none of which exists yet. Apple pages read 25 December 2026: [associated domains](https://developer.apple.com/documentation/xcode/supporting-associated-domains), [universal links](https://developer.apple.com/documentation/xcode/allowing-apps-and-websites-to-link-to-your-content), [debugging them](https://developer.apple.com/documentation/technotes/tn3155-debugging-universal-links).

1. A domain you control, served over `https` with a valid certificate. The file below must sit at the root of the host, so a site in a subfolder of someone else's host (such as a GitHub project page) cannot do it.
2. The paid Apple Developer Program, the real bundle ID and your team ID, with the Associated Domains capability on the App ID.
3. A file at `https://YOUR-DOMAIN/.well-known/apple-app-site-association`, with no file extension and no redirect. Apple fetches it through its own cache, within about a day:

   ```json
   {"applinks": {"details": [{"appIDs": ["TEAMID.your.bundle.id"],
                              "components": [{"/": "/invite.html"}]}]}}
   ```

4. In `project.yml`, under the `IOIApp` target's entitlement properties: `com.apple.developer.associated-domains: [applinks:YOUR-DOMAIN]`.

The app already reads `https://…/invite.html#CODE` when iOS hands it one. This has never run. Tapping a link while already browsing that same site in Safari stays in Safari, so the page keeps its button.

## Placeholders, all of them

| Placeholder | What goes there | Who supplies it | Where |
|---|---|---|---|
| [COMPANY NAME] | legal name of the seller | you, after step 1 | Legal.swift, privacy, terms, listing, site |
| [SUPPORT EMAIL] | monitored inbox | you, step 5 | Legal.swift, privacy, terms, support, site |
| [DATE] | date the policy and terms take effect | you, at publishing | Legal.swift, privacy, terms, site |
| [SERVER COUNTRY] | country of the Supabase region you pick | you, step 9 | Legal.swift, privacy, site |
| [YEAR] | copyright year | you | listing |
| [PRIVACY URL], [SUPPORT URL] | published page addresses | you, step 8 | listing |
| [REVIEW EMAIL], [REVIEW CODE] | review sign-in | you, "App Review account" in `supabase/README.md` | review notes |

The policy says backups expire within 30 days. Check that against the Supabase plan you choose, and that the plan makes backups at all. It also says host logs last up to 7 days ([Supabase](https://supabase.com/pricing): 1 day Free, 7 Pro) and Resend keeps emails 30 days ([Resend](https://resend.com/pricing)). If you pick another plan or email sender, change those lines.
