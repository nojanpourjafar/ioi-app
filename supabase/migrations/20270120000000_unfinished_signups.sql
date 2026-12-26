-- Someone who verified an email and never picked a name has no way to delete the account in the app,
-- so their address stayed for good. It now goes 30 days after they last signed in.
-- A ban is kept: deleting it would let the person sign up again.
create function private.purge_unfinished_signups() returns bigint
language sql set search_path = '' as $$
  with gone as (
    delete from auth.users u
    where greatest(u.created_at, u.last_sign_in_at) < now() - interval '30 days'
      and u.banned_until is null
      and not exists (select 1 from public.profiles where id = u.id)
      and not exists (select 1 from private.review_account where user_id = u.id)
    returning 1)
  select count(*) from gone
$$;
revoke execute on function private.purge_unfinished_signups() from public, anon, authenticated, service_role;

select cron.schedule('purge-unfinished-signups', '57 3 * * *', 'select private.purge_unfinished_signups()');
