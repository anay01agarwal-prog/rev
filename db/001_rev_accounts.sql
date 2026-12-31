create table public.rev_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 24),
  outfit text not null default '' check (char_length(outfit) <= 40),
  created_at timestamptz not null default now()
);
create table public.rev_saves (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null check (pg_column_size(data) < 2000000),
  updated_at timestamptz not null default now()
);
create table public.rev_rooms (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null check (char_length(name) between 1 and 40),
  owner uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);
create table public.rev_members (
  room_id uuid not null references public.rev_rooms(id) on delete cascade,
  user_id uuid not null references public.rev_profiles(id) on delete cascade,
  place text not null default '' check (char_length(place) <= 40),
  focus_until timestamptz,
  seen_at timestamptz not null default now(),
  primary key (room_id, user_id)
);
create index rev_members_user on public.rev_members(user_id);
create index rev_rooms_owner on public.rev_rooms(owner);

/* Membership checks live in a private schema so policies don't recurse and the API can't call them */
create schema if not exists rev_private;
grant usage on schema rev_private to authenticated;
create function rev_private.in_room(r uuid) returns boolean language sql stable security definer set search_path = ''
  as $$ select exists (select 1 from public.rev_members m where m.room_id = r and m.user_id = (select auth.uid())) $$;
create function rev_private.shares_room(other uuid) returns boolean language sql stable security definer set search_path = ''
  as $$ select exists (select 1 from public.rev_members a join public.rev_members b on a.room_id = b.room_id where a.user_id = (select auth.uid()) and b.user_id = other) $$;

alter table public.rev_profiles enable row level security;
alter table public.rev_saves enable row level security;
alter table public.rev_rooms enable row level security;
alter table public.rev_members enable row level security;
revoke all on public.rev_profiles, public.rev_saves, public.rev_rooms, public.rev_members from anon, authenticated;
grant select, insert, update on public.rev_profiles, public.rev_saves to authenticated;
grant select, delete on public.rev_members to authenticated;
grant update (place, focus_until, seen_at) on public.rev_members to authenticated;
grant select on public.rev_rooms to authenticated;

create policy rev_profiles_read on public.rev_profiles for select to authenticated using (id = (select auth.uid()) or rev_private.shares_room(id));
create policy rev_profiles_add on public.rev_profiles for insert to authenticated with check (id = (select auth.uid()));
create policy rev_profiles_edit on public.rev_profiles for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));
create policy rev_saves_read on public.rev_saves for select to authenticated using (user_id = (select auth.uid()));
create policy rev_saves_add on public.rev_saves for insert to authenticated with check (user_id = (select auth.uid()));
create policy rev_saves_edit on public.rev_saves for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy rev_rooms_read on public.rev_rooms for select to authenticated using (rev_private.in_room(id));
create policy rev_members_read on public.rev_members for select to authenticated using (rev_private.in_room(room_id));
create policy rev_members_edit on public.rev_members for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy rev_members_leave on public.rev_members for delete to authenticated using (user_id = (select auth.uid()));

/* Rooms are made and joined only through these two functions: invite code, six seats, five rooms each */
create function public.rev_create_room(room_name text) returns public.rev_rooms language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); r public.rev_rooms;
begin
  if me is null or not exists (select 1 from public.rev_profiles p where p.id = me) then raise exception 'sign in first'; end if;
  if (select count(*) from public.rev_members m where m.user_id = me) >= 5 then raise exception 'you are already in 5 rooms'; end if;
  insert into public.rev_rooms (code, name, owner) values (upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)), left(btrim(room_name), 40), me) returning * into r;
  insert into public.rev_members (room_id, user_id) values (r.id, me);
  return r;
end $$;
create function public.rev_join_room(invite text) returns public.rev_rooms language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); r public.rev_rooms;
begin
  if me is null or not exists (select 1 from public.rev_profiles p where p.id = me) then raise exception 'sign in first'; end if;
  select * into r from public.rev_rooms x where x.code = upper(btrim(invite)) for update;
  if r.id is null then raise exception 'no room has that code'; end if;
  if exists (select 1 from public.rev_members m where m.room_id = r.id and m.user_id = me) then return r; end if;
  if (select count(*) from public.rev_members m where m.room_id = r.id) >= 6 then raise exception 'that room is full'; end if;
  if (select count(*) from public.rev_members m where m.user_id = me) >= 5 then raise exception 'you are already in 5 rooms'; end if;
  insert into public.rev_members (room_id, user_id) values (r.id, me);
  return r;
end $$;
/* A student can remove their own account and everything saved with it */
create function public.rev_delete_me() returns void language sql security definer set search_path = ''
  as $$ delete from auth.users where id = auth.uid() $$;
revoke all on function public.rev_create_room(text), public.rev_join_room(text), public.rev_delete_me() from public, anon;
grant execute on function public.rev_create_room(text), public.rev_join_room(text), public.rev_delete_me() to authenticated;
