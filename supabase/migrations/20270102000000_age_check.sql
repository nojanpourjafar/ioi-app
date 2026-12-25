-- The app asks the phone for an age range again after sign-up. While the latest answer and
-- the birth date disagree, the account is connected with nobody, whichever of the two is
-- older. Nothing is deleted, and only the fact that they disagree is kept, not the range.
alter table private.birthdates add column age_disputed boolean not null default false;

-- A disputed account gets a band of its own, which matches nobody's and no friendship's.
create or replace function private.band_of(u uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when age_disputed then u::text else private.age_band(birth_date) end
  from private.birthdates where user_id = u
$$;

create or replace function private.readable_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  with me as (
    select user_id as id, private.band_of(user_id) as band
    from private.birthdates where user_id = auth.uid()
  )
  select id from me
  union all
  select other.id from me
  join public.friendships f on me.id in (f.user_low, f.user_high) and f.band = me.band
  cross join lateral (select case when f.user_low = me.id then f.user_high else f.user_low end as id) other
  where private.band_of(other.id) = f.band and not private.blocked_pair(me.id, other.id)
$$;

-- False when the phone's range and the birth date disagree.
create function public.report_age_band(p_os_band text) returns boolean
language plpgsql security definer set search_path = '' as $$
declare
  disputed boolean;
begin
  if p_os_band is null or p_os_band not in ('under14', '14-17', '18+') then
    raise exception 'invalid_band';
  end if;
  update private.birthdates set age_disputed = p_os_band is distinct from private.age_band(birth_date)
    where user_id = auth.uid() returning age_disputed into disputed;
  return disputed is not true;
end $$;
revoke execute on function public.report_age_band(text) from public, anon, authenticated, service_role;
grant execute on function public.report_age_band(text) to authenticated;
