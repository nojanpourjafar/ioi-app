# Server

The app talks to a Supabase project: the database rules in `migrations/`, one function
(`functions/delete-account`) and email sign-in codes. With `SERVER_URL` and `SERVER_KEY`
empty it runs on demo data instead.

## Set up a hosted project

Run the commands from the repository root, with the [Supabase CLI](https://supabase.com/docs/guides/local-development/cli/getting-started).

1. Create a project at [supabase.com](https://supabase.com/dashboard). Note its reference ID
   (the first part of its URL) and keep the database password.
2. Apply the migrations and deploy the function:

   ```sh
   supabase login
   supabase link --project-ref <reference-id>
   supabase db push
   supabase functions deploy delete-account
   ```

3. Set up your own SMTP sender under Authentication > Emails > SMTP settings. The built-in
   sender only mails your own organisation's members, two an hour, and free projects cannot
   edit templates while using it.
4. Under Authentication > Email Templates, set **both** "Confirm sign up" and "Magic link or OTP"
   to the subject `Your Said Hello sign-in code` and the body of `templates/code.html`. The body must keep
   `{{ .Token }}`: the app asks for that code and has no link to follow.
5. Under Authentication, in the email provider and sign-in settings, match `config.toml`:
   "Confirm email" on, code length 6, code expiry 600 seconds, anonymous sign-ins off.
   Sign-in is by emailed code only: a migration blanks any password, so none ever works.
6. Under Authentication > Rate Limits, raise the emails per hour (30 with custom SMTP) to
   what you expect at launch.

Do not run `supabase config push`: `config.toml` holds local addresses.

## Point the app at it

In `project.yml`, under `settings.base`:

```yaml
SERVER_URL: "https://<reference-id>.supabase.co"
SERVER_KEY: "sb_publishable_..."
```

Both are in the dashboard under Project Settings > API keys. Use the **publishable** key only.
It is meant to be public. Never put a secret or `service_role` key in the app or in this
repository: it bypasses every access rule.

Then check sign-up, sign-in and account deletion once with a real email address. CI tests them
against the local stack only, not against your project or your SMTP sender.

## Safety reports

**Before release, set up an alert: nothing tells you about a new report yet.** The terms
promise a review within 24 hours. Once you have an email service, add a Database Webhook
(dashboard, under Database) on inserts into `public.reports` that reaches it. Most email
services need a small Edge Function in between to build the message; it is not written yet.
Until then, read the `reports` table every day.

Each report has `target` (the account), `target_name` (its name when reported), `ioi_id` and
`reason`. To remove an account, delete its user under Authentication > Users; their profile,
entries, friendships and reactions go with it, and the report stays. They can sign up again.

## Tests

`.github/workflows/db.yml` starts the local stack and runs the database tests, the HTTP tests
and the app's own backend code (`LocalStackTests`) against it.
