-- The daily report purge is scheduled. What the purge deletes is checked in access.test.sql.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select plan(3);

select results_eq(
  $$ select schedule, command, database::text, username::text, active from cron.job where jobname = 'purge-old-reports' $$,
  $$ values ('17 3 * * *', 'select private.purge_old_reports()', current_database()::text, current_user::text, true) $$,
  'old reports are purged daily');

select lives_ok(
  $$ select cron.schedule('purge-old-reports', '17 3 * * *', 'select private.purge_old_reports()') $$,
  'scheduling again works');
select is((select count(*)::int from cron.job where jobname = 'purge-old-reports'), 1, 'and leaves one job');

select * from finish();
rollback;
