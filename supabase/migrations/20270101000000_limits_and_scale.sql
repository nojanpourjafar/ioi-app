-- Speed ---------------------------------------------------------------------------
-- `x in (select f())` cannot use an index, so each read of friends' rows went through
-- everyone's. `x = any (array(select f()))` can. Who may see what is unchanged.
alter policy read on public.profiles
  using (id = any (array(select private.readable_ids())));

alter policy read on public.iois using (
  owner = any (array_append(array(select private.readable_ids()), (select auth.uid())))
  and (owner = (select auth.uid()) or (
    posted
    and owner not in (select private.reported_users())
    and id not in (select private.reported_iois()))));

alter policy read on public.reactions
  using (owner = any (array(select private.readable_ids()))
     and from_user = any (array(select private.readable_ids()))
     and owner not in (select private.reported_users())
     and from_user not in (select private.reported_users()));

create or replace function public.stats(from_day integer, to_day integer)
returns table (user_id uuid, name text, iois integer, approaches integer, days integer[], approach_days integer[])
language sql stable security definer set search_path = '' as $$
  select p.id, p.name,
    count(i.id)::integer,
    (count(i.id) filter (where i.approached))::integer,
    coalesce(array_agg(distinct i.day) filter (where i.id is not null), '{}'),
    coalesce(array_agg(distinct i.day) filter (where i.approached), '{}')
  from public.profiles p
  left join public.iois i on i.owner = p.id and i.day between stats.from_day and stats.to_day
  where p.id = any (array(select private.readable_ids()))
    and p.id not in (select private.reported_users())
  group by p.id
$$;

-- Limits --------------------------------------------------------------------------
-- A day holds ten entries, but there are any number of past days. So new entries are also
-- limited per account: 300 in 24 hours, which is 30 full days saved up offline. The refusal
-- is HTTP 429, not PT422, so the app keeps the entry and sends it later.
create table private.new_entries (
  user_id uuid primary key references public.profiles on delete cascade,
  since timestamptz not null default now(),
  n integer not null default 1
);
alter table private.new_entries enable row level security;
revoke all on private.new_entries from public, anon, authenticated, service_role;

-- After insert, so a resend of an existing entry is not counted. A refused insert
-- rolls its own count back.
create function private.count_new_entry() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  total integer;
begin
  insert into private.new_entries as c (user_id) values (new.owner)
  on conflict (user_id) do update set
    n = case when c.since > now() - interval '24 hours' then c.n + 1 else 1 end,
    since = case when c.since > now() - interval '24 hours' then c.since else now() end
  returning n into total;
  if total > 300 then
    raise exception 'too_many_new_entries' using errcode = 'PT429';
  end if;
  return null;
end $$;
revoke execute on function private.count_new_entry() from public, anon, authenticated, service_role;

create trigger count_new_entry after insert on public.iois
  for each row execute function private.count_new_entry();

-- Trimming only ignored spaces at the ends, so a renamed name could be any size.
alter table public.profiles add constraint profiles_name_short
  check (char_length(name) <= 24) not valid;

-- Parallel calls could all pass the limit of 20 codes.
create or replace function public.create_invite() returns text
language plpgsql security definer set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; -- 32, so bytes map evenly
  bytes bytea := extensions.gen_random_bytes(10);
  new_code text := '';
begin
  if not exists (select 1 from public.profiles where id = auth.uid()) then
    raise exception 'no_profile';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text, 4));
  delete from public.invites where owner = auth.uid() and expires_at <= now();
  if (select count(*) from public.invites where owner = auth.uid()) >= 20 then
    raise exception 'too_many_invites';
  end if;
  for i in 0..9 loop
    new_code := new_code || substr(alphabet, get_byte(bytes, i) % 32 + 1, 1);
  end loop;
  insert into public.invites (code, owner) values (new_code, auth.uid());
  return new_code;
end $$;

-- The auth API stores whatever a caller sends as profile data, of any size, both on the
-- user and on the sign-in identity. The app sends none.
create function private.cap_user_data() returns trigger
language plpgsql set search_path = '' as $$
begin
  if octet_length(new.raw_user_meta_data::text) > 2048 then
    new.raw_user_meta_data := '{}';
  end if;
  return new;
end $$;
create function private.cap_identity_data() returns trigger
language plpgsql set search_path = '' as $$
begin
  if octet_length(new.identity_data::text) > 2048 then
    -- what the auth server itself needs
    new.identity_data := jsonb_strip_nulls(jsonb_build_object(
      'sub', new.identity_data -> 'sub', 'email', new.identity_data -> 'email',
      'email_verified', new.identity_data -> 'email_verified',
      'phone_verified', new.identity_data -> 'phone_verified'));
  end if;
  return new;
end $$;
revoke execute on function private.cap_user_data(), private.cap_identity_data()
  from public, anon, authenticated, service_role;

create trigger cap_user_data before insert or update of raw_user_meta_data on auth.users
  for each row execute function private.cap_user_data();
create trigger cap_identity_data before insert or update of identity_data on auth.identities
  for each row execute function private.cap_identity_data();
