-- Nothing is really sent: pg_net only sends what is committed, and this rolls back.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

select is(
  (select count(*)::int from cron.job
   where jobname = 'alert-reports' and active and schedule = '*/10 * * * *'
     and command = 'select private.alert_reports()'),
  1, 'the alert job is scheduled');

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000d' || x)::uuid, 'd' || x || '@example.test'
from unnest(array['1','2']) x;
insert into public.profiles (id, name) values
  ('00000000-0000-0000-0000-0000000000d1', 'Reporterxyz'),
  ('00000000-0000-0000-0000-0000000000d2', 'Targetxyz');
delete from public.reports;

create function pg_temp.report() returns void language sql as
  $$ insert into public.reports (reporter, target, reason) values
     ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2', 'spam') $$;
create temp table start as select coalesce(max(id), 0) as id from net.http_request_queue;
create function pg_temp.emails() returns int language sql as
  $$ select count(*)::int from net.http_request_queue q, start
     where q.id > start.id and q.url = 'https://api.resend.com/emails' $$;
create function pg_temp.later(i interval) returns void language sql as
  $$ update private.report_alert set tried_at = tried_at - i, told_at = told_at - i $$;
create function pg_temp.answer(status int) returns void language sql as
  $$ insert into net._http_response (id, status_code) select request_id, status from private.report_alert $$;

select private.alert_reports();
select lives_ok($$ select pg_temp.report() $$, 'a report without any secret set');
select private.alert_reports();
select is(pg_temp.emails(), 0, 'no secrets, no email');

select vault.create_secret('test-key', 'report_alert_key');
select vault.create_secret('alerts@example.test', 'report_alert_from');
select vault.create_secret('owner@example.test', 'report_alert_to');
select private.alert_reports();
select is(pg_temp.emails(), 1, 'a waiting report is emailed');
select ok(
  (select convert_from(body, 'UTF8') !~* 'xyz|spam|0000000000d|example\.test.*example\.test.*example\.test'
   from net.http_request_queue order by id desc limit 1),
  'no names, ids or reasons in the message');

select pg_temp.report();
select private.alert_reports();
select is(pg_temp.emails(), 1, 'at most one an hour');

select pg_temp.answer(500);
select pg_temp.later('61 minutes');
select private.alert_reports();
select is(pg_temp.emails(), 2, 'a failed email is sent again');

select pg_temp.answer(200);
select pg_temp.later('61 minutes');
select private.alert_reports();
select is(pg_temp.emails(), 2, 'accepted and nothing new: quiet');
select ok((select told_upto = (select max(id) from public.reports) from private.report_alert), 'recorded as told');

select pg_temp.later('6 hours');
select private.alert_reports();
select is(pg_temp.emails(), 3, 'reminded while still open');

update public.reports set resolved_at = now();
select pg_temp.later('7 hours');
select private.alert_reports();
select is(pg_temp.emails(), 3, 'resolved: nothing to send');

select set_config('role', 'authenticated', true);
select throws_ok($$ select private.alert_reports() $$, '42501', null, 'users cannot trigger an alert');
select throws_ok($$ select * from private.report_alert $$, '42501', null, 'nor read its state');
select throws_ok($$ select * from vault.decrypted_secrets $$, '42501', null, 'nor read the secrets');
reset role;

select * from finish();
rollback;
