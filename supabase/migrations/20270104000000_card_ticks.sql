-- The weekly card two friends share. The app derives the card from the week and the pair, so the
-- only thing stored is who ticked which week and card with whom.
-- Ending the friendship removes the row, which covers removing, blocking and deleting an account.

create table public.card_ticks (
  user_low uuid not null,
  user_high uuid not null,
  week integer not null, -- day number of the Monday
  from_user uuid not null default auth.uid(),
  card smallint not null check (card between 0 and 999),
  primary key (user_low, user_high, week, from_user),
  foreign key (user_low, user_high) references public.friendships on delete cascade,
  check (from_user in (user_low, user_high))
);
alter table public.card_ticks enable row level security;
create index on public.card_ticks (user_high);

-- Weeks start on Monday and days at 04:00 local time, as for entries. A week can be ticked while
-- it is that week somewhere on Earth (UTC-12 to UTC+14), with 10 minutes of clock skew.
create function private.card_week_open(p_week integer, p_now bigint) returns boolean
language sql immutable set search_path = '' as $$
  select p_week in (
    (((p_now - 58200) / 86400 + 3) / 7 * 7 - 3)::integer,  -- -12 h, -4 h, -10 min
    (((p_now + 36600) / 86400 + 3) / 7 * 7 - 3)::integer)  -- +14 h, -4 h, +10 min
$$;

-- Security definer: the read policy cannot query its own table.
create function private.ticked_card(p_low uuid, p_high uuid, p_week integer) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.card_ticks
    where user_low = p_low and user_high = p_high and week = p_week and from_user = auth.uid())
$$;

-- Both people must be readable, so a disputed age, another age group, a block or an ended
-- friendship closes the pair to both. `= any (array(...))` can use an index.
-- The friend's tick shows only once I have ticked too, so one tick alone never reads as the
-- other person not having done it.
create policy read on public.card_ticks for select to authenticated
  using ((select auth.uid()) in (user_low, user_high)
     and user_low = any (array(select private.readable_ids()))
     and user_high = any (array(select private.readable_ids()))
     and user_low not in (select private.reported_users())
     and user_high not in (select private.reported_users())
     and (from_user = (select auth.uid()) or private.ticked_card(user_low, user_high, week)));
create policy add on public.card_ticks for insert to authenticated
  with check (from_user = (select auth.uid())
     and user_low = any (array(select private.readable_ids()))
     and user_high = any (array(select private.readable_ids()))
     and user_low not in (select private.reported_users())
     and user_high not in (select private.reported_users())
     and private.card_week_open(week, extract(epoch from now())::bigint));
create policy remove on public.card_ticks for delete to authenticated
  using (from_user = (select auth.uid())
     and user_low = any (array(select private.readable_ids()))
     and user_high = any (array(select private.readable_ids())));

revoke all on public.card_ticks from public, anon, authenticated, service_role;
revoke execute on function private.card_week_open(integer, bigint), private.ticked_card(uuid, uuid, integer)
  from public, anon, authenticated, service_role;
grant select, delete, insert (user_low, user_high, week, card) on public.card_ticks to authenticated;
grant execute on function private.card_week_open(integer, bigint), private.ticked_card(uuid, uuid, integer)
  to authenticated;
