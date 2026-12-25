-- Emails the owner while reports are waiting. A scheduled job reads the reports table, so
-- a failed or slow email can never block or undo a report. The email holds a count and a
-- time only. Nothing is sent until three Vault secrets exist:
--   report_alert_key (Resend API key), report_alert_from, report_alert_to

create extension if not exists pg_net;

create table private.report_alert (
  one boolean primary key default true check (one),
  request_id bigint,                     -- the email whose answer is not read yet
  tried_at timestamptz,
  tried_upto bigint not null default 0,  -- newest report that email covered
  told_at timestamptz,                   -- when the last accepted email was sent
  told_upto bigint not null default 0
);
alter table private.report_alert enable row level security;
revoke all on private.report_alert from public, anon, authenticated, service_role;
insert into private.report_alert default values;

create function private.alert_reports() returns void
language plpgsql set search_path = '' as $$
declare
  state private.report_alert;
  waiting bigint;
  newest bigint;
  oldest timestamptz;
  api_key text;
  sender text;
  recipient text;
  sent bigint;
begin
  select * into state from private.report_alert for update;

  -- pg_net answers later and keeps the answer for 6 hours
  if exists (select 1 from net._http_response
             where id = state.request_id and status_code between 200 and 299) then
    update private.report_alert
      set told_at = tried_at, told_upto = tried_upto, request_id = null
      returning * into state;
  end if;

  select count(*), max(id), min(created_at) into waiting, newest, oldest
    from public.reports where resolved_at is null;
  if waiting = 0 then return; end if;
  -- At most one email an hour, retries included: a flood of reports cannot use up the
  -- mail allowance that sign-in codes share.
  if state.tried_at > now() - interval '1 hour' then return; end if;
  -- Something new, or a reminder while anything is still open.
  if newest <= state.told_upto and state.told_at > now() - interval '6 hours' then return; end if;

  select decrypted_secret into api_key from vault.decrypted_secrets where name = 'report_alert_key';
  select decrypted_secret into sender from vault.decrypted_secrets where name = 'report_alert_from';
  select decrypted_secret into recipient from vault.decrypted_secrets where name = 'report_alert_to';
  if api_key is null or sender is null or recipient is null then return; end if;

  select net.http_post(
    url := 'https://api.resend.com/emails',
    headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'),
    body := jsonb_build_object(
      'from', sender,
      'to', recipient,
      'subject', 'IOI: reports waiting',
      'text', format('Open reports: %s. Oldest: %s UTC. Review them in the Supabase SQL editor within 24 hours of that time.',
                     waiting, to_char(oldest at time zone 'UTC', 'YYYY-MM-DD HH24:MI'))),
    timeout_milliseconds := 5000
  ) into sent;
  update private.report_alert set request_id = sent, tried_at = now(), tried_upto = newest;
end $$;
revoke execute on function private.alert_reports() from public, anon, authenticated, service_role;

select cron.schedule('alert-reports', '*/10 * * * *', 'select private.alert_reports()');
