-- How much one account can store.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000a' || x)::uuid, 'a' || x || '@example.test'
from unnest(array['1','2']) x;
create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000a' || x)::uuid $$;
-- Only the owner can rename, from the SQL editor.
create function pg_temp.rename(x text, new_name text) returns void language sql security definer as
  $$ update public.profiles set name = new_name where id = pg_temp.u(x) $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
-- entries `first` to `last`, ten to a day, all long ago
create function pg_temp.log(first int, last int) returns void language sql as $$
  insert into public.iois (id, occurred_at, logged_at, utc_offset)
  select ('40000000-0000-0000-0000-' || lpad(n::text, 12, '0'))::uuid, t, t, 0
  from generate_series(first, last) n,
    lateral (select (19000 + (n - 1) / 10) * 86400::bigint + 50000 + n % 10 as t) v
$$;

select pg_temp.login('1');
select create_profile('Ana', '2000-01-01');

-- New entries a day ----------------------------------------------------------------
select lives_ok($$ select pg_temp.log(1, 300) $$, '300 new entries');
select throws_ok($$ select pg_temp.log(301, 301) $$, 'PT429', 'too_many_new_entries', 'not a 301st');
select lives_ok($$ insert into iois (id, occurred_at, logged_at, utc_offset)
  select id, occurred_at, logged_at, utc_offset from iois where id = '40000000-0000-0000-0000-000000000001'
  on conflict (id) do update set approached = true $$, 'a resend is not counted');
delete from iois where id = '40000000-0000-0000-0000-000000000002';
select throws_ok($$ select pg_temp.log(301, 301) $$, 'PT429', 'too_many_new_entries', 'deleting gives nothing back');
reset role;
update private.new_entries set since = now() - interval '25 hours';
select pg_temp.login('1');
select lives_ok($$ select pg_temp.log(301, 301) $$, 'allowed again a day later');

-- Names ------------------------------------------------------------------------------
select throws_ok($$ select pg_temp.rename('1', 'Ana' || repeat(' ', 100000)) $$,
  '23514', null, 'spaces cannot pad a name');
select throws_ok($$ select pg_temp.rename('1', repeat('fuck ', 100000)) $$,
  '23514', null, 'a long name is refused before the word list reads it');

-- What the auth API stores -------------------------------------------------------------
reset role;
update auth.users set raw_user_meta_data = jsonb_build_object('x', repeat('x', 100000)) where id = pg_temp.u('2');
select is((select raw_user_meta_data from auth.users where id = pg_temp.u('2')), '{}'::jsonb, 'large user data is dropped');
update auth.users set raw_user_meta_data = '{"email_verified": true}' where id = pg_temp.u('2');
select is((select raw_user_meta_data from auth.users where id = pg_temp.u('2')),
  '{"email_verified": true}'::jsonb, 'small user data is kept');
insert into auth.identities (provider_id, user_id, provider, identity_data)
values ('a2', pg_temp.u('2'), 'email', jsonb_build_object('sub', 'a2', 'email', 'a2@example.test', 'x', repeat('x', 100000)));
select is((select identity_data from auth.identities where user_id = pg_temp.u('2')),
  '{"sub": "a2", "email": "a2@example.test"}'::jsonb, 'large identity data keeps only what sign-in needs');

select * from finish();
rollback;
