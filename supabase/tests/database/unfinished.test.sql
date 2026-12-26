-- An email with no profile is deleted 30 days after the last sign-in, and nothing else is.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(4);

create function pg_temp.u(x int) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000b' || x)::uuid $$;
-- 1 never finished, 2 finished, 3 is banned, 4 came back last week, 5 is the review login, 6 is new
insert into auth.users (id, email, created_at, last_sign_in_at, banned_until)
select pg_temp.u(x), 'late' || x || '@example.test',
  now() - case x when 6 then interval '1 day' else interval '31 days' end,
  case x when 4 then now() - interval '7 days' end,
  case x when 3 then now() + interval '100 years' end
from generate_series(1, 6) x;
insert into public.profiles (id, name) values (pg_temp.u(2), 'Ana');
insert into private.review_account (user_id) values (pg_temp.u(5));

select ok(private.purge_unfinished_signups() >= 1, 'the purge finds one');
select results_eq(
  $$ select x from generate_series(1, 6) x where not exists (select 1 from auth.users where id = pg_temp.u(x)) $$,
  array[1], 'only the unfinished sign-up is deleted');
select is(
  (select count(*)::int from cron.job
   where jobname = 'purge-unfinished-signups' and active and schedule = '57 3 * * *'
     and command = 'select private.purge_unfinished_signups()' and database = current_database()),
  1, 'it runs daily');
set local role authenticated;
select throws_ok('select private.purge_unfinished_signups()', '42501', null, 'users cannot run it');
reset role;

select * from finish();
rollback;
