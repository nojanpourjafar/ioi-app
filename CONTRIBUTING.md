# Helping out

Find something broken, ugly or confusing? Open an issue. A screenshot and how you got there is plenty.

Want to change something?

1. Say what you're picking up in an issue first, so two people don't edit the same file.
2. Make a branch: `git checkout main && git pull && git checkout -b your-change`
3. Run `xcodegen generate` after every pull. `IOI.xcodeproj` is made from `project.yml`, so change that file and not the project.
4. Keep it small. One change per pull request.
5. Run the tests in the README, then push your branch and open a pull request with `gh pr create`.

Don't push straight to `main`. Every push there cancels the test run that's going.

Rules we don't bend:

- Contacts, selfies and heart rate never leave the device.
- Never commit a key, a password or anyone's real details.
- Never edit an old file in `supabase/migrations`. Add a new one.
- New logic comes with a test.
