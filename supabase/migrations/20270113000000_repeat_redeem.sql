-- A code is used up when it works. If that answer is lost on the way back, asking again must give
-- the same yes, to the same person only. Kept until the code would have expired.
create table private.redeemed_codes (
  user_id uuid not null references public.profiles on delete cascade,
  code text not null,
  inviter uuid not null references public.profiles on delete cascade,
  expires_at timestamptz not null,
  primary key (user_id, code)
);
create index on private.redeemed_codes (inviter);
alter table private.redeemed_codes enable row level security;
revoke all on private.redeemed_codes from public, anon, authenticated, service_role;

create or replace function public.redeem_invite(p_code text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  given text := upper(btrim(p_code));
  inviter uuid;
  ends timestamptz;
begin
  if not exists (select 1 from public.profiles where id = me) then return false; end if;
  -- one attempt at a time per user, so parallel guesses cannot slip past the limit
  perform pg_advisory_xact_lock(hashtextextended(me::text, 2));
  delete from private.redeem_failures where user_id = me and at < now() - interval '1 hour';
  if (select count(*) from private.redeem_failures where user_id = me) >= 10 then return false; end if;

  -- row lock: two people redeeming one code cannot both succeed
  select i.owner, i.expires_at into inviter, ends from public.invites i
    where i.code = given and i.expires_at > now() for update;
  if inviter is not null and inviter <> me then
    perform private.lock_pair(me, inviter);
    if private.band_of(me) = private.band_of(inviter)
       and not private.blocked_pair(me, inviter)
       and inviter not in (select private.readable_ids()) then
      insert into public.friend_requests (from_user, to_user) values (me, inviter)
        on conflict do nothing;
      delete from public.invites where code = given;
      delete from private.redeemed_codes where expires_at <= now();
      insert into private.redeemed_codes as r (user_id, code, inviter, expires_at)
        values (me, given, inviter, ends)
        on conflict (user_id, code) do update set inviter = excluded.inviter, expires_at = excluded.expires_at;
      return true;
    end if;
  end if;

  -- The same yes again. Nothing is asked again, and a block still wins.
  if exists (select 1 from private.redeemed_codes r
      where r.user_id = me and r.code = given and r.expires_at > now()
        and not private.blocked_pair(me, r.inviter)) then
    return true;
  end if;

  insert into private.redeem_failures (user_id) values (me);
  return false;
end $$;
