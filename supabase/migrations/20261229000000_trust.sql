-- Resends ------------------------------------------------------------------------
-- The same rules as before, but the row being resent is now locked. A delete arriving
-- between the check and the write could otherwise turn a resend into a new, unchecked row.
create or replace function private.check_ioi() returns trigger
language plpgsql set search_path = '' as $$
declare
  latest bigint := extract(epoch from now())::bigint + 600; -- 10 min of clock skew, no past limit
  new_day integer := ((new.occurred_at + new.utc_offset - 14400) / 86400)::integer;
begin
  if tg_op = 'UPDATE' then
    if new.id <> old.id or new.owner <> old.owner then
      raise exception 'immutable_column' using errcode = 'PT422';
    end if;
    new.occurred_at := old.occurred_at;
    new.logged_at := old.logged_at;
    new.utc_offset := old.utc_offset;
    return new;
  end if;
  -- one new entry at a time per user and day, so parallel inserts cannot pass the cap
  perform pg_advisory_xact_lock(hashtextextended(new.owner::text || new_day::text, 1));
  perform 1 from public.iois where id = new.id and owner = new.owner for update;
  if found then
    return new; -- an upsert of my own row: continues as an update
  end if;
  if new.occurred_at > latest or new.logged_at > latest then
    raise exception 'future_time' using errcode = 'PT422';
  end if;
  if new.utc_offset not between -43200 and 50400 then
    raise exception 'bad_offset' using errcode = 'PT422';
  end if;
  if (select count(*) from public.iois where owner = new.owner and day = new_day) >= 10 then
    raise exception 'day_full' using errcode = 'PT422';
  end if;
  return new;
end $$;

-- Reports -------------------------------------------------------------------------
-- A report cannot name one person and another person's entry: whoever handles it deletes
-- the entry by its id. An id that no longer exists is accepted, so a late report is not lost.
create or replace function private.check_report() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select name into new.target_name from public.profiles where id = new.target;
  if not found
     or not exists (select 1 from public.profiles where id = new.reporter)
     or new.target = new.reporter
     or exists (select 1 from public.iois where id = new.ioi_id and owner <> new.target) then
    raise exception 'invalid_report';
  end if;
  -- one at a time per reporter, so parallel reports cannot pass the limit
  perform pg_advisory_xact_lock(hashtextextended(new.reporter::text, 3));
  if (select count(*) from public.reports
      where reporter = new.reporter and created_at > now() - interval '24 hours') >= 50 then
    raise exception 'too_many_reports';
  end if;
  return new;
end $$;

-- Reactions -----------------------------------------------------------------------
-- Only to a day with something posted, which is all the app offers. Otherwise a friend
-- could mark days you chose not to share. A posted entry is at most a day ahead, so this
-- also keeps the old limit on future days.
alter policy add on public.reactions
  with check (from_user = (select auth.uid()) and owner in (select private.readable_ids())
    and exists (select 1 from public.iois i
      where i.owner = reactions.owner and i.day = reactions.day and i.posted));
alter policy edit on public.reactions
  using (from_user = (select auth.uid()))
  with check (from_user = (select auth.uid()) and owner in (select private.readable_ids())
    and exists (select 1 from public.iois i
      where i.owner = reactions.owner and i.day = reactions.day and i.posted));

-- Closed accounts -----------------------------------------------------------------
-- A banned user's access token works until it expires (an hour). Without this they could
-- use it to make a new profile, with a new name and birth date, after theirs was removed.
create function private.refuse_banned() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from auth.users where id = new.id and banned_until > now()) then
    raise exception 'account_closed';
  end if;
  return new;
end $$;
revoke execute on function private.refuse_banned() from public, anon, authenticated, service_role;

create trigger refuse_banned before insert on public.profiles
  for each row execute function private.refuse_banned();
