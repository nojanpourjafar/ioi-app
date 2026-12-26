-- Used codes were only cleared when somebody redeemed another one. Expired ones now go daily.
select cron.schedule('purge-redeemed-codes', '47 3 * * *',
  'delete from private.redeemed_codes where expires_at <= now()');
