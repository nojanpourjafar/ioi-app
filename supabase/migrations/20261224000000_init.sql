-- Access rules live here. Every table has row level security, clients get only the
-- grants listed at the bottom, and `anon` gets nothing.
--
-- A permanent refusal of an entry (it will never be accepted, do not retry) is either
-- SQLSTATE PT422, which the API returns as HTTP 422, or 42501 (not yours).

create extension if not exists pgcrypto with schema extensions;
create schema private; -- not listed in [api].schemas, so never reachable over HTTP

-- Tables ------------------------------------------------------------------------

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 24 and name !~ '[[:cntrl:]]')
);

create table private.birthdates (
  user_id uuid primary key references public.profiles on delete cascade,
  birth_date date not null
);

create table public.iois (
  id uuid primary key,
  owner uuid not null default auth.uid() references public.profiles on delete cascade,
  occurred_at bigint not null check (occurred_at > 0),
  logged_at bigint not null check (logged_at > 0),
  utc_offset integer not null check (utc_offset between -43200 and 50400),
  -- local day, rolling over at 04:00
  day integer generated always as (((occurred_at + utc_offset - 14400) / 86400)::integer) stored,
  approached boolean not null default false,
  posted boolean not null default false
);
create index on public.iois (owner, day);

create table public.friendships (
  user_low uuid not null references public.profiles on delete cascade,
  user_high uuid not null references public.profiles on delete cascade,
  band text not null check (band in ('14-17', '18+')),
  primary key (user_low, user_high),
  check (user_low < user_high)
);
create index on public.friendships (user_high);

create table public.friend_requests (
  from_user uuid not null references public.profiles on delete cascade,
  to_user uuid not null references public.profiles on delete cascade,
  primary key (from_user, to_user),
  check (from_user <> to_user)
);
create index on public.friend_requests (to_user);

create table public.invites (
  code text primary key,
  owner uuid not null references public.profiles on delete cascade,
  expires_at timestamptz not null default now() + interval '7 days'
);
create index on public.invites (owner);

create table private.redeem_failures (
  user_id uuid not null references public.profiles on delete cascade,
  at timestamptz not null default now()
);
create index on private.redeem_failures (user_id, at);

create table public.blocks (
  blocker uuid not null default auth.uid() references public.profiles on delete cascade,
  blocked uuid not null references public.profiles on delete cascade,
  primary key (blocker, blocked),
  check (blocker <> blocked)
);
create index on public.blocks (blocked);

-- No foreign keys: a report must outlive a block, a deleted entry and a deleted account.
create table public.reports (
  id bigint generated always as identity primary key,
  reporter uuid not null default auth.uid(),
  target uuid not null,
  ioi_id uuid,
  reason text not null check (reason in ('harassment', 'fakeAge', 'spam', 'other')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index on public.reports (reporter);

create table public.reactions (
  owner uuid not null references public.profiles on delete cascade,
  day integer not null,
  from_user uuid not null default auth.uid() references public.profiles on delete cascade,
  kind text not null check (kind in ('clap', 'fire', 'respect', 'strong')),
  primary key (owner, day, from_user)
);
create index on public.reactions (from_user);

-- shortcut: a short list that catches the obvious; extend it from the reports queue.
create table private.blocked_words (word text primary key, anywhere boolean not null);
insert into private.blocked_words
  select unnest(array['fuck','shit','bitch','cunt','nigger','nigga','faggot','porn','pussy','whore','slut']), true
  union all
  select unnest(array['fag','cum','sex','rape','dick','cock','nude','nudes','nazi','kike','spic','chink','tit','tits','ass']), false;

-- Helpers -----------------------------------------------------------------------

-- null means under 14
create function private.age_band(born date) returns text
language sql stable set search_path = '' as $$
  select case
    when born > (current_date - interval '14 years')::date then null
    when born > (current_date - interval '18 years')::date then '14-17'
    else '18+'
  end
$$;

create function private.band_of(u uuid) returns text
language sql stable security definer set search_path = '' as $$
  select private.age_band(birth_date) from private.birthdates where user_id = u
$$;

create function private.blocked_pair(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.blocks
    where (blocker = a and blocked = b) or (blocker = b and blocked = a))
$$;

-- Serialises accept, redeem and block for one pair of users until commit.
create function private.lock_pair(a uuid, b uuid) returns void
language sql volatile set search_path = '' as $$
  select pg_advisory_xact_lock(hashtextextended(least(a, b)::text || greatest(a, b)::text, 0))
$$;

-- The one rule for who may see whom: myself, plus friends while both of us are still in
-- the age band the friendship was made in and neither has blocked the other.
-- Recomputed on every query, so a birthday ends a teen link without any job running.
create function private.readable_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  with me as (
    select user_id as id, private.age_band(birth_date) as band
    from private.birthdates where user_id = auth.uid()
  )
  select id from me
  union all
  select other.id from me
  join public.friendships f on me.id in (f.user_low, f.user_high) and f.band = me.band
  cross join lateral (select case when f.user_low = me.id then f.user_high else f.user_low end as id) other
  where private.band_of(other.id) = f.band and not private.blocked_pair(me.id, other.id)
$$;

-- A report hides the content from the reporter at once: one entry, or everything by a user.
create function private.reported_users() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select target from public.reports where reporter = auth.uid() and ioi_id is null
$$;

create function private.reported_iois() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select ioi_id from public.reports where reporter = auth.uid() and ioi_id is not null
$$;

-- Reports are kept for 12 months. Nothing calls this on a schedule yet.
create function private.purge_old_reports() returns bigint
language sql volatile set search_path = '' as $$
  with gone as (delete from public.reports where created_at < now() - interval '12 months' returning 1)
  select count(*) from gone
$$;

-- Triggers ----------------------------------------------------------------------

create function private.check_name() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  plain text := regexp_replace(translate(lower(new.name), '013457@$', 'oieastas'), '[^a-z ]', '', 'g');
begin
  if exists (select 1 from private.blocked_words w where
      case when w.anywhere then plain like '%' || w.word || '%'
           else w.word = any (string_to_array(plain, ' ')) end) then
    raise exception 'name_not_allowed';
  end if;
  return new;
end $$;
create trigger check_name before insert or update of name on public.profiles
  for each row execute function private.check_name();

-- An entry's times are written once. Resending an id that already exists is therefore
-- never refused or counted; only a new id is checked against the clock and the daily cap.
-- Not security definer: it only ever sees rows the caller could already read.
create function private.check_ioi() returns trigger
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
  if exists (select 1 from public.iois where id = new.id and owner = new.owner) then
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
create trigger check_ioi before insert or update on public.iois
  for each row execute function private.check_ioi();

-- After insert, so row level security has already accepted the block.
create function private.apply_block() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform private.lock_pair(new.blocker, new.blocked);
  delete from public.friendships
    where user_low = least(new.blocker, new.blocked) and user_high = greatest(new.blocker, new.blocked);
  delete from public.friend_requests
    where (from_user = new.blocker and to_user = new.blocked)
       or (from_user = new.blocked and to_user = new.blocker);
  return null;
end $$;
create trigger apply_block after insert on public.blocks
  for each row execute function private.apply_block();

create function private.check_report() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.profiles where id = new.reporter)
     or not exists (select 1 from public.profiles where id = new.target)
     or new.target = new.reporter then
    raise exception 'invalid_report';
  end if;
  return new;
end $$;
create trigger check_report before insert on public.reports
  for each row execute function private.check_report();

-- Functions the app calls ---------------------------------------------------------

-- os_band is the range from the phone's age API, when the user shares it. A birth date
-- that disagrees with it is refused, so typing a date can never move someone up or down.
create function public.create_profile(p_name text, p_birth_date date, p_os_band text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  band text := private.age_band(p_birth_date);
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if p_birth_date is null or p_birth_date < date '1900-01-01' or p_birth_date > current_date then
    raise exception 'invalid_birth_date';
  end if;
  if band is null or p_os_band = 'under14' then raise exception 'under_age'; end if;
  if p_os_band <> band then raise exception 'age_mismatch'; end if;
  -- the primary key makes a second call fail, so a birth date is written once
  insert into public.profiles (id, name) values (auth.uid(), btrim(p_name));
  insert into private.birthdates (user_id, birth_date) values (auth.uid(), p_birth_date);
end $$;

create function public.create_invite() returns text
language plpgsql security definer set search_path = '' as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; -- 32, so bytes map evenly
  bytes bytea := extensions.gen_random_bytes(10);
  new_code text := '';
begin
  if not exists (select 1 from public.profiles where id = auth.uid()) then
    raise exception 'no_profile';
  end if;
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

-- Sends a friend request; the inviter still has to accept. Every failure returns the same
-- false (never raises), so the failure count is committed and the reason stays private.
create function public.redeem_invite(p_code text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  inviter uuid;
begin
  if not exists (select 1 from public.profiles where id = me) then return false; end if;
  -- one attempt at a time per user, so parallel guesses cannot slip past the limit
  perform pg_advisory_xact_lock(hashtextextended(me::text, 2));
  delete from private.redeem_failures where user_id = me and at < now() - interval '1 hour';
  if (select count(*) from private.redeem_failures where user_id = me) >= 10 then return false; end if;

  -- row lock: two people redeeming one code cannot both succeed
  select owner into inviter from public.invites
    where code = upper(btrim(p_code)) and expires_at > now() for update;
  if inviter is not null and inviter <> me then
    perform private.lock_pair(me, inviter);
    if private.band_of(me) = private.band_of(inviter)
       and not private.blocked_pair(me, inviter)
       and inviter not in (select private.readable_ids()) then
      insert into public.friend_requests (from_user, to_user) values (me, inviter)
        on conflict do nothing;
      delete from public.invites where code = upper(btrim(p_code));
      return true;
    end if;
  end if;

  insert into private.redeem_failures (user_id) values (me);
  return false;
end $$;

-- Pending requests to me. Exposes the requester's name and nothing else.
create function public.requests() returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select p.id, p.name from public.friend_requests r
  join public.profiles p on p.id = r.from_user
  where r.to_user = auth.uid()
    and private.band_of(p.id) = private.band_of(auth.uid())
    and not private.blocked_pair(p.id, auth.uid())
    and p.id not in (select private.reported_users())
$$;

create function public.answer_request(p_from uuid, p_accept boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  my_band text;
begin
  if me is null or p_from is null then return false; end if;
  perform private.lock_pair(me, p_from);
  delete from public.friend_requests where from_user = p_from and to_user = me;
  if not found then return false; end if;
  if p_accept is not true then return true; end if;
  my_band := private.band_of(me);
  if my_band is distinct from private.band_of(p_from) or private.blocked_pair(me, p_from) then
    return false;
  end if;
  insert into public.friendships (user_low, user_high, band)
    values (least(me, p_from), greatest(me, p_from), my_band)
    on conflict (user_low, user_high) do update set band = excluded.band;
  return true;
end $$;

-- Totals for me and my friends, zeros included, for days from_day to to_day. Counts
-- unposted entries too, so it returns only counts and day numbers: no ids, no times.
create function public.stats(from_day integer, to_day integer)
returns table (user_id uuid, name text, iois integer, approaches integer, days integer[], approach_days integer[])
language sql stable security definer set search_path = '' as $$
  select p.id, p.name,
    count(i.id)::integer,
    (count(i.id) filter (where i.approached))::integer,
    coalesce(array_agg(distinct i.day) filter (where i.id is not null), '{}'),
    coalesce(array_agg(distinct i.day) filter (where i.approached), '{}')
  from public.profiles p
  left join public.iois i on i.owner = p.id and i.day between stats.from_day and stats.to_day
  where p.id in (select private.readable_ids())
    and p.id not in (select private.reported_users())
  group by p.id
$$;

-- Row level security --------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.iois enable row level security;
alter table public.friendships enable row level security;
alter table public.friend_requests enable row level security;
alter table public.invites enable row level security; -- no policy: functions only
alter table public.blocks enable row level security;
alter table public.reports enable row level security;
alter table public.reactions enable row level security;
alter table private.birthdates enable row level security;
alter table private.redeem_failures enable row level security;
alter table private.blocked_words enable row level security;

create policy read on public.profiles for select to authenticated
  using (id in (select private.readable_ids()));
create policy rename on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy read on public.iois for select to authenticated
  using (owner = auth.uid() or (
    posted
    and owner in (select private.readable_ids())
    and owner not in (select private.reported_users())
    and id not in (select private.reported_iois())));
create policy add on public.iois for insert to authenticated
  with check (owner = auth.uid());
create policy edit on public.iois for update to authenticated
  using (owner = auth.uid()) with check (owner = auth.uid());
create policy remove on public.iois for delete to authenticated
  using (owner = auth.uid());

create policy read on public.friendships for select to authenticated
  using ((user_low = auth.uid() and user_high in (select private.readable_ids()))
      or (user_high = auth.uid() and user_low in (select private.readable_ids())));
create policy remove on public.friendships for delete to authenticated
  using (auth.uid() in (user_low, user_high));

create policy read on public.friend_requests for select to authenticated
  using (auth.uid() in (from_user, to_user));

create policy read on public.blocks for select to authenticated
  using (blocker = auth.uid());
create policy add on public.blocks for insert to authenticated
  with check (blocker = auth.uid());
create policy remove on public.blocks for delete to authenticated
  using (blocker = auth.uid());

create policy add on public.reports for insert to authenticated
  with check (reporter = auth.uid());

create policy read on public.reactions for select to authenticated
  using (owner in (select private.readable_ids())
     and from_user in (select private.readable_ids())
     and owner not in (select private.reported_users())
     and from_user not in (select private.reported_users()));
create policy add on public.reactions for insert to authenticated
  with check (from_user = auth.uid() and owner in (select private.readable_ids()));
create policy edit on public.reactions for update to authenticated
  using (from_user = auth.uid())
  with check (from_user = auth.uid() and owner in (select private.readable_ids()));
create policy remove on public.reactions for delete to authenticated
  using (from_user = auth.uid());

-- Grants: take everything away, then give back exactly what the app needs. -----------
-- A later migration that adds a table or function must do the same; a test checks it.

revoke all on all tables in schema public, private from public, anon, authenticated, service_role;
revoke execute on all functions in schema public, private from public, anon, authenticated, service_role;

grant select, update (name) on public.profiles to authenticated;
grant select, insert, update, delete on public.iois to authenticated;
grant select, delete on public.friendships to authenticated;
grant select on public.friend_requests to authenticated;
grant select, delete, insert (blocked) on public.blocks to authenticated;
grant insert (target, ioi_id, reason) on public.reports to authenticated;
grant select, insert, update, delete on public.reactions to authenticated;

grant usage on schema private to authenticated;
grant execute on function
  private.readable_ids(), private.reported_users(), private.reported_iois(),
  public.create_profile(text, date, text), public.create_invite(), public.redeem_invite(text),
  public.requests(), public.answer_request(uuid, boolean), public.stats(integer, integer)
  to authenticated;

-- delete-account removes the profile; everything else cascades from it
grant select, delete on public.profiles to service_role;
