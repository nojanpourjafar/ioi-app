-- Guards for the whole schema, including anything a later migration adds.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

-- Only these columns can ever hold data sent by the app.
select tables_are('public', array['profiles','iois','friendships','friend_requests','invites','blocks','reports','reactions','card_ticks']);
select columns_are('public', 'profiles', array['id','name']);
select columns_are('public', 'iois', array['id','owner','occurred_at','logged_at','utc_offset','day','approached','posted']);
select columns_are('public', 'friendships', array['user_low','user_high','band']);
select columns_are('public', 'friend_requests', array['from_user','to_user']);
select columns_are('public', 'invites', array['code','owner','expires_at']);
select columns_are('public', 'blocks', array['blocker','blocked','name']);
select columns_are('public', 'reports', array['id','reporter','target','ioi_id','reason','created_at','resolved_at','target_name','target_email']);
select columns_are('public', 'reactions', array['owner','day','from_user','kind']);
select columns_are('public', 'card_ticks', array['user_low','user_high','week','from_user','card']);

select is_empty($$
  select c.oid::regclass::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public','private') and c.relkind = 'r' and not c.relrowsecurity
$$, 'every table has row level security');

select is_empty($$
  select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public','private') and p.prosecdef
    and not exists (select 1 from unnest(p.proconfig) s where s like 'search_path=%')
$$, 'every security definer function pins search_path');

select is_empty($$
  select p.oid::regprocedure::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public','private') and has_function_privilege('anon', p.oid, 'execute')
$$, 'anon can execute nothing');

select is_empty($$
  select c.oid::regclass::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname in ('public','private') and c.relkind in ('r','v','m')
    and has_any_column_privilege('anon', c.oid, 'select, insert, update')
$$, 'anon can touch no table');

select is_empty($$
  select c.oid::regclass::text from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'private' and c.relkind = 'r'
    and has_any_column_privilege('authenticated', c.oid, 'select, insert, update')
$$, 'signed-in users cannot touch private tables');

select * from finish();
rollback;
