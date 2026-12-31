/* The person who starts a shared round picks both the study and break length */
alter table public.rev_rooms add column break_min int not null default 5;
drop function public.rev_start_round(uuid, int);
create function public.rev_start_round(room uuid, minutes int, rest int default 5) returns timestamptz language plpgsql security definer set search_path = '' as $$
declare ends timestamptz;
begin
  if auth.uid() is null or not rev_private.in_room(room) then raise exception 'join the room first'; end if;
  if minutes is null or minutes < 5 or minutes > 90 or rest is null or rest < 1 or rest > 30 then raise exception 'pick 5 to 90 minutes of study and 1 to 30 of break'; end if;
  update public.rev_rooms r set round_ends = now() + make_interval(mins => minutes), break_min = rest where r.id = room and (r.round_ends is null or r.round_ends < now());
  select r.round_ends into ends from public.rev_rooms r where r.id = room;
  return ends;
end $$;
revoke all on function public.rev_start_round(uuid, int, int) from public, anon;
grant execute on function public.rev_start_round(uuid, int, int) to authenticated;
/* Public rooms: a student's own round can now run up to 90 minutes */
create or replace function public.rev_public_beat(spot text, until timestamptz default null, mood text default null) returns void language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); t timestamptz := case when until > now() then least(until, now() + interval '2 hours') end;
begin
  if me is null or not exists (select 1 from public.rev_profiles p where p.id = me) then raise exception 'sign in first'; end if;
  insert into public.rev_public as x (user_id, place, focus_until, emote, emote_at) values (me, spot, t, mood, case when mood is not null then now() end)
  on conflict (user_id) do update set place = excluded.place, focus_until = excluded.focus_until, seen_at = now(),
    emote = coalesce(excluded.emote, x.emote), emote_at = coalesce(excluded.emote_at, x.emote_at);
end $$;
