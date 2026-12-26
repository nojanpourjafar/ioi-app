-- A ban cuts the account off at once, while its token still works.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000a' || x)::uuid, 'ban' || x || '@example.test'
from unnest(array['7','8','9']) x;

create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000a' || x)::uuid $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

-- 7 and 8 are adult friends who both posted; 9 is an adult with a code out
insert into public.profiles (id, name) values
  (pg_temp.u('7'), 'Ana'), (pg_temp.u('8'), 'Ben'), (pg_temp.u('9'), 'Cam');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('7'), '2000-01-01'), (pg_temp.u('8'), '2000-01-01'), (pg_temp.u('9'), '2000-01-01');
insert into public.friendships (user_low, user_high, band) values (pg_temp.u('7'), pg_temp.u('8'), '18+');
insert into public.iois (id, owner, occurred_at, logged_at, utc_offset, posted) values
  ('60000000-0000-0000-0000-000000000007', pg_temp.u('7'), 8640000, 8640000, 0, true),
  ('60000000-0000-0000-0000-000000000008', pg_temp.u('8'), 8640000, 8640000, 0, true);
create temp table codes (code text);
grant all on codes to authenticated;
select pg_temp.login('9'); insert into codes values (create_invite());

reset role;
update auth.users set banned_until = now() + interval '100 years' where id = pg_temp.u('7');

select pg_temp.login('7');
select is((select count(*)::int from profiles), 1, 'banned: only their own profile');
select is((select count(*)::int from iois where owner = pg_temp.u('8')), 0, 'banned: no friend''s entries');
select throws_ok($$ insert into reactions (owner, day, kind) select pg_temp.u('8'), day, 'fire' from iois limit 1 $$,
  '42501', null, 'banned: no reaction');
select ok(not redeem_invite((select code from codes)), 'banned: no new connections');
select pg_temp.login('8');
select is((select count(*)::int from profiles), 1, 'friend: the banned one is gone');
select is((select count(*)::int from iois where owner = pg_temp.u('7')), 0, 'friend: and their entries');
select is((select count(*)::int from stats(0, 100000)), 1, 'friend: and their counts');

reset role;
update auth.users set banned_until = null where id = pg_temp.u('7');
select pg_temp.login('8');
select is((select count(*)::int from iois where owner = pg_temp.u('7')), 1, 'lifting the ban restores the friendship');

select * from finish();
rollback;
