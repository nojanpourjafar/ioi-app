# Getting IOI on your own iPhone and Watch

No Mac with Xcode needed. GitHub builds the app, Apple signs it, and it shows up in Apple's TestFlight app on your phone. You do the setup once. After that it's one button.

Checked against Apple's and GitHub's pages on 25 December 2026. **Nobody has run this against a real Apple account yet**, so if a step looks different or breaks, fix this page.

You need an iPhone on iOS 18 or later and, for the watch part, watchOS 11 or later.

## 0. Try the dry run now (free)

On GitHub: **Actions > TestFlight > Run workflow**, leave **Dry run** ticked, press the green button. It builds the whole thing without signing or uploading. Green means the app side is fine. You can do this before paying anyone. It passed on 25 December 2026.

## 1. Pay Apple

The [Apple Developer Program](https://developer.apple.com/programs/enroll/) is 99 USD a year. You need an Apple Account with two-factor on. Easiest is the Apple Developer app on your iPhone, or the website.

- Use your **legal name** and **your own card**, or Apple asks for ID and it drags.
- Apple gives no fixed wait. If there's no confirmation **24 hours** after paying, [contact them](https://developer.apple.com/contact/).
- **Under 18?** (or under the age of majority where you live) [You can't enrol](https://developer.apple.com/help/account/membership/program-enrollment/). A parent or guardian has to enrol with their own name and card. It's their account: they accept the agreements, and they either do the steps below or sit with you.

When it's through, sign in at [App Store Connect](https://appstoreconnect.apple.com) and accept anything it asks you to.

## 2. Pick your bundle ID and register it

A bundle ID is the app's permanent name inside Apple. Use something like `com.yourname.ioi`. You can't change it after the first upload.

At [Identifiers](https://developer.apple.com/account/resources/identifiers/list), press **+**, choose **App IDs**, then **App**, and register these three (swap in yours, type **Explicit**, no capabilities ticked):

- `com.yourname.ioi`
- `com.yourname.ioi.watchkitapp`
- `com.yourname.ioi.watchkitapp.widget`

While you're there, note your **Team ID** (10 characters, on your [membership page](https://developer.apple.com/account)).

## 3. Create the app in App Store Connect

**Apps > + > New App** ([Apple's steps](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)). Platform **iOS** (the watch app comes with it), your language, the first bundle ID from above, and any SKU, say `ioi`.

For the name, type **IOI**. Store names have to be unique, so if Apple says it's taken, type **IOI: Indicator of Interest**. The name under the icon stays IOI either way.

## 4. Make the key

This is how GitHub proves to Apple it's you.

1. **Users and Access > Integrations > App Store Connect API**. The first time, press **Request Access** (only the Account Holder can).
2. **Team Keys > Generate API Key**. Name it `github`. Access: **Admin**.
3. Download the `.p8` file. **You only get one chance.** Note the **Key ID** next to it and the **Issuer ID** at the top of the page.

Why Admin: signing happens in Apple's cloud, and lower roles [are widely reported](https://developer.apple.com/forums/thread/698117) to fail with "Cloud signing permission error". Admin can do nearly anything in your account, so treat that file like your password. If it ever leaks, revoke it on the same page.

## 5. Set up GitHub

All of this is on the repository's page, under **Settings**. **Never paste the key or its IDs into a chat, an issue or a file in the repository.**

The repository is public and other people can write to it, so do the first two parts **before** adding secrets.

### Lock main

**Rules > Rulesets > New branch ruleset.** Name it `main`, enforcement **Active**, add **Repository admin** to the bypass list, target **the default branch**, and tick **Restrict updates**, **Restrict deletions** and **Block force pushes**.

Now only you can change `main`. Everyone else works on their own branch and opens a pull request, and you merge it.

### Make the protected environment

**Environments > New environment**, called exactly `testflight`.

- **Required reviewers**: tick it and add yourself. Leave **Prevent self-review** off, or you can't approve your own run.
- **Deployment branches and tags**: **Selected branches and tags**, add one rule, branch `main`.
- Untick **Allow administrators to bypass configured protection rules**.

### Add the three secrets, inside that environment

Under **Environment secrets** on the same page. Not the repository secrets page: those can be read from any branch.

| Name | What goes in it |
|---|---|
| `ASC_KEY_ID` | the Key ID |
| `ASC_ISSUER_ID` | the Issuer ID |
| `ASC_KEY` | open the `.p8` file in TextEdit and paste all of it, BEGIN and END lines too |

Then put the `.p8` somewhere safe (a password manager is good) and delete it from Downloads.

### Add the variables

**Secrets and variables > Actions > Variables > New repository variable.** These aren't secret.

| Name | What goes in it |
|---|---|
| `BUNDLE_ID` | your first bundle ID, `com.yourname.ioi` |
| `APPLE_TEAM_ID` | your Team ID |

### Why this keeps your key safe

GitHub only hands the secrets to a job that runs in `testflight`. That environment refuses every branch except `main`, so someone editing the workflow on their own branch gets nothing. They can't get it onto `main` without you, and even a run on `main` waits for your approval. The part that builds the app (including other people's libraries) never gets the key. The key file is deleted when the upload step ends.

The one thing left to you: **don't approve a run or merge a change you don't understand**, especially in `.github` or `scripts`.

## 6. Press the button

1. **Actions > TestFlight > Run workflow**, branch `main`, **untick Dry run**.
2. Wait for the build. Then the run says it's waiting for you.
3. Check the summary (commit, bundle ID, server, build number). Anyone with write access can change the variables, so make sure **Server** is your own project's address. Then **Review deployments > testflight > Approve and deploy**.

Green means Apple has it. Apple then processes it, usually for a few minutes, sometimes much longer. Watch the **TestFlight** tab in App Store Connect and your email. Build numbers go up on their own.

## 7. Install it

1. In App Store Connect: your app > **TestFlight** > **+** next to **Internal Testing**, make a group (leave automatic distribution on), and add yourself. Internal testing doesn't wait for App Review.
2. On your iPhone, install [TestFlight](https://apps.apple.com/app/testflight/id899247664), sign in, open the invite email, tap **View in TestFlight**, then **Install**.
3. Watch: in TestFlight on the iPhone, open IOI and use the install button for the Watch app under **Information**. If it's already on your wrist, you're done. ([Apple's steps](https://testflight.apple.com/))
4. Open IOI on both. Put the IOI widget on a watch face if you want the one-tap button.

**It's running on fake data.** No server is connected yet, so nothing leaves your phone and friends are made up. Sign up with any made-up email (the app shows you the code), or use `alex@example.com` with `123456` for an account with a week of history. The age check goes by the birthday you type.

When you have a server ([here's how](../supabase/README.md)), add variables `SERVER_URL` and `SERVER_KEY` (the **publishable** key, never the secret one: variables show up in the public log) and run the workflow again.

A build lasts **90 days**. After that, run the workflow again and update in TestFlight.

## 8. Invite Noah

1. **Users and Access > +**, his Apple Account email, role **Marketing** (it can't touch your signing), limited to this app.
2. He accepts the email.
3. Back in your internal group, **Invite Testers** and tick him.

([Apple's steps](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/).) If Apple won't let you add him that way, use **External Testing** with his email. The first external build waits for Apple's beta review.

## Later: Apple's age range (needs the paid account)

The app can ask iOS 26 for the person's age range. Without Apple's [entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.declared-age-range) the question silently gets no answer and the typed birthday decides. It is off for now. To switch it on:

1. At [Identifiers](https://developer.apple.com/account/resources/identifiers/list), open your first App ID (`com.yourname.ioi`), tick **Declared Age Range** and save. The watch IDs don't need it.
2. In `project.yml`, under `targets:` > `IOIApp:`, next to `info:`, add:

   ```yaml
       entitlements:
         path: Generated/App.entitlements
         properties:
           com.apple.developer.declared-age-range: true
   ```

3. Do a dry run, then a real one.

Nothing else changes: when that file exists, `scripts/testflight.sh` signs the unsigned archive with no identity (ad-hoc) so Apple's signing at upload keeps the entitlement, and stops if it isn't there. **Not yet tried against a real account.** To check, in [App Store Connect](https://appstoreconnect.apple.com) open your build under **TestFlight**, look at its **Build Metadata** and find the entitlement listed for the app.

If you also build from Xcode with a free Apple Account and signing now fails on this capability, delete those lines on your own copy.

## When it goes wrong

Open the red run, then the red step.

| It says | Do this |
|---|---|
| `APPLE_TEAM_ID is not set`, or asks for your own bundle ID | Add the variables in step 5. |
| `ASC_KEY is not set` | The secrets aren't in the `testflight` environment, or a name is misspelled. |
| `ASC_KEY should be the whole .p8 file` | Paste it again, with the BEGIN and END lines. |
| `Cloud signing permission error` | The key isn't Admin. Roles can't be edited: revoke it, make a new one, replace all three secrets. |
| Authentication failed, or 401 | Wrong Key ID or Issuer ID, or the key was revoked. |
| Something about an agreement or license | Sign in to App Store Connect and the developer website and accept it. |
| No suitable application record | Step 3 isn't done, or `BUNDLE_ID` doesn't match it. |
| No profiles for, or an identifier is not available | Check all three IDs in step 2. An ID someone else owns means picking another. |
| Build version already used | Press **Run workflow** again for a new number. |
| Branch is not allowed to deploy | Run it from `main`. |
| Upload is green but no build appears | Give it an hour and check your email. Apple mails the reason if it rejects one. |

Anything else: copy the lines with `error:` and ask for help. Read them first, and don't include keys or IDs.
