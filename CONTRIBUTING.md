# Helping out

Find something broken, ugly or confusing? Open an issue. A screenshot and how you got there is plenty.

## Your first pull request

This is for people with write access. No access? In step 3, replace the first line with `gh repo fork nojanpourjafar/ioi-app --clone`. The rest is the same.

**1. Accept the invite.** Click the link in GitHub's email, or open [the invitations page](https://github.com/nojanpourjafar/ioi-app/invitations).

**2. Sign in from Terminal.** You need Git and the [GitHub CLI](https://cli.github.com) (`brew install gh`, or the installer on that page). Typing `git --version` on a new Mac offers to install Git.

```sh
gh auth login --hostname github.com --git-protocol https --web
gh auth setup-git
```

It shows a short code, opens your browser and ends with "Logged in as" and your username.

**3. Get the code.** The second command keeps your real email out of this public repo.

```sh
gh repo clone nojanpourjafar/ioi-app
cd ioi-app
git config user.email "$(gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"')"
git config user.name "$(gh api user --jq .login)"
```

**4. Pick something and say so** in an issue, so two people don't edit the same file.

**5. Make a branch.** Already on one? Skip to 6.

```sh
git switch main
git pull
git switch -c your-change
```

**6. Change it and try it.** [Run it and test it](README.md#run-it) with Xcode 26.6. After every pull, run `xcodegen generate` again: `IOI.xcodeproj` is made from `project.yml`, so change that file and not the project. No Xcode yet? Open the pull request anyway and GitHub runs the tests for you.

**7. Send it.** Look at what `git status` lists before you add it.

```sh
git status
git add -A
git commit -m "Say what you changed"
git push -u origin HEAD
gh pr create --fill
```

The last command prints a link to your pull request.

**8. Wait for the checks.** They can take half an hour. From a fork, GitHub may hold your first run until the owner approves it. If it says there are no checks yet, run it again in a minute.

```sh
gh pr checks --watch
```

A red one? Open its link, read the failing step, fix it, then `git add -A`, `git commit` and `git push`. The pull request updates itself.

**9. That's it.** Once it's green, the repo owner has a look and merges it.

If `main` moved while you were working, bring it into your branch with `git pull --no-rebase --no-edit origin main`, then `git push`. Working from a fork, say `upstream` instead of `origin` there, and in step 5 use `git pull upstream main`.

Keep it small: one change per pull request. Don't push straight to `main`, because every push there cancels the test run that's going.

## Rules we don't bend

- Contacts, selfies and heart rate never leave the device.
- Never commit a key, a password or anyone's real details.
- Never edit an old file in `supabase/migrations`. Add a new one.
- New logic comes with a test.
