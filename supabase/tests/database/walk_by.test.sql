-- Walk-by: each person learns their own age group and nobody else's.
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

-- 1 is an adult, 2 is a teen, 3 has no profile
insert into public.profiles (id, name) values (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Cam');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), (current_date - interval '16 years')::date);

select pg_temp.login('1');
select is(my_band(), '18+', 'an adult');
select ok(not report_age_band('14-17'), 'the phone says otherwise');
select is(my_band(), null, 'no group while they disagree');
select ok(report_age_band('18+'), 'and back');
select is(my_band(), '18+', 'an adult again');
select pg_temp.login('2');
select is(my_band(), '14-17', 'a teen');
select pg_temp.login('3');
select is(my_band(), null, 'no profile, no group');
reset role;
set local role anon;
select throws_ok($$ select public.my_band() $$, '42501', null, 'not without signing in');

select * from finish();
rollback;
