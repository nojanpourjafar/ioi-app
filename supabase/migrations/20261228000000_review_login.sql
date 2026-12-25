-- App Review needs an account it can sign in to without reading email. The owner names one
-- account and gives it a long numeric password, typed where the code goes. Every other
-- account still has its password blanked. Nothing here is set until the owner runs it.

create table private.review_account (
  one boolean primary key default true check (one), -- at most one row
  user_id uuid not null references auth.users on delete cascade
);
alter table private.review_account enable row level security;
revoke all on private.review_account from public, anon, authenticated, service_role;

-- security definer: the auth server writes auth.users and may not read the private schema
create or replace function private.drop_password() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from private.review_account where user_id = new.id) then
    new.encrypted_password := '';
  end if;
  return new;
end $$;

-- Run from the SQL editor. Naming another account takes the password from the previous one.
create function private.set_review_login(p_email text, p_password text) returns void
language plpgsql set search_path = '' as $$
declare
  account uuid;
  previous uuid;
begin
  -- the app's number pad must be able to type it, and it must be too long to guess
  if p_password is null or p_password !~ '^[0-9]{20,64}$' then
    raise exception 'password must be 20 to 64 digits';
  end if;
  select id into account from auth.users where email = lower(btrim(p_email));
  if account is null then raise exception 'no user with that email'; end if;
  select user_id into previous from private.review_account;
  insert into private.review_account (user_id) values (account)
    on conflict (one) do update set user_id = excluded.user_id;
  update auth.users set encrypted_password = '' where id = previous and id <> account;
  update auth.users set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf', 10))
    where id = account;
  -- whoever knew the old number is signed out too
  delete from auth.sessions where user_id in (previous, account);
end $$;
revoke execute on function private.set_review_login(text, text) from public, anon, authenticated, service_role;
