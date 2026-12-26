-- Every listed venue takes requests, even before its rooms, capacity and prices are known. Run once, after 06.
-- Such a venue gets one space with status 'open'. The version of the site already online only shows 'published' spaces, so it is not affected.
alter table public.spaces drop constraint spaces_status_check, add constraint spaces_status_check check (status in ('draft', 'submitted', 'published', 'archived', 'open'));
alter table public.spaces alter column space_type drop not null;   -- unknown for many scouted venues
create policy "open spaces" on public.spaces for select to anon, authenticated using (status = 'open');

insert into public.spaces (space_id, venue_id, space_name, space_type, event_types, status, record_mode, source_url, verified_date)
select 'o' || venue_id, venue_id, venue_name, case category when 'coworking' then 'meeting_room' when 'studio' then 'studio' when 'garden' then 'workshop_space' end, '{}', case when listed then 'open' else 'archived' end, 'real', source_url, checked_on
from public.venues where evidence is not null
on conflict (space_id) do nothing;
update public.venues set category = 'hotel' where venue_id in ('v018', 'v019', 'v020');

-- Showing or hiding a scouted venue also shows or hides its open space.
create or replace function public.set_venue_listed(p_venue_id text, p_on boolean) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  update public.venues set listed = p_on, evidence = case when p_on and evidence = 'unchecked' then 'listed' else evidence end,
    checked_on = case when p_on then (now() at time zone 'Asia/Ho_Chi_Minh')::date else checked_on end where venue_id = p_venue_id;
  if not found then raise exception 'not_allowed'; end if;
  update public.spaces set status = case when p_on then 'open' else 'archived' end where space_id = 'o' || p_venue_id and status in ('open', 'archived');
end $$;

-- request_booking: accepts open spaces. When the venue's event types are unknown, any known type may be asked for.
do $do$
declare a text := pg_get_functiondef('public.request_booking(text,text,date,time,time,int,text,boolean,uuid,text,text,boolean)'::regprocedure); b text;
begin
  b := replace(a, $q$space_id = p_space_id and status = 'published'$q$, $q$space_id = p_space_id and status in ('published', 'open')$q$);
  b := replace(b, $q$not p_event_type = any (s.event_types)$q$, $q$not p_event_type = any (case when s.status = 'open' and s.event_types = '{}' then array['meeting', 'workshop', 'training', 'seminar', 'photo_shoot', 'filming'] else s.event_types end)$q$);
  b := replace(b, $q$p_guests > s.max_capacity$q$, $q$p_guests > coalesce(s.max_capacity, 5000)$q$);
  if position($q$in ('published', 'open')$q$ in b) = 0 or position('coalesce(s.max_capacity, 5000)' in b) = 0 or position($q$s.event_types = '{}'$q$ in b) = 0 then raise exception 'request_booking is not the version from 03'; end if;
  execute b;
end $do$;
