-- The word list ran over a name of any length before the length was checked, so one request
-- could keep the database busy for seconds. A long name is left to the length constraints.
create or replace function private.check_name() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  plain text;
begin
  if char_length(new.name) > 24 then return new; end if;
  plain := regexp_replace(translate(lower(new.name), '013457@$', 'oieastas'), '[^a-z ]', '', 'g');
  if exists (select 1 from private.blocked_words w where
      case when w.anywhere then plain like '%' || w.word || '%'
           else w.word = any (string_to_array(plain, ' ')) end) then
    raise exception 'name_not_allowed';
  end if;
  return new;
end $$;
