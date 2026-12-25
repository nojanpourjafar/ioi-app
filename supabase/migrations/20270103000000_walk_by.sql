-- Walk-by is for adults. It runs from phone to phone; all the server does is say who is old enough.

-- The caller's own age group by the stored birth date, and nobody else's. null without a profile,
-- and while the phone's age range disagrees with the birth date.
create function public.my_band() returns text
language sql stable security definer set search_path = '' as $$
  select nullif(private.band_of(auth.uid()), auth.uid()::text)
$$;

revoke execute on function public.my_band() from public, anon, authenticated, service_role;
grant execute on function public.my_band() to authenticated;
