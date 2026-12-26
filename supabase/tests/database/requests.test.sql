-- Two people who have asked each other: one answer settles both requests.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000b' || x)::uuid, 'b' || x || '@example.test'
from unnest(array['1','2','3','4']) x;
create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000b' || x)::uuid $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
-- `joiner` redeems a code from `inviter`, which leaves a request
create function pg_temp.ask(joiner text, inviter text) returns boolean language plpgsql as $$
declare c text;
begin
  perform pg_temp.login(inviter); c := public.create_invite();
  perform pg_temp.login(joiner);
  return public.redeem_invite(c);
end $$;

insert into public.profiles (id, name) values
  (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Ben'), (pg_temp.u('3'), 'Cam'), (pg_temp.u('4'), 'Dee');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), '2000-01-01'),
  (pg_temp.u('3'), '2000-01-01'), (pg_temp.u('4'), '2000-01-01');

-- Accepting ------------------------------------------------------------------------
select ok(pg_temp.ask('2', '1') and pg_temp.ask('1', '2'), 'both ask');
select pg_temp.login('1');
select ok(answer_request(pg_temp.u('2'), true), 'one accepts');
select is_empty($$ select * from friend_requests $$, 'neither request stays');
select pg_temp.login('2');
select ok(answer_request(pg_temp.u('1'), true), 'the other accepting too is no error');
select ok(not answer_request(pg_temp.u('3'), true), 'a stranger who never asked');
select ok(not answer_request(pg_temp.u('2'), true), 'nor myself');

-- Removed means removed
select pg_temp.login('1');
delete from friendships where user_low = pg_temp.u('1');
select pg_temp.login('2');
select is_empty($$ select * from requests() $$, 'the removed one has no request to accept');
select ok(not answer_request(pg_temp.u('1'), true), 'and cannot make themselves a friend again');
reset role;
select is_empty($$ select * from friendships $$, 'still not friends');

-- Declining ------------------------------------------------------------------------
select ok(pg_temp.ask('4', '3') and pg_temp.ask('3', '4'), 'both ask');
select pg_temp.login('3');
select ok(answer_request(pg_temp.u('4'), false), 'one declines');
select ok(answer_request(pg_temp.u('4'), false), 'declining again is no error');
select pg_temp.login('4');
select ok(not answer_request(pg_temp.u('3'), true), 'the declined one cannot accept');
reset role;
select is_empty($$ select * from friendships $$, 'no friendship');
select is_empty($$ select * from friend_requests $$, 'no request left');

-- A lost answer to a redeemed code --------------------------------------------------
create temp table used (code text);
grant all on used to authenticated;
select pg_temp.login('1');
insert into used select create_invite();
select pg_temp.login('2');
select ok(redeem_invite((select code from used)), 'request sent');
select is_empty($$ select * from friend_requests $$, 'the sender cannot watch it');
select pg_temp.login('1');
select ok(answer_request(pg_temp.u('2'), false), 'declined');
select pg_temp.login('2');
select ok(redeem_invite((select code from used)), 'the repeat is still a yes');
select pg_temp.login('3');
select ok(not redeem_invite((select code from used)), 'for nobody else');
select pg_temp.login('1');
insert into blocks (blocked) values (pg_temp.u('2'));
select pg_temp.login('2');
select ok(redeem_invite((select code from used)), 'a block since then does not show');
reset role;
select is_empty($$ select * from friend_requests $$, 'and nothing is asked again');
delete from auth.users where id = pg_temp.u('1');
select is_empty($$ select * from private.redeemed_codes where inviter = pg_temp.u('1') $$, 'deleting the account removes it');
-- those the requests above left
delete from private.redeemed_codes;
insert into private.redeemed_codes (user_id, code, inviter, expires_at) values
  (pg_temp.u('2'), 'OLD', pg_temp.u('3'), now() - interval '1 second'),
  (pg_temp.u('2'), 'LIVE', pg_temp.u('3'), now() + interval '1 day');
do $$ begin execute (select command from cron.job where jobname = 'purge-redeemed-codes'); end $$;
select results_eq($$ select code from private.redeemed_codes $$, array['LIVE'], 'the daily job removes expired codes only');

select * from finish();
rollback;
