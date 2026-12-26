-- The daily report purge is scheduled, and the scheduler's own history is trimmed. What the purge deletes is checked in access.test.sql.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(5);

select is(
  (select count(*)::int from cron.job
   where jobname = 'purge-old-reports' and active and schedule = '17 3 * * *'
     and command = 'select private.purge_old_reports()' and database = current_database()),
  1,
  'old reports are purged daily');

select lives_ok(
  $$ select cron.schedule('purge-old-reports', '17 3 * * *', 'select private.purge_old_reports()') $$,
  'scheduling again works');
select is((select count(*)::int from cron.job where jobname = 'purge-old-reports'), 1, 'and leaves one job');


select is(
  (select count(*)::int from cron.job
   where jobname = 'purge-cron-history' and active and schedule = '37 3 * * *'
     and command = $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$
     and database = current_database()),
  1,
  'run records older than a week are deleted daily');

select is(
  (select count(*)::int from cron.job
   where jobname = 'purge-redeemed-codes' and active and schedule = '47 3 * * *'
     and command = 'delete from private.redeemed_codes where expires_at <= now()'
     and database = current_database()),
  1,
  'expired used codes are deleted daily');

select * from finish();
rollback;
