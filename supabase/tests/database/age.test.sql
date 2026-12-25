-- The phone's age range, reported after sign-up.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000d' || x)::uuid, 'd' || x || '@example.test'
from unnest(array['1','2','3']) x;

create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000d' || x)::uuid $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

-- 1 and 2 are adult friends with something posted; 3 is an adult who is not a friend yet
insert into public.profiles (id, name) values
  (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Ben'), (pg_temp.u('3'), 'Cam');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), '2000-01-01'), (pg_temp.u('3'), '2000-01-01');
insert into public.friendships (user_low, user_high, band) values (pg_temp.u('1'), pg_temp.u('2'), '18+');
insert into public.iois (id, owner, occurred_at, logged_at, utc_offset, posted)
values ('40000000-0000-0000-0000-000000000001', pg_temp.u('1'), 8640000, 8640000, 0, true);
create temp table codes (code text);
grant all on codes to authenticated;
select pg_temp.login('3'); insert into codes values (create_invite());

select pg_temp.login('1');
select ok(report_age_band('18+'), 'the phone agrees');
select ok(not report_age_band('14-17'), 'the phone says teen, the date says adult');
select is((select count(*)::int from profiles), 1, 'only myself');
select is((select count(*)::int from friendships), 0, 'the friendship is hidden');
select is((select count(*)::int from iois), 1, 'my own entries stay');
select ok(not redeem_invite((select code from codes)), 'no new connections');
select pg_temp.login('2');
select is((select count(*)::int from iois), 0, 'the friend loses me');
select is((select count(*)::int from stats(0, 100000)), 1, 'and my counts');

select pg_temp.login('1');
select ok(report_age_band('18+'), 'agreeing again');
select pg_temp.login('2');
select is((select count(*)::int from iois), 1, 'the friend is back');
select ok(not report_age_band('under14'), 'the phone says under 14');
select is((select count(*)::int from profiles), 1, 'connected with nobody');
select throws_ok($$ select report_age_band('13') $$, 'P0001', 'invalid_band', 'only the three ranges');

reset role;
set local role anon;
select throws_ok($$ select public.report_age_band('18+') $$, '42501', null, 'signed out');
reset role;

select * from finish();
rollback;
