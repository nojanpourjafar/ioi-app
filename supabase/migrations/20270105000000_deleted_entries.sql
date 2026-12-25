-- A deleted entry stays deleted: another device still holding it cannot upload it again.
-- Only the entry's id, its owner and its day are kept, for a year after that day or until the account goes.
create table private.deleted_iois (
  owner uuid not null references public.profiles on delete cascade,
  id uuid not null,
  day integer not null,
  primary key (owner, id)
);
alter table private.deleted_iois enable row level security;
revoke all on private.deleted_iois from public, anon, authenticated, service_role;

create function private.remember_deleted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  -- nothing to remember when the whole account is being deleted: the profile is already gone
  insert into private.deleted_iois (owner, id, day)
    select old.owner, old.id, old.day where exists (select 1 from public.profiles where id = old.owner)
    on conflict do nothing;
  return null;
end $$;

-- PT422, so the app sets the entry aside and does not send it again. Runs after check_ioi
-- (triggers fire in name order), which has waited for any delete of this row in progress.
create function private.refuse_deleted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from private.deleted_iois where owner = new.owner and id = new.id) then
    raise exception 'deleted' using errcode = 'PT422';
  end if;
  return new;
end $$;

create function private.purge_deleted_iois() returns bigint
language sql volatile set search_path = '' as $$
  with gone as (delete from private.deleted_iois
    where day < current_date - date '1970-01-01' - 365 returning 1)
  select count(*) from gone
$$;

revoke execute on function private.remember_deleted(), private.refuse_deleted(), private.purge_deleted_iois()
  from public, anon, authenticated, service_role;

create trigger remember_deleted after delete on public.iois
  for each row execute function private.remember_deleted();
create trigger refuse_deleted before insert on public.iois
  for each row execute function private.refuse_deleted();

select cron.schedule('purge-deleted-entries', '27 3 * * *', 'select private.purge_deleted_iois()');
