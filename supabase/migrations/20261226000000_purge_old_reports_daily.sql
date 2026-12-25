-- Reports are kept for 12 months: delete older ones every day at 03:17 UTC.
create extension if not exists pg_cron with schema pg_catalog;

-- Scheduling an existing job name again replaces it, so this is safe to repeat.
select cron.schedule('purge-old-reports', '17 3 * * *', 'select private.purge_old_reports()');
