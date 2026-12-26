begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000f' || x)::uuid, 'f' || x || '@example.test'
from unnest(array['1','2','3','4']) x;

create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000f' || x)::uuid $$;
-- Only the owner can rename, from the SQL editor.
create function pg_temp.rename(x text, new_name text) returns void language sql security definer as
  $$ update public.profiles set name = new_name where id = pg_temp.u(x) $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;

-- Passwords are never stored -------------------------------------------------------
insert into auth.users (id, email, encrypted_password)
values (pg_temp.u('5'), 'f5@example.test', 'a-hash');
select is((select encrypted_password::text from auth.users where id = pg_temp.u('5')), '', 'no password on insert');
update auth.users set encrypted_password = 'another-hash' where id = pg_temp.u('5');
select is((select encrypted_password::text from auth.users where id = pg_temp.u('5')), '', 'no password on change');

-- Invisible names --------------------------------------------------------------------
select pg_temp.login('1');
select throws_ok(format('select public.create_profile(%L, ''2000-01-01'')', n), '23514', null,
  'refused name ' || to_json(n)::text)
from unnest(array[U&'\200B', U&'a\200Bb', U&'\202Eana', U&'\2066Ana', U&'\FEFFAna', U&'\200D\200D', U&'\3164', U&'\+0E0041']) n;

-- emoji joined with U+200D, Persian with U+200C, a variation selector, ordinary non-Latin
select lives_ok($$ select create_profile(U&'\+01F468\200D\+01F469\200D\+01F467', '2000-01-01') $$, 'joined emoji');
select pg_temp.login('2');
select lives_ok($$ select create_profile(U&'\0645\06CC\200C\0646', '2000-01-01') $$, 'joiner inside a word');
select pg_temp.login('3');
select lives_ok($$ select create_profile(U&'\2764\FE0F', '2000-01-01') $$, 'variation selector');
select lives_ok($$ select pg_temp.rename('3', 'José 李') $$, 'non-Latin and accented');
select throws_ok($$ select pg_temp.rename('3', U&'\200B') $$, '23514', null, 'refused on rename too');
select lives_ok($$ select pg_temp.rename('3', 'Cam') $$, 'rename');
select pg_temp.login('2');
select pg_temp.rename('2', 'Ben');
select pg_temp.login('1');
select pg_temp.rename('1', 'Ana');

-- Blocked names: only what the blocker could already see, frozen ---------------------
-- 2 asks to be 1's friend; 3 has no link to anyone
reset role;
create temp table codes (code text);
grant all on codes to authenticated;
select pg_temp.login('1');
insert into codes values (create_invite());
select pg_temp.login('2');
select ok(redeem_invite((select code from codes)), 'request sent');
select pg_temp.login('1');
insert into blocks (blocked) values (pg_temp.u('2')), (pg_temp.u('3'));
select results_eq($$ select id, name from blocked_profiles() order by id $$,
  $$ values (pg_temp.u('2'), 'Ben'), (pg_temp.u('3'), 'Someone') $$, 'a requester is named, a stranger is not');
select throws_ok($$ insert into blocks (blocked, name) values (pg_temp.u('4'), 'x') $$, '42501', null, 'the name cannot be forged');
select pg_temp.login('2');
select pg_temp.rename('2', 'Rude words');
select pg_temp.login('1');
select is((select name from blocked_profiles() where id = pg_temp.u('2')), 'Ben', 'a rename does not reach the blocker');

-- Reports keep the name and are limited ----------------------------------------------
select lives_ok($$ insert into reports (target, reason) values (pg_temp.u('3'), 'spam') $$, 'report');
select throws_ok($$ insert into reports (target, reason, target_name) values (pg_temp.u('3'), 'spam', 'x') $$,
  '42501', null, 'the reported name cannot be forged');
insert into reports (target, reason) select pg_temp.u('3'), 'spam' from generate_series(2, 50);
select throws_ok($$ insert into reports (target, reason) values (pg_temp.u('3'), 'spam') $$,
  'P0001', 'too_many_reports', 'the 51st report of a day is refused');
select pg_temp.login('3');
select lives_ok($$ insert into reports (target, reason) values (pg_temp.u('1'), 'spam') $$, 'the limit is per reporter');
select pg_temp.rename('3', 'Gone');
reset role;
delete from auth.users where id = pg_temp.u('3');
select is((select count(*)::int from reports where target = pg_temp.u('3') and target_name = 'Cam'), 50,
  'the name at report time survives rename and deletion');
update reports set created_at = now() - interval '25 hours' where reporter = pg_temp.u('1');
select pg_temp.login('1');
select lives_ok($$ insert into reports (target, reason) values (pg_temp.u('2'), 'spam') $$, 'allowed again a day later');
reset role;

-- Speed -------------------------------------------------------------------------------
select has_index('public', 'iois', 'iois_day_idx', 'the feed has an index');
select has_index('public', 'reactions', 'reactions_day_idx', 'reactions have an index');
select is_empty($$
  select tablename, policyname from pg_policies
  where schemaname = 'public'
    and replace(coalesce(qual, '') || coalesce(with_check, ''), 'SELECT auth.uid()', '') like '%auth.uid()%'
$$, 'no policy calls auth.uid() once per row');

select * from finish();
rollback;
