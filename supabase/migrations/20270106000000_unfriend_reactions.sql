-- Reactions go with the friendship, as card ticks do: removing, blocking or deleting an account
-- deletes what the two left on each other's days, so befriending again brings nothing back.
create function private.forget_reactions() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.reactions
    where (owner = old.user_low and from_user = old.user_high)
       or (owner = old.user_high and from_user = old.user_low);
  return null;
end $$;
revoke execute on function private.forget_reactions() from public, anon, authenticated, service_role;

create trigger forget_reactions after delete on public.friendships
  for each row execute function private.forget_reactions();

-- Those left over from friendships that have already ended.
delete from public.reactions r where r.owner <> r.from_user and not exists (
  select 1 from public.friendships f
  where f.user_low = least(r.owner, r.from_user) and f.user_high = greatest(r.owner, r.from_user));
