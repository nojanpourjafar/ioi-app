begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000e' || x)::uuid, 'e' || x || '@example.test'
from unnest(array['1','2']) x;
create function pg_temp.hash(x text) returns text language sql as
  $$ select encrypted_password::text from auth.users where email = 'e' || x || '@example.test' $$;

select throws_ok($$ select private.set_review_login('e1@example.test', '123456') $$,
  'P0001', 'password must be 20 to 64 digits', 'a short password is refused');
select throws_ok($$ select private.set_review_login('e1@example.test', 'abcdefghijklmnopqrstuvwxyz') $$,
  'P0001', 'password must be 20 to 64 digits', 'letters cannot be typed on the number pad');
select throws_ok($$ select private.set_review_login('nobody@example.test', repeat('7', 24)) $$,
  'P0001', 'no user with that email', 'unknown address');

select lives_ok($$ select private.set_review_login(' E1@example.test ', repeat('7', 24)) $$, 'set');
select is(pg_temp.hash('1'), crypt(repeat('7', 24), pg_temp.hash('1')), 'the review account keeps its password');
update auth.users set encrypted_password = 'a-hash' where email = 'e2@example.test';
select is(pg_temp.hash('2'), '', 'every other account is still blanked');

select lives_ok($$ select private.set_review_login('e2@example.test', repeat('8', 24)) $$, 'move');
select is(pg_temp.hash('1'), '', 'the previous account loses its password');
select isnt(pg_temp.hash('2'), '', 'the new one has it');

select set_config('role', 'authenticated', true);
select throws_ok($$ select private.set_review_login('e1@example.test', repeat('9', 24)) $$, '42501', null,
  'a signed-in user cannot name an account');
select throws_ok($$ select * from private.review_account $$, '42501', null, 'nor read which it is');
reset role;

delete from auth.users where email = 'e2@example.test';
select is((select count(*)::int from private.review_account), 0, 'deleting the account ends it');

select * from finish();
rollback;
