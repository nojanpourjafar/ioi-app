-- Reports about the wrong entry, reactions to days not shared, and closed accounts.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000c' || x)::uuid, 'c' || x || '@example.test'
from unnest(array['1','2','3','4']) x;

create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000c' || x)::uuid $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

-- 1 and 2 are friends, 3 is someone else
insert into public.profiles (id, name) values
  (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Ben'), (pg_temp.u('3'), 'Cam');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), '2000-01-01'), (pg_temp.u('3'), '2000-01-01');
insert into public.friendships (user_low, user_high, band) values (pg_temp.u('1'), pg_temp.u('2'), '18+');
-- day 100 is posted, day 101 is not
insert into public.iois (id, owner, occurred_at, logged_at, utc_offset, posted)
select ('30000000-0000-0000-0000-00000000000' || n)::uuid, pg_temp.u(o), d * 86400 + 50000, d * 86400 + 50000, 0, p
from (values (1, '1', 100, true), (2, '1', 101, false), (3, '3', 100, true)) v(n, o, d, p);

-- Reactions -----------------------------------------------------------------------
select pg_temp.login('2');
select lives_ok($$ insert into reactions (owner, day, kind) values (pg_temp.u('1'), 100, 'fire') $$, 'a posted day');
select throws_ok($$ insert into reactions (owner, day, kind) values (pg_temp.u('1'), 101, 'fire') $$,
  '42501', null, 'a day that was logged but not posted');
select throws_ok($$ insert into reactions (owner, day, kind) values (pg_temp.u('1'), 7, 'fire') $$,
  '42501', null, 'a day with nothing on it');
reset role;
update iois set posted = false where owner = pg_temp.u('1');
select pg_temp.login('2');
select throws_ok($$ update reactions set kind = 'clap' where day = 100 $$, '42501', null, 'no change once taken back');
delete from reactions where day = 100;
select is((select count(*)::int from reactions), 0, 'but it can still be removed');

-- Reports -------------------------------------------------------------------------
select throws_ok($$ insert into reports (target, ioi_id, reason)
  values (pg_temp.u('1'), '30000000-0000-0000-0000-000000000003', 'harassment') $$,
  'P0001', 'invalid_report', 'another person''s entry cannot be pinned on the target');
select lives_ok($$ insert into reports (target, ioi_id, reason)
  values (pg_temp.u('1'), '30000000-0000-0000-0000-000000000001', 'harassment') $$, 'their own entry');
select lives_ok($$ insert into reports (target, ioi_id, reason)
  values (pg_temp.u('1'), gen_random_uuid(), 'spam') $$, 'an entry already deleted');

-- Closed accounts ------------------------------------------------------------------
reset role;
update auth.users set banned_until = now() + interval '1 year' where id = pg_temp.u('4');
select pg_temp.login('4');
select throws_ok($$ select create_profile('Dee', '2000-01-01') $$, 'P0001', 'account_closed',
  'a banned account cannot make a new profile');
reset role;
update auth.users set banned_until = now() - interval '1 second' where id = pg_temp.u('4');
select pg_temp.login('4');
select lives_ok($$ select create_profile('Dee', '2000-01-01') $$, 'an ended ban does not count');

select * from finish();
rollback;
