-- Reactions end with the friendship.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
select * from no_plan();

insert into auth.users (id, email)
select ('00000000-0000-0000-0000-0000000000f' || x)::uuid, 'f' || x || '@example.test'
from unnest(array['1','2','3']) x;
create function pg_temp.u(x text) returns uuid language sql immutable as
  $$ select ('00000000-0000-0000-0000-0000000000f' || x)::uuid $$;
create function pg_temp.login(x text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', pg_temp.u(x), 'role', 'authenticated')::text, true);
  perform set_config('role', 'authenticated', true);
end $$;
create function pg_temp.befriend(a text, b text) returns void language sql as $$
  insert into public.friendships (user_low, user_high, band) values (pg_temp.u(a), pg_temp.u(b), '18+')
$$;
create function pg_temp.react(o text, f text) returns void language sql as $$
  insert into public.reactions (owner, day, from_user, kind) values (pg_temp.u(o), 100, pg_temp.u(f), 'fire')
$$;
-- who reacted to whom, as 12 for 1's day by 2
create function pg_temp.left_over() returns text language sql as $$
  select coalesce(string_agg(right(owner::text, 1) || right(from_user::text, 1), ' ' order by owner, from_user), '')
  from public.reactions
$$;

insert into public.profiles (id, name) values
  (pg_temp.u('1'), 'Ana'), (pg_temp.u('2'), 'Ben'), (pg_temp.u('3'), 'Cam');
insert into private.birthdates (user_id, birth_date) values
  (pg_temp.u('1'), '2000-01-01'), (pg_temp.u('2'), '2000-01-01'), (pg_temp.u('3'), '2000-01-01');
select pg_temp.befriend('1', '2');
select pg_temp.befriend('1', '3');
select pg_temp.react(o, f) from (values ('1','1'), ('1','2'), ('2','1'), ('1','3'), ('3','1')) v(o, f);

select pg_temp.login('2');
delete from friendships where user_low = pg_temp.u('1');
reset role;
select is(pg_temp.left_over(), '11 13 31', 'removing a friend takes both people''s reactions, and no others');

select pg_temp.login('3');
insert into blocks (blocked) values (pg_temp.u('1'));
reset role;
select is(pg_temp.left_over(), '11', 'so does blocking');

select * from finish();
rollback;
