-- People I have blocked, so I can unblock them. A blocked person's profile is otherwise
-- unreadable; this returns only the name I already knew, and only to the blocker.
create function public.blocked_profiles() returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name from public.blocks b
  join public.profiles p on p.id = b.blocked
  where b.blocker = auth.uid()
$$;

revoke execute on function public.blocked_profiles() from public, anon, authenticated, service_role;
grant execute on function public.blocked_profiles() to authenticated;
