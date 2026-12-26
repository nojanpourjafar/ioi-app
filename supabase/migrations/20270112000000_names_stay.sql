-- The app never renames anyone, but its server let a changed copy do it: show friends an insult,
-- then take the old name back before a report could record it. Only the owner can rename now.
revoke update (name) on public.profiles from authenticated;
