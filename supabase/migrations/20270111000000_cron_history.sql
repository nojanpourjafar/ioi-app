-- pg_cron records every run and never deletes the record. The report alert alone runs 144 times a
-- day, which would slowly fill the free plan's database, so a week is kept.
select cron.schedule('purge-cron-history', '37 3 * * *',
  $$delete from cron.job_run_details where end_time < now() - interval '7 days'$$);
