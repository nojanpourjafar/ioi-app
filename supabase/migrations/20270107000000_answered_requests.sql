-- Two people can have asked each other. Answering one request now answers both: the other one
-- used to stay, so whoever held it could accept it after being removed and be friends again.
create or replace function public.answer_request(p_from uuid, p_accept boolean) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  my_band text;
begin
  if me is null or p_from is null then return false; end if;
  perform private.lock_pair(me, p_from);
  delete from public.friend_requests where from_user = p_from and to_user = me;
  if not found then
    -- the other one answered first: saying yes to a friend is still a yes
    return p_accept is true and p_from <> me and p_from = any (array(select private.readable_ids()));
  end if;
  delete from public.friend_requests where from_user = me and to_user = p_from;
  if p_accept is not true then return true; end if;
  my_band := private.band_of(me);
  if my_band is distinct from private.band_of(p_from) or private.blocked_pair(me, p_from) then
    return false;
  end if;
  insert into public.friendships (user_low, user_high, band)
    values (least(me, p_from), greatest(me, p_from), my_band)
    on conflict (user_low, user_high) do update set band = excluded.band;
  return true;
end $$;

-- Those left over from requests already answered.
delete from public.friend_requests r using public.friendships f
  where f.user_low = least(r.from_user, r.to_user) and f.user_high = greatest(r.from_user, r.to_user);
