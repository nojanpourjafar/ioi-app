# Getting IOI on your own iPhone and Watch

No Mac with Xcode needed. GitHub builds the app, Apple signs it, and it shows up in Apple's TestFlight app on your phone. You do the setup once. After that it's one button.

Checked against Apple's and GitHub's pages on 26 December 2026. **Nobody has run this against a real Apple account yet**, so if a step looks different or breaks, fix this page.

You need an iPhone on iOS 18 or later and, for the watch part, watchOS 11 or later.

## 0. Try the dry run now (free)

On GitHub: **Actions > TestFlight** (left sidebar) **> Run workflow**, leave **Dry run** ticked, press the green **Run workflow** button. It builds the whole thing without signing or uploading, usually in under 15 minutes. It can wait in the queue first if the app tests are running. Green means the app side is fine. You can do this before paying anyone. It passed on 25 December 2026.

You'll collect these as you go. Only the first two are public.

| Value | Looks like | Where you get it | Where it goes (step 5) |
|---|---|---|---|
| Bundle ID | `com.yourname.ioi` | you make it up, step 2 | variable `BUNDLE_ID` |
| Team ID | 10 capitals and digits | [developer.apple.com/account](https://developer.apple.com/account) > **Membership details** | variable `APPLE_TEAM_ID` |
| Key ID | capitals and digits | step 4, next to the key | secret `ASC_KEY_ID` |
| Issuer ID | long, with dashes | step 4, top of the keys page | secret `ASC_ISSUER_ID` |
| The key | a file ending `.p8` | step 4, one download | secret `ASC_KEY` |

## 1. Pay Apple

The [Apple Developer Program](https://developer.apple.com/programs/enroll/) is 99 USD a year. You need an Apple Account with two-factor authentication on, with your name, address and phone number up to date.

The easy way is the [Apple Developer app](https://developer.apple.com/help/account/membership/enrolling-in-the-app/) on your iPhone:

1. Install or update **Apple Developer** from the App Store. Sign the phone in to iCloud and use the same phone from start to finish.
2. **Account** tab, sign in, **Enroll Now**, **Continue**.
3. Type your **legal name** (it becomes the seller name on the App Store) and photograph your ID when asked.
4. Choose **Individual** (enrolling a company is [different](https://developer.apple.com/help/account/membership/program-enrollment/): decide that first, in the [launch checklist](../store/launch-checklist.md)), agree to the licence, press **Subscribe**. Bought this way it renews every year until you cancel it in Settings.

You can also [enrol on the web](https://developer.apple.com/programs/enroll/). Either way use **your own card**, or Apple asks for ID and it drags.

- Apple gives no fixed wait. If there's no confirmation **24 hours** after paying, [contact them](https://developer.apple.com/contact/) with your Enrollment ID.
- **Under 18?** (or under the age of majority where you live) [You can't enrol](https://developer.apple.com/help/account/membership/program-enrollment/). A parent or guardian has to enrol with their own name, ID and card. It's their account: they accept the agreements, and they either do the steps below or sit with you. You need to be 13 or older [to use TestFlight](https://www.apple.com/legal/internet-services/itunes/testflight/us/terms.html), and you add yourself as in [step 8](#8-invite-noah) before step 7.

When it's through, sign in at [App Store Connect](https://appstoreconnect.apple.com) and accept what it asks. Look in **Business** too: you [can't add an app](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/) until the latest agreement there is signed.

## 2. Pick your bundle ID and register it

A bundle ID is the app's permanent name inside Apple. Use something like `com.yourname.ioi`: letters, numbers, dots and hyphens only. You can't change it after the first upload.

First the app group, which is how the iPhone widget reads today's marks. At [Identifiers](https://developer.apple.com/account/resources/identifiers/list) press **+**, choose **App Groups**, **Continue**, Description `IOI group`, Identifier `group.com.yourname.ioi` (`group.` and then your bundle ID), **Continue**, **Register**.

Then you need four App IDs. For each one, [Apple's steps](https://developer.apple.com/help/account/identifiers/register-an-app-id/) are:

1. Open [Identifiers](https://developer.apple.com/account/resources/identifiers/list) and press **+**.
2. Choose **App IDs**, **Continue**. Type **App**, **Continue**.
3. **Description**: anything, say `IOI`, `IOI phone widget`, `IOI watch`, `IOI widget`. **Explicit**, and paste the bundle ID. Tick only the capabilities listed below.
4. **Continue**, **Register**.

Swap in yours:

- `com.yourname.ioi`: tick **App Groups**
- `com.yourname.ioi.widget`: tick **App Groups** and **Data Protection** (Complete Protection)
- `com.yourname.ioi.watchkitapp`
- `com.yourname.ioi.watchkitapp.widget`

Then open each of the first two again, press **Configure** next to **App Groups**, tick your group and **Save**.

While you're there, note your **Team ID** (10 characters, on your [membership page](https://developer.apple.com/account)).

## 3. Create the app in App Store Connect

In [App Store Connect](https://appstoreconnect.apple.com): **Apps > + > New App** ([Apple's steps](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/)).

| Field | Pick |
|---|---|
| Platforms | **iOS** (the watch app comes with it) |
| Name | `IOI` |
| Primary language | yours |
| Bundle ID | your first one, `com.yourname.ioi` |
| SKU | anything, say `ioi` |
| User Access | **Full Access** |

Press **Create**. Store names have to be unique, so if Apple says `IOI` is taken, type `IOI: Indicator of Interest`. The name under the icon stays IOI either way. Bundle ID missing from the list? Step 2 isn't finished.

## 4. Make the key

This is how GitHub proves to Apple it's you. ([Apple's steps](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/))

1. **Users and Access > Integrations**. It opens on **App Store Connect API**. The first time, press **Request Access**, tick the box, **Submit** (only the Account Holder can). Apple reviews requests one by one, so come back later if the next step isn't there yet.
2. **Team Keys > Generate API Key** (or **+** if you already have one). Name it `github`. Access: **Admin**. **Generate**.
3. Press **Download** to get the `.p8` file. **You only get one chance.** Note the **Key ID** next to it and the **Issuer ID** at the top of the page.

Why Admin: signing happens in Apple's cloud with [certificates Apple keeps](https://developer.apple.com/help/account/certificates/cloud-managed-certificates/), and lower roles [are widely reported](https://developer.apple.com/forums/thread/698117) to fail with "Cloud signing permission error". Admin can do nearly anything in your account, so treat that file like your password. If it ever leaks, revoke it on the same page.

## 5. Set up GitHub

All of this is on the repository's page, under **Settings**, and you can do the first two parts while you wait for Apple. **Never paste the key or its IDs into a chat, an issue or a file in the repository.**

The repository is public and other people can write to it, so do the first two parts **before** adding secrets.

### Lock main

[**Rules > Rulesets**](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-rulesets/creating-rulesets-for-a-repository) **> New ruleset > New branch ruleset**.

1. Name `main`, **Enforcement status**: **Active**.
2. **Bypass list > Add bypass**: **Repository admin**.
3. **Target branches > Add a target > Include default branch**.
4. Tick **Restrict updates**, **Restrict deletions** and **Block force pushes**.
5. Press **Create**.

Now only people with the Admin role can change `main`. Everyone else works on their own branch and opens a pull request, and an admin merges it. If Noah should keep pushing to `main` as [the helping out page](../CONTRIBUTING.md#who-can-do-what) says, give them the Admin role too. When you do, GitHub may ask you to confirm you're bypassing the rule.

### Make the protected environment

[**Environments**](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments) **> New environment**, called exactly `testflight`, **Configure environment**.

- **Required reviewers**: tick it and add yourself. Leave **Prevent self-review** off, or you can't approve your own run. Press **Save protection rules**.
- **Deployment branches and tags**: **Selected branches and tags**, **Add deployment branch or tag rule**, branch `main`.
- Untick **Allow administrators to bypass configured protection rules** and save again.

### Add the three secrets, inside that environment

On the same page, under **Environment secrets**, press **Add secret** three times. Not the repository secrets page: those can be read from any branch.

| Name | What goes in it |
|---|---|
| `ASC_KEY_ID` | the Key ID |
| `ASC_ISSUER_ID` | the Issuer ID |
| `ASC_KEY` | all of the `.p8` file, BEGIN and END lines too |

To copy the file, run this in Terminal with your Key ID in place of `KEYID` (it's in the file's name), then paste into GitHub:

```sh
pbcopy < ~/Downloads/AuthKey_KEYID.p8
```

Then put the `.p8` somewhere safe (a password manager is good), delete it from Downloads and copy something else so it leaves the clipboard.

### Add the two variables

**Secrets and variables > Actions >** the **Variables** tab **> New repository variable**, then **Add variable**. These aren't secret.

| Name | What goes in it |
|---|---|
| `BUNDLE_ID` | your first bundle ID, `com.yourname.ioi` |
| `APPLE_TEAM_ID` | your Team ID |

### Why this keeps your key safe

GitHub only hands the secrets to a job that runs in `testflight`. That environment refuses every branch except `main`, so someone editing the workflow on their own branch gets nothing. They can't get it onto `main` without you, and even a run on `main` waits for your approval. The part that builds the app (including other people's libraries) never gets the key. The key file is deleted when the upload step ends.

The one thing left to you: **don't approve a run or merge a change you don't understand**, especially in `.github` or `scripts`.

## 6. Press the button

1. **Actions > TestFlight > Run workflow**, branch `main`, **untick Dry run**, **Run workflow**.
2. Wait for the **build** job, usually under 15 minutes. Then the run says it's waiting for review.
3. Open the run and read its summary (commit, bundle ID, server, App Store or not, build number). Anyone with write access can change the variables, so make sure **Server** says "none, demo data" or is your own project's address. Then **Review deployments**, tick **testflight**, [**Approve and deploy**](https://docs.github.com/en/actions/managing-workflow-runs-and-deployments/managing-deployments/reviewing-deployments). Do it within **5 days**, because the built app is only kept that long.

Green means Apple has it. Apple then processes it and emails you when it's done. Watch the **TestFlight** tab in App Store Connect. Build numbers go up on their own.

## 7. Install it

1. In [App Store Connect](https://appstoreconnect.apple.com): **Apps >** your app **> TestFlight**, then **+** next to **Internal Testing** ([Apple's steps](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)). Name the group, tick **Enable automatic distribution**, **Create**.
2. In the group, **Invite Testers**, tick yourself, **Add**. Account in your parent's name? You aren't in that list until they invite you as in [step 8](#8-invite-noah). Internal testing doesn't wait for App Review. If the group shows no build once processing is done, add it there with **+** next to Builds.
3. On your iPhone, install [TestFlight](https://apps.apple.com/app/testflight/id899247664), open the invite email, tap **View in TestFlight**, **Accept**, then **Install**.
4. Watch: in TestFlight on the iPhone, open IOI and use the install button for the Watch app under **Information**. If it's already on your wrist, you're done. ([Apple's steps](https://testflight.apple.com/))
5. Open IOI on both. Put the IOI widget on a watch face if you want the one-tap button. On the iPhone you can add the **Log an IOI** button to the Lock Screen or Control Center, and the **Today** widget to the Home Screen.

**It's running on fake data** (a demo build). No server is connected yet, so nothing leaves your phone and friends are made up. Tap **Set up IOI** and make up an email (the app shows you the code), or tap **I have an account** and use `alex@example.com` with `123456` for an account with a week of history. It forgets your sign-in when the app is fully closed. The age check goes by the birthday you type.

When you have a server ([here's how](../supabase/README.md)), add variables `SERVER_URL` and `SERVER_KEY` (the **publishable** key, never the secret one: variables show up in the public log) and run the workflow again. Set both or neither. With both, the demo is left out of the build.

**For the App Store**, also tick **For the App Store** when you run it. The run then stops if either variable is missing, looks like a placeholder or is a secret key, if `App/Screens/Legal.swift` still has blanks like `[COMPANY NAME]`, or if demo people are found in the built app. Only submit a build made this way: one made without the tick and without a server is a demo, and App Review refuses demos.

Fonts: the iPhone app carries both faces. The Watch app and the iPhone widget only use Bold, so `project.yml` leaves Light out of them. To use Light there, remove that target's `excludes` line and list the file under `UIAppFonts`.

A build lasts **90 days**. After that, run the workflow again and update in TestFlight.

## 8. Invite Noah

1. **Users and Access**, under **People** press **+** ([Apple's steps](https://developer.apple.com/help/app-store-connect/manage-your-team/add-and-edit-users)). Their name and email, role **Marketing** (it can't touch your signing), **Next**, pick only this app, **Invite**.
2. They accept the email within **3 days**, or you send it again.
3. Back in your internal group, **Invite Testers**, tick them, **Add**.

If they don't show up in that list, use **External Testing** instead ([Apple's steps](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/)): **+** next to it to make a group, **Add Builds**, fill in the test information (under sign-in, give `alex@example.com` and `123456` while it's on fake data), **Submit Review**, then **+** next to Testers with their email. The first external build waits for Apple's beta review.

## Apple's age range, before the App Store (needs the paid account)

The app can ask iOS 26 for the person's age range. Without Apple's [entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.declared-age-range) the question silently gets no answer and the typed birthday decides. It is off for now. To switch it on:

1. At [Identifiers](https://developer.apple.com/account/resources/identifiers/list), open your first App ID (`com.yourname.ioi`), tick **Declared Age Range** and save. The other IDs don't need it.
2. In `project.yml`, under `targets:` > `IOIApp:` > `entitlements:` > `properties:`, add one line below the app group:

   ```yaml
           com.apple.developer.declared-age-range: true
   ```

3. Do a dry run, then a real one.

Nothing else changes: `scripts/testflight.sh` already signs the unsigned archive with no identity (ad-hoc), so that Apple's signing at upload keeps the app group. With that line it keeps this entitlement too, and stops if it isn't there. **Not yet tried against a real account.** To check, in [App Store Connect](https://appstoreconnect.apple.com) open your build under **TestFlight**, look at its **Build Metadata** and find the entitlement listed for the app.

If you also build from Xcode with a free Apple Account and signing now fails on this capability, delete that line on your own copy.

## When it goes wrong

Open the red run, then the red job and its red step. If the build itself failed to compile, the run's summary page lists the errors too.

| It says or does | Do this |
|---|---|
| `APPLE_TEAM_ID is not set`, or `set the BUNDLE_ID variable` | Add the variables in step 5. |
| `APPLE_TEAM_ID should be 10 capital letters and digits` | Copy it again from the membership page, with no spaces. |
| `BUNDLE_ID is not a bundle ID` | No spaces, quotes or underscores. Something like `com.yourname.ioi`. |
| `set both SERVER_URL and SERVER_KEY` | Add both variables. For a demo build, remove both and leave **For the App Store** unticked. |
| `SERVER_URL is not a real server's address` or `SERVER_KEY looks like a placeholder` | Copy both again from your Supabase project. |
| `the legal pages still have placeholders` | Fill in the three lines at the top of `App/Screens/Legal.swift` and merge that into `main`. |
| `demo data in a build with a server` | Something compiled the demo in anyway. Don't submit that build. It's a bug to fix. |
| `SERVER_KEY is not the publishable key` | Use the `sb_publishable_...` one. If you pasted a secret key, replace it in Supabase too. |
| Both jobs are skipped | You ran it from a branch other than `main`. |
| The upload job is skipped | **Dry run** was still ticked. |
| It uploaded without asking you, or `ASC_KEY is not set` | The `testflight` environment or its protection is missing, or a secret is misspelled or saved outside it. Redo step 5. |
| `ASC_ISSUER_ID is not set` | Same place: add that secret. |
| `ASC_KEY_ID should only be capital letters and digits` | Just the Key ID, not the file name. |
| `ASC_KEY should be the whole .p8 file` | Paste it again, with the BEGIN and END lines. |
| `Cloud signing permission error` | The key isn't Admin. Roles can't be edited: revoke it, make a new one, replace all three secrets. |
| Authentication failed, or 401 | Wrong Key ID or Issuer ID, or the key was revoked. |
| Something about an agreement or license | Sign in to App Store Connect (look in **Business**) and the developer website and accept it. |
| No suitable application record | Step 3 isn't done, or `BUNDLE_ID` doesn't match it. |
| No profiles for, or an identifier is not available | Check all four IDs and the app group in step 2. An ID someone else owns means picking another. |
| The upload job can't download `unsigned-archive` | You approved after 5 days. Press **Run workflow** again. |
| Build version already used | Press **Run workflow** again for a new number. |
| Branch is not allowed to deploy | Run it from `main`. |
| `The job was not acquired by Runner of type hosted` | GitHub had no free Mac. Open the run and press **Re-run jobs > Re-run failed jobs**, later if it happens again. Approve the upload again if it asks. |
| The build job fails while compiling | The code on `main` is broken. Fix that first, then run again. |
| Upload is green but no build appears | Give it an hour and check your email. Apple mails the reason if it rejects one. |

Anything else: copy the lines with `error:` and ask for help. Read them first, and don't include keys or IDs.
