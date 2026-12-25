-- The weekly card: who may tick, who may see a tick, and when it is removed.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000d' || x)::uuid, 'd' || x || '@example.test'
from unnest(array['1','2','3','4','5']) x;

create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000d' || x)::uuid $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
-- the Monday of the week it is at UTC-4, which is always open
create function pg_temp.week() returns int language sql stable as
  $$ select (((extract(epoch from now())::bigint - 14400) / 86400 + 3) / 7 * 7 - 3)::int $$;
-- user x ticks, on the friendship of a and b
create function pg_temp.tick(a text, b text, w int default pg_temp.week()) returns void language sql as $$
  insert into public.card_ticks (user_low, user_high, week, card) values (pg_temp.u(a), pg_temp.u(b), w, 3)
$$;

-- 1 is friends with 2 and 3. 4 is a stranger. 5 is 16 with a friendship made as adults.
insert into public.profiles (id, name) values
  (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Ben'), (pg_temp.u('3'), 'Cam'),
  (pg_temp.u('4'), 'Dee'), (pg_temp.u('5'), 'Eve');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), '2000-01-01'), (pg_temp.u('3'), '2000-01-01'),
  (pg_temp.u('4'), '2000-01-01'), (pg_temp.u('5'), (current_date - interval '16 years')::date);
insert into public.friendships (user_low, user_high, band) values
  (pg_temp.u('1'), pg_temp.u('2'), '18+'), (pg_temp.u('1'), pg_temp.u('3'), '18+'),
  (pg_temp.u('1'), pg_temp.u('5'), '18+');

-- Which weeks are open ------------------------------------------------------------
-- Day 20808 is Monday 2026-12-21. UTC+14 reaches its 04:00 at 14:00 the day before.
select ok(private.card_week_open(20808, 20808 * 86400::bigint - 36600), 'opens with the first time zone');
select ok(not private.card_week_open(20808, 20808 * 86400::bigint - 36601), 'not a second earlier');
-- UTC-12 reaches the next Monday's 04:00 at 16:00 UTC.
select ok(private.card_week_open(20808, 20815 * 86400::bigint + 58199), 'open until the last time zone leaves it');
select ok(not private.card_week_open(20808, 20815 * 86400::bigint + 58200), 'then closed');
select ok(not private.card_week_open(20809, 20810 * 86400::bigint), 'a week starts on Monday');

-- Ticking -------------------------------------------------------------------------
select pg_temp.login('1');
select lives_ok($$ select pg_temp.tick('1', '2') $$, 'my own tick');
select throws_ok($$ select pg_temp.tick('1', '2', pg_temp.week() - 14) $$, '42501', null, 'not a week gone by');
select throws_ok($$ select pg_temp.tick('1', '2', pg_temp.week() + 14) $$, '42501', null, 'not a week to come');
select throws_ok($$ select pg_temp.tick('1', '2', pg_temp.week() + 1) $$, '42501', null, 'not another day');
select throws_ok($$ insert into card_ticks (user_low, user_high, week, from_user, card)
  values (pg_temp.u('1'), pg_temp.u('2'), pg_temp.week(), pg_temp.u('2'), 3) $$,
  '42501', null, 'nobody ticks for someone else');
select throws_ok($$ select pg_temp.tick('1', '4') $$, '42501', null, 'not with a stranger');
select throws_ok($$ select pg_temp.tick('2', '3') $$, '23514', null, 'not on two friends'' pair');
select throws_ok($$ select pg_temp.tick('1', '5') $$, '42501', null, 'not across age groups');
select throws_ok($$ update card_ticks set week = week - 7 $$, '42501', null, 'a tick cannot be moved');
select lives_ok($$ insert into card_ticks (user_low, user_high, week, card)
  values (pg_temp.u('1'), pg_temp.u('2'), pg_temp.week(), 3) on conflict do nothing $$, 'a resend is harmless');

-- Seeing --------------------------------------------------------------------------
select pg_temp.login('2');
select is_empty($$ select * from card_ticks $$, 'one tick is not shown to the other');
select pg_temp.login('3');
select is_empty($$ select * from card_ticks $$, 'another friend sees nothing');
select lives_ok($$ select pg_temp.tick('1', '3') $$, 'the other friendship has its own');
select is((select count(*)::int from card_ticks), 1, 'and still not the first pair''s');
select pg_temp.login('4');
select is_empty($$ select * from card_ticks $$, 'a stranger sees nothing');
select pg_temp.login('2');
select lives_ok($$ select pg_temp.tick('1', '2') $$, 'the other one ticks');
select is((select count(*)::int from card_ticks), 2, 'both done: both see both');
delete from card_ticks where from_user = pg_temp.u('1');
select is((select count(*)::int from card_ticks), 2, 'nobody unticks for someone else');
delete from card_ticks where from_user = pg_temp.u('2');
select is_empty($$ select * from card_ticks $$, 'unticked');
select lives_ok($$ select pg_temp.tick('1', '2') $$, 'ticked again');
select pg_temp.login('1');
select is((select count(*)::int from card_ticks where user_high = pg_temp.u('2')), 2, 'the first sees both too');

-- A report of the person hides the pair from the reporter.
select pg_temp.tick('1', '3');
select is((select count(*)::int from card_ticks where user_high = pg_temp.u('3')), 2, 'done with the other friend');
insert into reports (target, reason) values (pg_temp.u('3'), 'spam');
select is_empty($$ select * from card_ticks where user_high = pg_temp.u('3') $$, 'reported: hidden');

-- Removal -------------------------------------------------------------------------
insert into blocks (blocked) values (pg_temp.u('2'));
select pg_temp.login('2');
select is_empty($$ select * from card_ticks $$, 'blocked: nothing to read');
select throws_ok($$ select pg_temp.tick('1', '2') $$, '42501', null, 'blocked: nothing to write');
reset role;
select is_empty($$ select * from card_ticks where user_high = pg_temp.u('2') $$, 'a block removes both ticks');
select pg_temp.login('1');
select throws_ok($$ select pg_temp.tick('1', '2') $$, '42501', null, 'and none can be added after');
delete from friendships where user_high = pg_temp.u('3');
select throws_ok($$ select pg_temp.tick('1', '3') $$, '42501', null, 'unfriended: I cannot write');
select pg_temp.login('3');
select is_empty($$ select * from card_ticks $$, 'unfriended: they cannot read');
select throws_ok($$ select pg_temp.tick('1', '3') $$, '42501', null, 'unfriended: they cannot write');
reset role;
select is_empty($$ select * from card_ticks where user_high = pg_temp.u('3') $$, 'an ended friendship removes them');
insert into friendships (user_low, user_high, band) values (pg_temp.u('1'), pg_temp.u('4'), '18+');
select pg_temp.login('4');
select pg_temp.tick('1', '4');
reset role;

-- A pair with both ticks stored is closed to both sides once one age is disputed, or once
-- they are in different age groups. Unfiltered deletes check the delete policy on its own.
create function pg_temp.closed(why text) returns setof text language plpgsql as $$
declare
  who text;
begin
  foreach who in array array['1', '4'] loop
    perform pg_temp.login(who);
    return next is_empty('select * from public.card_ticks', why || ': ' || who || ' cannot read');
    return next throws_ok('select pg_temp.tick(''1'', ''4'')', '42501', null, why || ': ' || who || ' cannot tick');
    delete from public.card_ticks;
    perform set_config('role', 'none', true);
    return next is((select count(*)::int from public.card_ticks), 2, why || ': ' || who || ' cannot untick');
  end loop;
end $$;

select pg_temp.login('1');
select pg_temp.tick('1', '4');
reset role;
update private.birthdates set age_disputed = true where user_id = pg_temp.u('4');
select * from pg_temp.closed('disputed');
update private.birthdates set age_disputed = false, birth_date = (current_date - interval '16 years')::date
  where user_id = pg_temp.u('4');
select * from pg_temp.closed('another age group');
delete from auth.users where id = pg_temp.u('4');
select is_empty($$ select * from card_ticks $$, 'deleting an account removes them');

select * from finish();
rollback;
