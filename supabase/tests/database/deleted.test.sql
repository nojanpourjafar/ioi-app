-- A deleted entry cannot be uploaded again, and only its id, owner and day are remembered.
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
-- what the app sends: an upsert
create function pg_temp.send(n int) returns void language sql as $$
  insert into public.iois (id, occurred_at, logged_at, utc_offset, posted)
  values (('50000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, 1700000000, 1700000000, 0, true)
  on conflict (id) do update set posted = excluded.posted
$$;

insert into public.profiles (id, name) values (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Ben');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), '2000-01-01');

select columns_are('private', 'deleted_iois', array['owner', 'id', 'day'], 'nothing else is kept');

select pg_temp.login('1');
select pg_temp.send(1);
select lives_ok($$ select pg_temp.send(1) $$, 'a resend');
delete from iois;
select throws_ok($$ select pg_temp.send(1) $$, 'PT422', 'deleted', 'not once it is deleted');
select is_empty($$ select * from iois $$, 'and nothing came back');
select lives_ok($$ select pg_temp.send(2) $$, 'other entries are unaffected');
select throws_ok($$ select * from private.deleted_iois $$, '42501', null, 'nobody can read what was deleted');

-- Another account's delete removes nothing, so it blocks nothing.
select pg_temp.login('2');
delete from iois;
select throws_ok($$ insert into iois (id, owner, occurred_at, logged_at, utc_offset)
  values ('50000000-0000-0000-0000-000000000001', pg_temp.u('1'), 1700000000, 1700000000, 0) $$,
  '42501', null, 'nor learns what I deleted, by sending it as mine');
select pg_temp.login('1');
select lives_ok($$ select pg_temp.send(2) $$, 'still mine to send');

reset role;
select is((select count(*)::int from private.deleted_iois where owner = pg_temp.u('1') and day = 19675), 1,
  'the day is the entry''s');
select is(private.purge_deleted_iois(), 1::bigint, 'forgotten after 12 months');
select is((select count(*)::int from cron.job
  where jobname = 'purge-deleted-entries' and active and command = 'select private.purge_deleted_iois()'), 1,
  'purged daily');

select pg_temp.login('1');
delete from iois;
reset role;
delete from auth.users where id = pg_temp.u('1');
select is_empty($$ select * from private.deleted_iois $$, 'deleting the account forgets them');
select lives_ok($$ delete from auth.users where id = pg_temp.u('2') $$, 'an account with nothing deleted');

select * from finish();
rollback;
