-- A reported person could delete the account before anyone read the report, then sign up again
-- with the same address. The report now keeps that address, so it can still be refused.
-- Nobody but the owner can read reports, and they are deleted after 12 months.
alter table public.reports add column target_email text;
update public.reports r set target_email = u.email from auth.users u where u.id = r.target;

create or replace function private.check_report() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select name into new.target_name from public.profiles where id = new.target;
  if not found
     or not exists (select 1 from public.profiles where id = new.reporter)
     or new.target = new.reporter
     or exists (select 1 from public.iois where id = new.ioi_id and owner <> new.target) then
    raise exception 'invalid_report';
  end if;
  select email into new.target_email from auth.users where id = new.target;
  -- one at a time per reporter, so parallel reports cannot pass the limit
  perform pg_advisory_xact_lock(hashtextextended(new.reporter::text, 3));
  if (select count(*) from public.reports
      where reporter = new.reporter and created_at > now() - interval '24 hours') >= 50 then
    raise exception 'too_many_reports';
  end if;
  return new;
end $$;
