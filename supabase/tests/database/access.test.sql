begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

-- a: me (15). b: friend (16). c: blocked (15). d: non-friend (16). e: other band (25).
insert into auth.users (id, email)
select ('00000000-0000-0000-0000-00000000000' || x)::uuid, x || '@example.test'
from unnest(array['a','b','c','d','e','f','1','2','3']) x;

create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-00000000000' || x)::uuid $$;
-- Only the owner can rename, from the SQL editor.
create function pg_temp.rename(x text, new_name text) returns void language sql security definer as
  $$ update public.profiles set name = new_name where id = pg_temp.u(x) $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
create function pg_temp.born(years int, extra int default 0) returns date language sql stable as
  $$ select (current_date - make_interval(years => years))::date + extra $$;
create function pg_temp.today() returns int language sql stable as
  $$ select ((extract(epoch from now())::bigint - 60 - 14400) / 86400)::int $$;
-- entry n of user x, `ago` seconds in the past
create function pg_temp.log(x text, n int, is_posted boolean default false, ago int default 60) returns void
language sql as $$
  insert into public.iois (id, occurred_at, logged_at, utc_offset, posted)
  values (('10000000-0000-0000-000' || x || '-' || lpad(n::text, 12, '0'))::uuid,
    extract(epoch from now())::bigint - ago, extract(epoch from now())::bigint - ago, 0, is_posted)
$$;
-- invite from `inviter`, redeemed by `joiner`, accepted
create function pg_temp.befriend(inviter text, joiner text) returns boolean language plpgsql as $$
declare c text; ok boolean;
begin
  perform pg_temp.login(inviter); c := public.create_invite();
  perform pg_temp.login(joiner);  ok := public.redeem_invite(c);
  perform pg_temp.login(inviter); ok := public.answer_request(pg_temp.u(joiner), true) and ok;
  return ok;
end $$;

-- Age at signup -----------------------------------------------------------------
select pg_temp.login('1');
select throws_ok($$ select create_profile('Kid', pg_temp.born(14, 1)) $$, 'P0001', 'under_age', 'age 13 is refused');
select throws_ok($$ select create_profile('Kid', pg_temp.born(20), 'under14') $$, 'P0001', 'under_age', 'the phone says under 14');
select throws_ok($$ select create_profile('Kid', pg_temp.born(20), '14-17') $$, 'P0001', 'age_mismatch', 'typing cannot raise a teen to adult');
select throws_ok($$ select create_profile('Kid', pg_temp.born(16), '18+') $$, 'P0001', 'age_mismatch', 'typing cannot lower an adult to teen');
select throws_ok($$ select create_profile('sh1t head', pg_temp.born(16)) $$, 'P0001', 'name_not_allowed', 'name filter');
select throws_ok($$ select create_profile('  ', pg_temp.born(16)) $$, '23514', null, 'blank name');
select lives_ok($$ select create_profile('Cass', pg_temp.born(14)) $$, 'exactly 14 is accepted');
select throws_ok($$ select create_profile('Cass', pg_temp.born(30)) $$, '23505', null, 'birth date is written once');
select throws_ok($$ select * from private.birthdates $$, '42501', null, 'birth dates are unreadable');
select throws_ok($$ update private.birthdates set birth_date = '1990-01-01' $$, '42501', null, 'birth dates are not editable');

select pg_temp.login('a'); select create_profile('Ari', pg_temp.born(15));
select pg_temp.login('b'); select create_profile('Bo', pg_temp.born(16), '14-17');
select pg_temp.login('c'); select create_profile('Cy', pg_temp.born(15));
select pg_temp.login('d'); select create_profile('Dee', pg_temp.born(16));
select pg_temp.login('e'); select create_profile('Eve', pg_temp.born(25));
select pg_temp.login('3'); select create_profile('Hux', pg_temp.born(15));

select ok(pg_temp.befriend('a', 'b'), 'friends a-b');
select ok(pg_temp.befriend('a', 'c'), 'friends a-c, before the block');

select pg_temp.login('a');
select pg_temp.log('a', 1, true);
select pg_temp.log('a', 2, false);
insert into blocks (blocked) values (pg_temp.u('c'));
insert into reactions (owner, day, kind) select owner, day, 'fire' from iois limit 1;

-- Matrix: self ------------------------------------------------------------------
select is((select count(*)::int from profiles), 2, 'self: own profile and one friend');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 2, 'self: all my rows, posted or not (reinstall)');
select is((select count(*)::int from friendships), 1, 'self: blocking removed the friendship');
select is((select count(*)::int from blocks), 1, 'self: own blocks');
select results_eq($$ select id, name from blocked_profiles() $$, $$ values (pg_temp.u('c'), 'Cy') $$, 'self: names of people I blocked');
select throws_ok($$ update profiles set name = 'Ari B' where id = pg_temp.u('a') $$, '42501', null, 'self: cannot rename');
select pg_temp.rename('a', 'Ari B');
select throws_ok($$ select pg_temp.rename('a', 'fuck') $$, 'P0001', 'name_not_allowed', 'name filter on rename');
select throws_ok($$ update profiles set id = pg_temp.u('1') where id = pg_temp.u('a') $$, '42501', null, 'profile id is not editable');
select throws_ok($$ insert into profiles (id, name) values (pg_temp.u('f'), 'X') $$, '42501', null, 'no direct profile insert');
select throws_ok($$ select * from invites $$, '42501', null, 'invites cannot be listed');
select throws_ok($$ select * from reports $$, '42501', null, 'reports cannot be read');
select throws_ok($$ insert into friendships values (pg_temp.u('a'), pg_temp.u('d'), '14-17') $$, '42501', null, 'no direct friendship');
select throws_ok($$ insert into friend_requests values (pg_temp.u('a'), pg_temp.u('d')) $$, '42501', null, 'no direct request');
select throws_ok($$ insert into blocks (blocker, blocked) values (pg_temp.u('b'), pg_temp.u('d')) $$, '42501', null, 'cannot block as someone else');
select throws_ok($$ select private.purge_old_reports() $$, '42501', null, 'users cannot purge reports');

-- Matrix: friend ----------------------------------------------------------------
select pg_temp.login('b');
select is((select count(*)::int from profiles where id = pg_temp.u('a')), 1, 'friend: reads profile');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 1, 'friend: posted rows only');
select is((select count(*)::int from reactions where owner = pg_temp.u('a')), 1, 'friend: reads reactions');
select is((select count(*)::int from blocks), 0, 'friend: not others'' blocks');
select is_empty($$ select * from blocked_profiles() $$, 'friend: not others'' blocked list');
select throws_ok($$ update profiles set name = 'Hacked' where id = pg_temp.u('a') $$, '42501', null, 'friend: cannot rename');
update iois set approached = true, posted = false where owner = pg_temp.u('a');
delete from iois where owner = pg_temp.u('a');
delete from reactions where from_user = pg_temp.u('a');
select lives_ok($$ insert into reactions (owner, day, kind) select owner, day, 'respect' from iois where owner = pg_temp.u('a') $$, 'friend: reacts');
select throws_ok($$ insert into reactions (owner, day, kind) values (pg_temp.u('a'), 99999, 'fire') $$, '42501', null, 'no reactions to days far ahead');
select throws_ok($$ update reactions set kind = 'heart' where from_user = pg_temp.u('b') $$, '23514', null, 'unknown reaction');
select throws_ok($$ insert into reactions (owner, day, from_user, kind) values (pg_temp.u('a'), 1, pg_temp.u('a'), 'clap') $$, '42501', null, 'friend: cannot react as someone else');
select throws_ok($$ insert into iois (id, owner, occurred_at, logged_at, utc_offset) values (gen_random_uuid(), pg_temp.u('a'), 100000, 100000, 0) $$, '42501', null, 'forged owner is rejected');
select throws_ok($$ insert into iois (id, occurred_at, logged_at, utc_offset) values ('10000000-0000-0000-000a-000000000001', 100000, 100000, 0) on conflict (id) do update set approached = true $$, '42501', null, 'another user''s id cannot be taken over by upsert');

reset role;
select is((select count(*)::int from iois where owner = pg_temp.u('a') and not approached), 2, 'friend could not change or delete rows');
select is((select count(*)::int from iois where owner = pg_temp.u('a') and posted), 1, 'friend could not unpost');
select is((select name from profiles where id = pg_temp.u('a')), 'Ari B', 'friend could not rename');
select is((select count(*)::int from reactions where from_user = pg_temp.u('a')), 1, 'friend could not remove my reaction');

select pg_temp.login('a');
select throws_ok($$ update iois set owner = pg_temp.u('b') where owner = pg_temp.u('a') $$, 'PT422', 'immutable_column', 'owner cannot be transferred');

-- stats: zeros included, bounded by day, counts for unposted rows but never their times or ids
select pg_temp.login('b');
select is((select iois from stats(0, 100000) where user_id = pg_temp.u('a')), 2, 'stats count unposted rows');
select results_eq($$ select count(*)::int from stats(0, 100000) $$, array[2], 'stats: me and my friend only');
select results_eq($$ select iois from stats(0, 100000) where user_id = pg_temp.u('b') $$, array[0], 'stats: my own zero row');
select results_eq($$ select iois from stats(0, pg_temp.today() - 1) order by user_id $$, array[0, 0], 'stats: to_day bounds the range and keeps zero scores');
select is((select array_to_string(proargnames, ',') from pg_proc where oid = 'public.stats(integer,integer)'::regprocedure),
  'from_day,to_day,user_id,name,iois,approaches,days,approach_days', 'stats return counts and days only');

-- Matrix: blocked, non-friend, other band ----------------------------------------
reset role;
create function pg_temp.sees_nothing(x text, label text) returns setof text language plpgsql as $$
declare a uuid := pg_temp.u('a');
begin
  perform pg_temp.login(x);
  return next is((select count(*)::int from public.profiles where id = a), 0, label || ': no profile');
  return next is((select count(*)::int from public.iois where owner = a), 0, label || ': no entries');
  return next is((select count(*)::int from public.friendships where a in (user_low, user_high)), 0, label || ': no friendships');
  return next is((select count(*)::int from public.friend_requests where a in (from_user, to_user)), 0, label || ': no requests');
  return next is((select count(*)::int from public.blocks), 0, label || ': no blocks');
  return next is((select count(*)::int from public.blocked_profiles()), 0, label || ': no blocked list');
  return next is((select count(*)::int from public.reactions), 0, label || ': no reactions');
  return next is((select count(*)::int from public.stats(0, 100000) where user_id = a), 0, label || ': no stats');
  return next throws_ok(format('insert into public.reactions (owner, day, kind) values (%L, 1, ''fire'')', a),
    '42501', null, label || ': cannot react');
  return next throws_ok(format('update public.profiles set name = ''Hacked'' where id = %L', a), '42501', null, label || ': cannot rename');
  update public.iois set approached = true where owner = a;
  delete from public.iois where owner = a;
  delete from public.friendships where a in (user_low, user_high);
  delete from public.blocks where blocker = a;
end $$;
select pg_temp.sees_nothing('c', 'blocked');
select pg_temp.sees_nothing('d', 'non-friend');
select pg_temp.sees_nothing('e', 'other band');

reset role;
select is((select count(*)::int from iois where owner = pg_temp.u('a') and not approached), 2, 'outsiders changed no entries');
select is((select name from profiles where id = pg_temp.u('a')), 'Ari B', 'outsiders could not rename');
select is((select count(*)::int from friendships), 1, 'outsiders removed no friendship');
select is((select count(*)::int from blocks), 1, 'blocked user cannot lift the block');

-- Matrix: signed out --------------------------------------------------------------
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select throws_ok(format('select * from public.%I', t), '42501', null, 'signed out: ' || t)
from unnest(array['profiles','iois','friendships','friend_requests','invites','blocks','reports','reactions']) t;
select throws_ok($$ select * from public.stats(0, 1) $$, '42501', null, 'signed out: stats');
select throws_ok($$ select * from public.requests() $$, '42501', null, 'signed out: requests');
select throws_ok($$ select public.create_invite() $$, '42501', null, 'signed out: create_invite');
select throws_ok($$ select public.redeem_invite('AAAAAAAAAA') $$, '42501', null, 'signed out: redeem_invite');
select throws_ok($$ select public.answer_request(gen_random_uuid(), true) $$, '42501', null, 'signed out: answer_request');
select throws_ok($$ select public.create_profile('X', '2000-01-01') $$, '42501', null, 'signed out: create_profile');
reset role;

-- Age bands ----------------------------------------------------------------------
select ok(not pg_temp.befriend('a', 'e'), 'a teen and an adult cannot connect');
select pg_temp.login('f'); select create_profile('Fay', pg_temp.born(18, 1));
select pg_temp.login('2'); select create_profile('Gus', pg_temp.born(18));
select ok(not pg_temp.befriend('f', '2'), '17 and 18 are kept apart');

reset role;
update private.birthdates set birth_date = pg_temp.born(18) where user_id = pg_temp.u('b');
select pg_temp.login('a');
select is((select count(*)::int from profiles where id = pg_temp.u('b')), 0, 'friend turned 18: I lose them');
select is((select count(*)::int from stats(0, 100000)), 1, 'friend turned 18: gone from stats');
select is((select count(*)::int from friendships), 0, 'friend turned 18: friendship hidden');
select pg_temp.login('b');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 0, 'turned 18: no teen entries');
select is((select count(*)::int from reactions where owner = pg_temp.u('a')), 0, 'turned 18: no teen reactions');
reset role;
update private.birthdates set birth_date = pg_temp.born(18) where user_id = pg_temp.u('a');
select pg_temp.login('b');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 0, 'both adults now: the old link stays dead');
select ok(pg_temp.befriend('a', 'b'), 'a fresh acceptance reconnects them as adults');
select pg_temp.login('b');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 1, 'and only then can they read again');
reset role;
update private.birthdates set birth_date = pg_temp.born(15) where user_id in (pg_temp.u('a'), pg_temp.u('b'));
update public.friendships set band = '14-17';

-- Invites --------------------------------------------------------------------------
create temp table codes (k text primary key, code text);
grant all on codes to authenticated;
select pg_temp.login('a'); insert into codes values ('one', create_invite()), ('old', create_invite()), ('later', create_invite());
select matches((select code from codes where k = 'one'), '^[A-HJ-NP-Z2-9]{10}$', 'codes are 10 random characters');
select ok(not redeem_invite((select code from codes where k = 'one')), 'cannot redeem my own code');
select pg_temp.login('d');
select ok(redeem_invite(lower((select code from codes where k = 'one'))), 'redeeming sends a request');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 0, 'a code alone reveals nothing');
select pg_temp.login('1');
select ok(not redeem_invite((select code from codes where k = 'one')), 'a used code is dead');
select pg_temp.login('d');
select ok(redeem_invite((select code from codes where k = 'one')), 'the one who used it gets the same yes');
reset role;
update invites set expires_at = now() - interval '1 second' where code = (select code from codes where k = 'old');
select pg_temp.login('1');
select ok(not redeem_invite((select code from codes where k = 'old')), 'an expired code is dead');
select pg_temp.login('a');
select results_eq($$ select name from requests() $$, array['Dee'], 'the inviter sees the name only');
select pg_temp.login('b');
select ok(not answer_request(pg_temp.u('d'), true), 'nobody else can accept it');

-- Block against accept, then unblock
select pg_temp.login('d'); insert into blocks (blocked) values (pg_temp.u('a'));
select pg_temp.login('a');
select ok(not answer_request(pg_temp.u('d'), true), 'a block cancels the pending request');
select pg_temp.login('d');
select ok(not redeem_invite((select code from codes where k = 'later')), 'blocked: an outstanding code fails');
select ok(redeem_invite((select code from codes where k = 'one')), 'blocked: a used code answers as before');
delete from blocks where blocked = pg_temp.u('a');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 0, 'unblock restores nothing');
reset role;
select is((select count(*)::int from friendships where pg_temp.u('d') in (user_low, user_high)), 0, 'no friendship after unblock');
select pg_temp.login('b'); insert into blocks (blocked) values (pg_temp.u('a'));
delete from blocks where blocked = pg_temp.u('a');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 0, 'blocking a friend ends it for good');
select is((select count(*)::int from stats(0, 100000) where user_id = pg_temp.u('a')), 0, 'no stats after unblock');

-- Throttle: failures are counted and the limit then refuses a good code too
select pg_temp.login('3');
select ok(not redeem_invite('BADCODE' || n), 'bad code ' || n) from generate_series(1, 10) n;
select ok(not redeem_invite((select code from codes where k = 'later')), 'throttled after 10 failures');
reset role;
select is((select count(*)::int from private.redeem_failures where user_id = pg_temp.u('3')), 10, 'failures were recorded');

-- Ten per day -----------------------------------------------------------------------
select pg_temp.login('1');
select pg_temp.log('1', n) from generate_series(1, 10) n;
select throws_ok($$ select pg_temp.log('1', 11) $$, 'PT422', 'day_full', 'the 11th entry of a day is refused');
select lives_ok($$ insert into iois (id, occurred_at, logged_at, utc_offset) select id, occurred_at, logged_at, utc_offset from iois where id = '10000000-0000-0000-0001-000000000010' on conflict (id) do update set approached = true $$, 'upserting row 10 on a full day works');
select lives_ok($$ select pg_temp.log('1', 12, false, 5 * 86400) $$, 'an entry from 5 days ago is accepted');
select lives_ok($$ insert into iois (id, occurred_at, logged_at, utc_offset) select '10000000-0000-0000-0001-000000000012', occurred_at, logged_at, utc_offset from iois where id = '10000000-0000-0000-0001-000000000001' on conflict (id) do update set occurred_at = excluded.occurred_at $$, 'resending with another time is not refused');
select is((select day from iois where id = '10000000-0000-0000-0001-000000000012'), pg_temp.today() - 5, 'and cannot move an 11th into a full day');

select pg_temp.login('2');
select lives_ok($$ select pg_temp.log('2', 1, false, -540) $$, '9 minutes ahead is accepted');
select throws_ok($$ select pg_temp.log('2', 2, false, -660) $$, 'PT425', 'future_time', '11 minutes ahead is refused');
select throws_ok($$ insert into iois (id, occurred_at, logged_at, utc_offset) values (gen_random_uuid(), 100000, 100000, 60000) $$, 'PT422', 'bad_offset', 'offset out of range');
reset role;
insert into iois (id, owner, occurred_at, logged_at, utc_offset) values
  ('20000000-0000-0000-0000-000000000001', pg_temp.u('2'), 86400 + 14399, 86400 + 14399, 0),
  ('20000000-0000-0000-0000-000000000002', pg_temp.u('2'), 86400 + 14400, 86400 + 14400, 0);
select results_eq($$ select day from iois where id::text like '2%' order by occurred_at $$, array[0, 1], 'the day rolls over at 04:00');

-- Reports ----------------------------------------------------------------------------
select ok(pg_temp.befriend('a', 'b'), 'friends again for the report checks');
select pg_temp.login('a');
select pg_temp.log('a', 3, true);
select pg_temp.login('b');
select throws_ok($$ insert into reports (reporter, target, reason) values (pg_temp.u('d'), pg_temp.u('a'), 'spam') $$, '42501', null, 'forged reporter is rejected');
select throws_ok($$ insert into reports (target, reason, resolved_at) values (pg_temp.u('a'), 'spam', now()) $$, '42501', null, 'cannot pre-resolve a report');
select throws_ok($$ insert into reports (target, reason) values (gen_random_uuid(), 'spam') $$, 'P0001', 'invalid_report', 'target must exist');
select throws_ok($$ insert into reports (target, reason) values (pg_temp.u('a'), 'inappropriateSelfie') $$, '23514', null, 'unknown reason');
select lives_ok($$ insert into reports (target, ioi_id, reason) values (pg_temp.u('a'), '10000000-0000-0000-000a-000000000001', 'harassment') $$, 'report an entry');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 1, 'only the reported entry is hidden');
select lives_ok($$ insert into reports (target, reason) values (pg_temp.u('a'), 'spam') $$, 'report a person');
select is((select count(*)::int from iois where owner = pg_temp.u('a')), 0, 'all of their entries are hidden');
select is((select count(*)::int from stats(0, 100000) where user_id = pg_temp.u('a')), 0, 'and their score');
insert into blocks (blocked) values (pg_temp.u('a'));
select lives_ok($$ insert into reports (target, reason) values (pg_temp.u('a'), 'other') $$, 'report after blocking');
reset role;
delete from auth.users where id in (pg_temp.u('a'), pg_temp.u('b'));
select is((select count(*)::int from reports), 3, 'reports survive blocking and both accounts being deleted');
select is((select count(*)::int from reports where target_email = 'a@example.test'), 3, 'and still say which address to refuse');
select is((select count(*)::int from iois where owner in (pg_temp.u('a'), pg_temp.u('b'))), 0, 'entries go with the account');
select is((select count(*)::int from private.birthdates where user_id in (pg_temp.u('a'), pg_temp.u('b'))), 0, 'birth dates go with the account');

update reports set created_at = now() - interval '13 months' where reason = 'spam';
update reports set created_at = now() - interval '11 months' where reason = 'other';
select is(private.purge_old_reports(), 1::bigint, 'purge removes reports older than 12 months');
select results_eq($$ select reason from reports order by reason $$, array['harassment', 'other'], 'and keeps the rest');

select * from finish();
rollback;
