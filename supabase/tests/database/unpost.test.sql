-- A posted day can be taken back: the entry stays, friends stop getting it.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000e' || x)::uuid, 'e' || x || '@example.test'
from unnest(array['1','2']) x;
create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000e' || x)::uuid $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
-- what the app sends, posted or taken back
create function pg_temp.send(p boolean) returns void language sql as $$
  insert into public.iois (id, owner, occurred_at, logged_at, utc_offset, approached, posted)
  values ('00000000-0000-0000-0000-00000000ee01', pg_temp.u('1'), 8640000, 8640000, 0, false, p)
  on conflict (id) do update set approached = excluded.approached, posted = excluded.posted
$$;

insert into public.profiles (id, name) values (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Ben');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), '2000-01-01');
insert into public.friendships (user_low, user_high, band) values (pg_temp.u('1'), pg_temp.u('2'), '18+');

select pg_temp.login('1');
select pg_temp.send(true);
select pg_temp.login('2');
insert into public.reactions (owner, day, from_user, kind)
  select owner, day, pg_temp.u('2'), 'fire' from public.iois;
select is((select count(*) from public.iois)::int, 1, 'a friend gets a posted entry');

-- only the owner can take it back
update public.iois set posted = false;
select is((select count(*) from public.iois)::int, 1, 'a friend cannot unpost it');

select pg_temp.login('1');
select lives_ok($$ select pg_temp.send(false) $$, 'the owner can unpost');
select is((select count(*) from public.iois)::int, 1, 'and keeps the entry');
select pg_temp.login('2');
select is((select count(*) from public.iois)::int, 0, 'the friend no longer gets it');
select throws_ok($$ update public.reactions set kind = 'clap' $$, '42501', null,
  'nor can change a reaction on that day');
select lives_ok($$ insert into public.reports (target, ioi_id, reason)
  values (pg_temp.u('1'), '00000000-0000-0000-0000-00000000ee01', 'spam') $$,
  'a friend can still report it from an old screen');
reset role;
select is((select count(*) from public.iois i join public.reports r on r.ioi_id = i.id)::int, 1,
  'whoever handles the report still has the entry');

select * from finish();
rollback;
