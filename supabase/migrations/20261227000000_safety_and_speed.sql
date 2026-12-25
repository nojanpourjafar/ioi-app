-- Passwords -----------------------------------------------------------------------
-- The app signs in with emailed codes only, but the auth API also takes passwords from
-- anyone holding the public key. No password is ever stored, so whoever signed up with
-- someone else's address cannot get in after its owner has.

create function private.drop_password() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.encrypted_password := '';
  return new;
end $$;
revoke execute on function private.drop_password() from public, anon, authenticated, service_role;

create trigger drop_password before insert or update of encrypted_password on auth.users
  for each row execute function private.drop_password();

update auth.users set encrypted_password = '' where encrypted_password <> '';

-- Reports -------------------------------------------------------------------------
-- A report keeps the name it was about, so a rename or deletion does not hide it.
alter table public.reports add column target_name text;
update public.reports r set target_name = p.name from public.profiles p where p.id = r.target;

create or replace function private.check_report() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select name into new.target_name from public.profiles where id = new.target;
  if not found
     or not exists (select 1 from public.profiles where id = new.reporter)
     or new.target = new.reporter then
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

comment on function private.purge_old_reports() is
  'Deletes reports older than 12 months. Run daily by the purge-old-reports cron job.';

-- Blocked names -------------------------------------------------------------------
-- The blocker keeps the name they could see when they blocked. A later rename does not
-- reach them, and blocking a stranger's id reveals nothing.
alter table public.blocks add column name text;
update public.blocks b set name = p.name from public.profiles p where p.id = b.blocked;

create function private.name_block() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.name := (
    select p.name from public.profiles p
    where p.id = new.blocked
      and (p.id in (select private.readable_ids())
        or (private.band_of(p.id) = private.band_of(new.blocker)
          and exists (select 1 from public.friend_requests r
            where r.from_user = p.id and r.to_user = new.blocker))));
  return new;
end $$;
revoke execute on function private.name_block() from public, anon, authenticated, service_role;

create trigger name_block before insert on public.blocks
  for each row execute function private.name_block();

create or replace function public.blocked_profiles() returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select b.blocked, coalesce(b.name, 'Someone') from public.blocks b
  where b.blocker = auth.uid()
$$;

-- Invisible names -----------------------------------------------------------------
-- Refuses zero-width spaces and the characters that reorder surrounding text, and names
-- with nothing to see. Joiners (U+200C, U+200D) stay: emoji and several scripts need them.
-- not valid: a name stored earlier does not stop this migration.
alter table public.profiles add constraint profiles_name_visible check (
  name !~ '[\u200B\u202A-\u202E\u2060-\u2069\uFEFF]'
  and regexp_replace(name,
    '[\s\u0085\u00A0\u00AD\u034F\u061C\u115F\u1160\u1680\u17B4\u17B5\u180E\u2000-\u200F\u2028\u2029\u202F\u205F-\u206F\u2800\u3000\u3164\uFE00-\uFE0F\uFFA0\U000E0000-\U000E0FFF]',
    '', 'g') <> ''
) not valid;

-- Speed ---------------------------------------------------------------------------
-- The feed and reactions are read by day across many owners.
create index on public.iois (day) where posted;
create index on public.reactions (day);

-- (select auth.uid()) is evaluated once per query instead of once per row. Same rules.
alter policy rename on public.profiles
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

alter policy read on public.iois using (owner = (select auth.uid()) or (
  posted
  and owner in (select private.readable_ids())
  and owner not in (select private.reported_users())
  and id not in (select private.reported_iois())));
alter policy add on public.iois with check (owner = (select auth.uid()));
alter policy edit on public.iois
  using (owner = (select auth.uid())) with check (owner = (select auth.uid()));
alter policy remove on public.iois using (owner = (select auth.uid()));

alter policy read on public.friendships
  using ((user_low = (select auth.uid()) and user_high in (select private.readable_ids()))
      or (user_high = (select auth.uid()) and user_low in (select private.readable_ids())));
alter policy remove on public.friendships using ((select auth.uid()) in (user_low, user_high));

alter policy read on public.friend_requests using ((select auth.uid()) in (from_user, to_user));

alter policy read on public.blocks using (blocker = (select auth.uid()));
alter policy add on public.blocks with check (blocker = (select auth.uid()));
alter policy remove on public.blocks using (blocker = (select auth.uid()));

alter policy add on public.reports with check (reporter = (select auth.uid()));

-- A friend further east can already be on tomorrow. Later days would only fill the owner's download.
alter policy add on public.reactions
  with check (from_user = (select auth.uid()) and owner in (select private.readable_ids())
    and day <= (select floor(extract(epoch from now()) / 86400)::int + 1));
alter policy edit on public.reactions
  using (from_user = (select auth.uid()))
  with check (from_user = (select auth.uid()) and owner in (select private.readable_ids())
    and day <= (select floor(extract(epoch from now()) / 86400)::int + 1));
alter policy remove on public.reactions using (from_user = (select auth.uid()));
