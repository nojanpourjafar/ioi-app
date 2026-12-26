-- A ban stops new tokens only: the one already held works for up to an hour, and a banned profile
-- that is kept stayed in its friends' lists. While banned, an account now has a band of its own, as
-- a disputed age does, so it is connected with nobody. Nothing is deleted: lifting the ban restores it.
create or replace function private.band_of(u uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case
    when age_disputed or exists (select 1 from auth.users where id = u and banned_until > now()) then u::text
    else private.age_band(birth_date) end
  from private.birthdates where user_id = u
$$;
