-- Venues found by scouting: a place can be listed before its rooms, capacity and prices are known.
-- Run 05 then 06, once each, after 04. Only adds to the database: the version of the site already online keeps working and does not show these venues.
alter table public.venues
  add column listed boolean not null default false,             -- shown to visitors even without a published room
  add column category text check (category in ('coworking', 'cafe', 'event_centre', 'hotel', 'studio', 'art', 'garden')),
  add column hire text check (hire in ('yes', 'unknown')),      -- unknown = no source says the place can be hired
  add column evidence text check (evidence in ('direct', 'listed', 'unchecked')), -- direct = the place's own page or an event in 2026, listed = named in a 2026 list
  add column evidence_note text, add column source_url text, add column checked_on date,
  add column photo jsonb check (photo is null or photo ?& array['url', 'credit', 'license', 'page']); -- openly licensed photo of the building
create policy "listed venues" on public.venues for select to anon, authenticated using (listed);

create function public.set_venue_listed(p_venue_id text, p_on boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  update public.venues set listed = p_on, evidence = case when p_on and evidence = 'unchecked' then 'listed' else evidence end,
    checked_on = case when p_on then (now() at time zone 'Asia/Ho_Chi_Minh')::date else checked_on end where venue_id = p_venue_id;
  if not found then raise exception 'not_allowed'; end if;
end $$;
revoke execute on function public.set_venue_listed(text, boolean) from public, anon, authenticated;
grant execute on function public.set_venue_listed(text, boolean) to authenticated;

-- save_venue: every area of the city. save_space: also accept photos kept in public/photos. Nothing else in them changes.
do $do$
declare v text := pg_get_functiondef('public.save_venue(jsonb)'::regprocedure); s text := pg_get_functiondef('public.save_space(jsonb)'::regprocedure); v2 text; s2 text;
begin
  v2 := replace(v, $a$array['q1', 'q3', 'q4', 'q7', 'q10', 'q12', 'pn', 'tp', 'td', 'thuduc']$a$, $a$array['q1', 'q2', 'q3', 'q4', 'q5', 'q6', 'q7', 'q8', 'q10', 'q11', 'q12', 'bt', 'gv', 'pn', 'tb', 'tp', 'btan', 'td', 'thuduc', 'nb', 'bc', 'cc']$a$);
  s2 := replace(s, $a$/space-photos/[A-Za-z0-9/_.-]+$'$a$, $a$/space-photos/[A-Za-z0-9/_.-]+$' and u !~ '^photos/[a-z0-9-]+\.jpg$'$a$);
  if v2 = v or s2 = s then raise exception 'save_venue or save_space is not the version from 03'; end if;
  execute v2; execute s2;
end $do$;
