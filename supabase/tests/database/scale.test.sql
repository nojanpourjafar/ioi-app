-- With 10,000 people of 50 friends each, a screen must read the caller's and their friends'
-- rows, not everyone's. Rows read are counted, not timed, so a slow machine cannot fail this.
-- Smaller than three full years for everybody, to stay fast: everyone has 60 days, and the
-- caller and their friends have three years.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
set local max_parallel_workers_per_gather = 0; -- workers would not be counted
select * from no_plan();

create function pg_temp.u(n int) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0001-' || lpad(n::text, 12, '0'))::uuid $$;
create function pg_temp.today() returns int language sql stable as
  $$ select ((extract(epoch from now())::bigint - 14400) / 86400)::int $$;

insert into auth.users (id, email)
select pg_temp.u(n), 'scale' || n || '@example.test' from generate_series(0, 9999) n;
insert into public.profiles (id, name) select pg_temp.u(n), 'Person' from generate_series(0, 9999) n;
insert into private.birthdates (user_id, birth_date)
select pg_temp.u(n), '2000-01-01' from generate_series(0, 9999) n;
-- a ring: each is friends with the 25 before and the 25 after
insert into public.friendships (user_low, user_high, band)
select least(pg_temp.u(n), pg_temp.u((n + k) % 10000)), greatest(pg_temp.u(n), pg_temp.u((n + k) % 10000)), '18+'
from generate_series(0, 9999) n, generate_series(1, 25) k;

-- the triggers check one entry at a time; this is history, inserted as it would be stored
alter table public.iois disable trigger user;
insert into public.iois (id, owner, occurred_at, logged_at, utc_offset, posted)
select gen_random_uuid(), pg_temp.u(n), t, t, 0, true
from generate_series(0, 9999) n, generate_series(0, 59) d,
  lateral (select (pg_temp.today() - d) * 86400::bigint + 50000 as t) v;
-- person 0 and friends: the rest of three years
insert into public.iois (id, owner, occurred_at, logged_at, utc_offset, posted)
select gen_random_uuid(), pg_temp.u((10000 + f) % 10000), t, t, 0, true
from generate_series(-25, 25) f, generate_series(60, 1094) d,
  lateral (select (pg_temp.today() - d) * 86400::bigint + 50000 as t) v;
insert into public.reactions (owner, day, from_user, kind)
select pg_temp.u(n), pg_temp.today() - d, pg_temp.u((n + k) % 10000), 'fire'
from generate_series(0, 9999) n, generate_series(0, 13) d, generate_series(1, 2) k;

analyze public.profiles, private.birthdates, public.friendships, public.iois, public.reactions;

-- for the size estimates in the README
select diag('bytes per row, indexes included: entry ' || pg_total_relation_size('public.iois') / (select count(*) from public.iois)
  || ', friendship ' || pg_total_relation_size('public.friendships') / (select count(*) from public.friendships)
  || ', reaction ' || pg_total_relation_size('public.reactions') / (select count(*) from public.reactions));

create function pg_temp.fetched(tbl regclass) returns bigint language sql as $$
  select coalesce(seq_tup_read, 0) + coalesce(idx_tup_fetch, 0) from pg_stat_xact_all_tables where relid = tbl
$$;
-- runs `query` and checks how many rows of `tbl` it read, also inside functions
create function pg_temp.reads_under(tbl regclass, query text, most bigint, what text) returns text
language plpgsql as $$
declare
  was bigint := pg_temp.fetched(tbl);
  got bigint;
begin
  execute query;
  got := pg_temp.fetched(tbl) - was;
  return ok(got > 0 and got < most, what || ': ' || got || ' rows of ' || tbl::text || ', limit ' || most);
end $$;

select set_config('request.jwt.claims',
  json_build_object('sub', pg_temp.u(0), 'role', 'authenticated')::text, true);
select set_config('role', 'authenticated', true);

-- The app's requests, in the form SupabaseBackend sends them.
select pg_temp.reads_under('public.profiles',
  format('select id, name from public.profiles where id <> %L', pg_temp.u(0)), 500, 'friends');
select pg_temp.reads_under('public.iois',
  format('select * from public.iois where owner <> %L and posted and day >= %s order by occurred_at, id limit 1000',
         pg_temp.u(0), pg_temp.today() - 13), 3000, 'feed');
select pg_temp.reads_under('public.iois',
  format('select * from public.iois where owner = %L and day >= 0 order by occurred_at, id limit 1000',
         pg_temp.u(0)), 3000, 'my own entries');
select pg_temp.reads_under('public.reactions',
  format('select owner, day, from_user, kind from public.reactions where day >= %s order by day, owner, from_user limit 1000',
         pg_temp.today() - 13), 6000, 'reactions');
select pg_temp.reads_under('public.iois',
  format('select * from public.stats(%s, %s)', pg_temp.today() - 6, pg_temp.today()), 3000, 'this week');
select pg_temp.reads_under('public.iois',
  format('select * from public.stats(0, %s)', pg_temp.today() + 1), 90000, 'all time, 56,000 of them ours');
select pg_temp.reads_under('public.friendships',
  format('select * from public.stats(%s, %s)', pg_temp.today(), pg_temp.today()), 2000, 'who my friends are');

select is((select count(*)::int from public.stats(0, pg_temp.today())), 51, 'me and 50 friends');

select * from finish();
rollback;
