# Helping out

Find something broken, ugly or confusing? Open an issue. A screenshot and how you got there is plenty.

## Who can do what

Nojan and Noah both run this. Either of you can push to any branch, merge, start test runs and change anything here. Nobody has to ask first or wait for a review.

- **Small or safe?** Push straight to `main`.
- **Big or might break?** Use a branch and a pull request, then merge it yourself once it's green.
- **Before you start:** pull, then put your name on the line in [TODO.md](TODO.md) and push that. It's how we avoid doing the same thing twice.
- **Broke `main`?** Whoever sees it first fixes it or runs `git revert`.
- **Never force-push** `main` or a branch someone else is on.

## Your first pull request

This is for people with write access. No access? In step 3, replace the first line with `gh repo fork ioiapp/ioi-app --clone`. The rest is the same.

**1. Accept the invite.** Click the link in GitHub's email, or open [the organization invite](https://github.com/orgs/ioiapp/invitation). If `git push` later says permission denied or 403, you can read the repo but not write to it. Ask an owner of `ioiapp` for the Write role.

**2. Sign in from Terminal.** You need Git and the [GitHub CLI](https://cli.github.com) (`brew install gh`, or the installer on that page). Typing `git --version` on a new Mac offers to install Git.

```sh
gh auth login --hostname github.com --git-protocol https --web
gh auth setup-git
```

It shows a short code, opens your browser and ends with "Logged in as" and your username.

**3. Get the code.** The second command keeps your real email out of this public repo.

```sh
gh repo clone ioiapp/ioi-app
cd ioi-app
git config user.email "$(gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"')"
git config user.name "$(gh api user --jq .login)"
```

**4. Pick something and say so.** Put your name on it in [TODO.md](TODO.md), or open an issue if you don't have write access.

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

**9. That's it.** Once it's green, merge it with `gh pr merge --merge`. From a fork, one of us has a look and merges it.

If `main` moved while you were working, bring it into your branch with `git pull --no-rebase --no-edit origin main`, then `git push`. Working from a fork, say `upstream` instead of `origin` there, and in step 5 use `git pull upstream main`.

Keep it small: one change per pull request.

## Rules we don't bend

- Contacts, selfies and heart rate never leave the device.
- Never commit a key, a password or anyone's real details.
- Never edit an old file in `supabase/migrations`. Add a new one.
- New logic comes with a test.
