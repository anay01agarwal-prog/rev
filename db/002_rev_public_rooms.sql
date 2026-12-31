/* A shared timer for private rooms: any member starts a round everyone can join */
alter table public.rev_rooms add column round_ends timestamptz;
create function public.rev_start_round(room uuid, minutes int) returns timestamptz language plpgsql security definer set search_path = '' as $$
declare ends timestamptz;
begin
  if auth.uid() is null or not rev_private.in_room(room) then raise exception 'join the room first'; end if;
  if minutes is null or minutes not in (15, 25, 50) then raise exception 'pick 15, 25 or 50 minutes'; end if;
  update public.rev_rooms r set round_ends = now() + make_interval(mins => minutes) where r.id = room and (r.round_ends is null or r.round_ends < now());
  select r.round_ends into ends from public.rev_rooms r where r.id = room;
  return ends;
end $$;

/* Public rooms at city spots. Nobody can read the table: students only see a made-up daily nickname, a timer and a preset emote */
create table public.rev_public (
  user_id uuid primary key references public.rev_profiles(id) on delete cascade,
  place text not null check (place in ('cafe','library','books','store','park','home','beach','airport','owl','sky','tea','trattoria','cafecito','science','planetarium','campus','union','boathouse','lighthouse')),
  focus_until timestamptz,
  seen_at timestamptz not null default now(),
  emote text check (emote in ('hey','locked','nice','luck','break')),
  emote_at timestamptz
);
alter table public.rev_public enable row level security;
revoke all on public.rev_public from public, anon, authenticated;

create function rev_private.alias(u uuid) returns text language sql stable set search_path = '' as $$
  select (array['Swift','Calm','Bright','Lucky','Bold','Quiet','Sunny','Clever','Turbo','Neon','Chill','Sharp','Rapid','Cosmic','Coral','Mint'])[1 + get_byte(h, 0) % 16]
    || ' ' || (array['Otter','Falcon','Panda','Gecko','Dolphin','Fox','Heron','Koala','Manatee','Owl','Tiger','Turtle','Lynx','Pelican','Rocket','Comet'])[1 + get_byte(h, 1) % 16]
    || ' ' || (10 + get_byte(h, 2) % 90)
  from (select decode(md5(u::text || current_date::text), 'hex') as h) x $$;

create function public.rev_public_beat(spot text, until timestamptz default null, mood text default null) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); t timestamptz := case when until > now() then least(until, now() + interval '1 hour') end;
begin
  if me is null or not exists (select 1 from public.rev_profiles p where p.id = me) then raise exception 'sign in first'; end if;
  insert into public.rev_public as x (user_id, place, focus_until, emote, emote_at) values (me, spot, t, mood, case when mood is not null then now() end)
  on conflict (user_id) do update set place = excluded.place, focus_until = excluded.focus_until, seen_at = now(),
    emote = coalesce(excluded.emote, x.emote), emote_at = coalesce(excluded.emote_at, x.emote_at);
end $$;
create function public.rev_public_leave() returns void language sql security definer set search_path = ''
  as $$ delete from public.rev_public where user_id = auth.uid() $$;
create function public.rev_public_room(spot text) returns table (nickname text, focus_until timestamptz, emote text, me boolean) language sql stable security definer set search_path = '' as $$
  select rev_private.alias(p.user_id), p.focus_until, case when p.emote_at > now() - interval '30 seconds' then p.emote end, p.user_id = auth.uid()
  from public.rev_public p where auth.uid() is not null and p.place = spot and p.seen_at > now() - interval '70 seconds'
  order by (p.user_id = auth.uid()) desc, p.seen_at desc limit 40 $$;
create function public.rev_public_counts() returns table (place text, people bigint) language sql stable security definer set search_path = '' as $$
  select p.place, count(*) from public.rev_public p where auth.uid() is not null and p.seen_at > now() - interval '70 seconds' group by p.place $$;

revoke all on function public.rev_start_round(uuid, int), public.rev_public_beat(text, timestamptz, text), public.rev_public_leave(), public.rev_public_room(text), public.rev_public_counts() from public, anon;
grant execute on function public.rev_start_round(uuid, int), public.rev_public_beat(text, timestamptz, text), public.rev_public_leave(), public.rev_public_room(text), public.rev_public_counts() to authenticated;
