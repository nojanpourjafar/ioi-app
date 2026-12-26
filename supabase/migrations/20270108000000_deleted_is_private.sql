-- This runs before row level security, so an insert naming someone else as owner was told
-- whether that person had deleted the entry. Only the owner is told; anyone else gets the
-- same refusal as for any row that is not theirs.
create or replace function private.refuse_deleted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.owner = auth.uid()
     and exists (select 1 from private.deleted_iois where owner = new.owner and id = new.id) then
    raise exception 'deleted' using errcode = 'PT422';
  end if;
  return new;
end $$;
