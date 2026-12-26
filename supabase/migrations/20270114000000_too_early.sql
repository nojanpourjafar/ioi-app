-- A phone whose clock is ahead sends entries from the server's future. PT422 made the app set them
-- aside for good; PT425 (HTTP 425, too early) is kept and sent again, and accepted once it is time.
create or replace function private.check_ioi() returns trigger
language plpgsql set search_path = '' as $$
declare
  latest bigint := extract(epoch from now())::bigint + 600; -- 10 min of clock skew, no past limit
  new_day integer := ((new.occurred_at + new.utc_offset - 14400) / 86400)::integer;
begin
  if tg_op = 'UPDATE' then
    if new.id <> old.id or new.owner <> old.owner then
      raise exception 'immutable_column' using errcode = 'PT422';
    end if;
    new.occurred_at := old.occurred_at;
    new.logged_at := old.logged_at;
    new.utc_offset := old.utc_offset;
    return new;
  end if;
  -- one new entry at a time per user and day, so parallel inserts cannot pass the cap
  perform pg_advisory_xact_lock(hashtextextended(new.owner::text || new_day::text, 1));
  perform 1 from public.iois where id = new.id and owner = new.owner for update;
  if found then
    return new; -- an upsert of my own row: continues as an update
  end if;
  if new.occurred_at > latest or new.logged_at > latest then
    raise exception 'future_time' using errcode = 'PT425';
  end if;
  if new.utc_offset not between -43200 and 50400 then
    raise exception 'bad_offset' using errcode = 'PT422';
  end if;
  if (select count(*) from public.iois where owner = new.owner and day = new_day) >= 10 then
    raise exception 'day_full' using errcode = 'PT422';
  end if;
  return new;
end $$;
