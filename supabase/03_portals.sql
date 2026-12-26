-- Partner portal, quotes, messages, availability, notifications, photos.
-- Run once, after 01 and 02. Only adds to the database: the version of the site already online keeps working.

-- 1. New columns ------------------------------------------------------------
alter table public.venues add column geo_status text check (geo_status in ('approx', 'confirmed'));   -- approx = placed by street, not checked by a person
alter table public.spaces add column photos jsonb not null default '[]', add column rules text, add column cancellation text, add column opening_hours text;
alter table public.spaces drop constraint spaces_status_check, add constraint spaces_status_check check (status in ('draft', 'submitted', 'published', 'archived'));
alter table public.spaces drop constraint published_real_needs_source, add constraint published_real_needs_source check (status <> 'published' or record_mode = 'demo' or source_url is not null or verification = 'owner_confirmed');
alter table public.bookings add column contact_name text check (length(contact_name) <= 60), add column contact_phone text check (length(contact_phone) <= 20), add column flexible boolean not null default false,
  add column quote_amount bigint check (quote_amount > 0), add column quote_deposit bigint check (quote_deposit >= 0 and quote_deposit <= quote_amount), add column quote_note text, add column quote_expires_at timestamptz;
alter table public.bookings drop constraint bookings_state_check, add constraint bookings_state_check check (state in ('pending', 'quoted', 'confirmed', 'confirmed_demo', 'reviewed_test', 'declined', 'withdrawn'));
alter table public.bookings drop constraint bookings_request_mode_check, add constraint bookings_request_mode_check check (request_mode in ('demo', 'real', 'partner'));  -- partner = the venue's own account answers
create index on public.bookings (space_id, state);

-- 2. New tables --------------------------------------------------------------
create table public.venue_claims (
  id uuid primary key default gen_random_uuid(), venue_id text not null references public.venues on delete cascade, user_id uuid not null references auth.users on delete cascade,
  claimant_email text, message text not null check (length(message) between 10 and 500),
  state text not null default 'pending' check (state in ('pending', 'approved', 'declined')), created_at timestamptz not null default now(), decided_at timestamptz
);
create unique index one_open_claim on public.venue_claims (venue_id, user_id) where state = 'pending';
create table public.blocked_dates (space_id text not null references public.spaces on delete cascade, day date not null, primary key (space_id, day));
create table public.messages (
  id bigint generated always as identity primary key, booking_id uuid not null references public.bookings on delete cascade,
  sender_id uuid references auth.users on delete set null, sender_role text not null check (sender_role in ('customer', 'partner', 'admin')),
  body text not null check (length(body) between 1 and 1000), created_at timestamptz not null default now()
);
create index on public.messages (booking_id);
-- One row per thing a person should know. Emails, when added, read from this table too.
create table public.notifications (
  id bigint generated always as identity primary key, user_id uuid not null references auth.users on delete cascade,
  kind text not null, booking_id uuid references public.bookings on delete cascade, created_at timestamptz not null default now(), read_at timestamptz
);
create index on public.notifications (user_id) where read_at is null;

-- 3. Who may see what --------------------------------------------------------
create function public.owns_venue(p_venue_id text) returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.venues where venue_id = p_venue_id and owner_id = auth.uid()) $$;
create function public.owns_space(p_space_id text) returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.spaces s join public.venues v using (venue_id) where s.space_id = p_space_id and v.owner_id = auth.uid()) $$;
-- A venue owner never sees requests made before the venue joined: those customers were told the venue would not be contacted.
create function public.booking_role(p_id uuid) returns text language sql stable security definer set search_path = '' as $$
  select case when b.customer_id = auth.uid() then 'customer' when b.request_mode <> 'real' and v.owner_id = auth.uid() then 'partner' when public.is_admin() then 'admin' end
  from public.bookings b join public.spaces s using (space_id) join public.venues v using (venue_id) where b.id = p_id $$;

alter table public.venue_claims enable row level security; alter table public.blocked_dates enable row level security;
alter table public.messages enable row level security;     alter table public.notifications enable row level security;
revoke all on public.venue_claims, public.blocked_dates, public.messages, public.notifications from anon, authenticated;
grant select on public.blocked_dates to anon, authenticated;
grant insert, delete on public.blocked_dates to authenticated;
grant select on public.venue_claims, public.messages, public.notifications to authenticated;

create policy "own venue" on public.venues for select to authenticated using (owner_id = (select auth.uid()));
create policy "own spaces" on public.spaces for select to authenticated using (public.owns_venue(venue_id));
create policy "own claims or admin" on public.venue_claims for select to authenticated using (user_id = (select auth.uid()) or (select public.is_admin()));
create policy "blocked days are public" on public.blocked_dates for select to anon, authenticated using (true);
create policy "owner blocks days" on public.blocked_dates for insert to authenticated with check (public.owns_space(space_id));
create policy "owner frees days" on public.blocked_dates for delete to authenticated using (public.owns_space(space_id));
create policy "messages of my bookings" on public.messages for select to authenticated using (public.booking_role(booking_id) is not null);
create policy "own notifications" on public.notifications for select to authenticated using (user_id = (select auth.uid()));
drop policy "events of visible bookings" on public.booking_events;
create policy "events of my bookings" on public.booking_events for select to authenticated using (public.booking_role(booking_id) is not null);

-- 4. Internal helpers (nobody can call these directly) -----------------------
create function public.notify(p_user uuid, p_kind text, p_booking uuid) returns void language sql security definer set search_path = '' as
$$ insert into public.notifications (user_id, kind, booking_id) select p_user, p_kind, p_booking where p_user is not null $$;
create function public.notify_admins(p_kind text, p_booking uuid) returns void language sql security definer set search_path = '' as
$$ insert into public.notifications (user_id, kind, booking_id) select id, p_kind, p_booking from public.profiles where role = 'admin' $$;
create function public.log_step(p_id uuid, p_from text, p_to text, p_reason text) returns void language sql security definer set search_path = '' as
$$ insert into public.booking_events (booking_id, from_state, to_state, actor_id, reason) values (p_id, p_from, p_to, auth.uid(), p_reason) $$;
create function public.venue_owner(p_space_id text) returns uuid language sql stable security definer set search_path = '' as
$$ select v.owner_id from public.spaces s join public.venues v using (venue_id) where s.space_id = p_space_id $$;
-- Call only after locking the space row, so two confirmations cannot both pass.
create function public.slot_taken(p_space_id text, t0 timestamptz, t1 timestamptz, p_except uuid) returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.bookings where space_id = p_space_id and id <> p_except and state in ('confirmed', 'confirmed_demo') and start_at < t1 and end_at > t0)
      or exists (select 1 from public.blocked_dates where space_id = p_space_id and day = (t0 at time zone 'Asia/Ho_Chi_Minh')::date) $$;

-- 5. Customer actions --------------------------------------------------------
create function public.request_booking(p_space_id text, p_event_type text, p_date date, p_start time, p_end time, p_guests int, p_note text, p_accepted boolean, p_request_key uuid, p_name text, p_phone text, p_flexible boolean)
returns uuid language plpgsql security definer set search_path = '' as $$
declare s public.spaces; v public.venues; uid uuid := auth.uid(); t0 timestamptz; t1 timestamptz; hrs numeric; minh numeric; rate bigint; bid uuid; mode text; wknd text;
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if p_accepted is not true then raise exception 'disclosure_required'; end if;
  select id into bid from public.bookings where customer_id = uid and request_key = p_request_key;
  if found then return bid; end if;
  if (select count(*) from public.bookings where customer_id = uid and created_at > now() - interval '1 hour') >= 20 then raise exception 'too_many'; end if;
  select * into s from public.spaces where space_id = p_space_id and status = 'published';
  if not found then raise exception 'space_unavailable'; end if;
  select * into v from public.venues where venue_id = s.venue_id;
  if p_event_type is null or not p_event_type = any (s.event_types) then raise exception 'event_not_supported'; end if;
  if p_guests is null or p_guests < 1 or p_guests > s.max_capacity then raise exception 'guests_out_of_range'; end if;
  t0 := (p_date + p_start) at time zone 'Asia/Ho_Chi_Minh'; t1 := (p_date + p_end) at time zone 'Asia/Ho_Chi_Minh';
  if t0 is null or t1 is null or t1 <= t0 or t0 <= now() then raise exception 'invalid_time'; end if;
  if exists (select 1 from public.blocked_dates where space_id = s.space_id and day = p_date) then raise exception 'day_blocked'; end if;
  hrs := extract(epoch from t1 - t0) / 3600; wknd := case when extract(isodow from p_date) >= 6 then 'weekend' else 'weekday' end;
  select coalesce(max((r ->> 'min_hours')::numeric), 0), min((r ->> 'amount')::bigint) filter (where (r ->> 'headline')::boolean and r ->> 'unit' = 'hour' and coalesce(r ->> 'days', wknd) = wknd)
    into minh, rate from jsonb_array_elements(s.rates) r;
  if hrs < minh then raise exception 'below_minimum_hours'; end if;
  mode := case when s.record_mode = 'demo' then 'demo' when v.owner_id is not null then 'partner' else 'real' end;
  insert into public.bookings (customer_id, customer_email, space_id, space_name, venue_name, request_mode, event_type, guests, start_at, end_at, note, estimate, request_key, contact_name, contact_phone, flexible)
  values (uid, (select email from auth.users where id = uid), s.space_id, s.space_name, v.venue_name, mode, p_event_type, p_guests, t0, t1, left(coalesce(trim(p_note), ''), 500), round(rate * hrs), p_request_key, nullif(left(trim(p_name), 60), ''), nullif(left(trim(p_phone), 20), ''), coalesce(p_flexible, false))
  on conflict (customer_id, request_key) do nothing returning id into bid;
  if bid is null then select id into bid from public.bookings where customer_id = uid and request_key = p_request_key; return bid; end if;
  perform public.log_step(bid, null, 'pending', null);
  if v.owner_id is not null then perform public.notify(v.owner_id, 'request_new', bid); else perform public.notify_admins('request_new', bid); end if;
  return bid;
end $$;
-- The version of the site already online calls this name.
create or replace function public.create_booking(p_space_id text, p_event_type text, p_date date, p_start time, p_end time, p_guests int, p_note text, p_accepted boolean, p_request_key uuid)
returns uuid language sql security definer set search_path = '' as
$$ select public.request_booking(p_space_id, p_event_type, p_date, p_start, p_end, p_guests, p_note, p_accepted, p_request_key, null, null, false) $$;

create or replace function public.withdraw_booking(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
declare b public.bookings;
begin
  select * into b from public.bookings where id = p_id and customer_id = auth.uid() for update;
  if b.id is null or b.state not in ('pending', 'quoted') then raise exception 'not_pending'; end if;
  update public.bookings set state = 'withdrawn' where id = p_id;
  perform public.log_step(p_id, b.state, 'withdrawn', null);
  if b.request_mode <> 'real' then perform public.notify(public.venue_owner(b.space_id), 'request_withdrawn', p_id); end if;
end $$;

create function public.answer_quote(p_id uuid, p_accept boolean) returns void language plpgsql security definer set search_path = '' as $$
declare b public.bookings; st text;
begin
  select * into b from public.bookings where id = p_id and customer_id = auth.uid();
  if b.id is null then raise exception 'not_allowed'; end if;
  perform 1 from public.spaces where space_id = b.space_id for update;       -- one confirmation at a time per space
  select * into b from public.bookings where id = p_id for update;
  if b.state <> 'quoted' then raise exception 'not_pending'; end if;
  if p_accept then
    if b.quote_expires_at < now() then raise exception 'quote_expired'; end if;
    if public.slot_taken(b.space_id, b.start_at, b.end_at, b.id) then raise exception 'slot_taken'; end if;
    st := case when b.request_mode = 'demo' then 'confirmed_demo' else 'confirmed' end;
  else st := 'declined'; end if;
  update public.bookings set state = st, decision_reason = case when p_accept then null else 'Khách không chọn báo giá này' end where id = p_id;
  perform public.log_step(p_id, 'quoted', st, null);
  perform public.notify(public.venue_owner(b.space_id), case when p_accept then 'quote_accepted' else 'quote_refused' end, p_id);
end $$;

create function public.send_message(p_id uuid, p_body text) returns void language plpgsql security definer set search_path = '' as $$
declare r text := public.booking_role(p_id); b public.bookings; txt text := trim(p_body); own uuid;
begin
  if r is null then raise exception 'not_allowed'; end if;
  if txt is null or length(txt) not between 1 and 1000 then raise exception 'message_length'; end if;
  if (select count(*) from public.messages where sender_id = auth.uid() and created_at > now() - interval '10 minutes') >= 30 then raise exception 'too_many'; end if;
  select * into b from public.bookings where id = p_id; own := case when b.request_mode <> 'real' then public.venue_owner(b.space_id) end;
  insert into public.messages (booking_id, sender_id, sender_role, body) values (p_id, auth.uid(), r, txt);
  if r <> 'customer' then perform public.notify(b.customer_id, 'message', p_id); end if;
  if r <> 'partner' then if own is not null then perform public.notify(own, 'message', p_id); elsif r = 'customer' then perform public.notify_admins('message', p_id); end if; end if;
end $$;

create function public.mark_read(p_id uuid) returns void language sql security definer set search_path = '' as
$$ update public.notifications set read_at = now() where user_id = auth.uid() and read_at is null and booking_id is not distinct from p_id $$;

-- 6. Partner actions ---------------------------------------------------------
create function public.claim_venue(p_venue_id text, p_message text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if not exists (select 1 from public.venues where venue_id = p_venue_id and owner_id is null) then raise exception 'already_owned'; end if;
  if length(trim(p_message)) not between 10 and 500 then raise exception 'message_length'; end if;
  insert into public.venue_claims (venue_id, user_id, claimant_email, message) values (p_venue_id, auth.uid(), (select email from auth.users where id = auth.uid()), trim(p_message))
    on conflict do nothing;
  if not found then raise exception 'already_claimed'; end if;
  perform public.notify_admins('claim_new', null);
end $$;

create function public.save_venue(p jsonb) returns text language plpgsql security definer set search_path = '' as $$
declare vid text := nullif(p ->> 'venue_id', ''); nm text := trim(p ->> 'venue_name'); ad text := trim(p ->> 'address'); web text := nullif(trim(p ->> 'website'), ''); la float8 := (p ->> 'lat')::float8; ln float8 := (p ->> 'lng')::float8;
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if coalesce(length(nm), 0) not between 2 and 80 or coalesce(length(ad), 0) not between 5 and 200 or coalesce(length(p ->> 'about'), 0) > 1000 then raise exception 'invalid_fields'; end if;
  if (p ->> 'area') is null or not (p ->> 'area') = any (array['q1', 'q3', 'q4', 'q7', 'q10', 'q12', 'pn', 'tp', 'td', 'thuduc']) then raise exception 'invalid_fields'; end if;
  if web is not null and web !~ '^https?://[^\s]+$' then raise exception 'invalid_fields'; end if;
  if (la is null) <> (ln is null) or la not between 10.3 and 11.2 or ln not between 106.3 and 107.1 then raise exception 'outside_city'; end if;
  if vid is null then
    if (select count(*) from public.venues where owner_id = auth.uid()) >= 10 then raise exception 'too_many'; end if;
    vid := 'p' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
    insert into public.venues (venue_id, venue_name, area, address, about, website, parking, lat, lng, geo_status, owner_id, record_mode)
      values (vid, nm, p ->> 'area', ad, p ->> 'about', web, coalesce((p ->> 'parking')::boolean, false), la, ln, case when la is not null then 'confirmed' end, auth.uid(), 'real');
  else
    if not (public.owns_venue(vid) or public.is_admin()) then raise exception 'not_allowed'; end if;
    update public.venues set venue_name = nm, area = p ->> 'area', address = ad, about = p ->> 'about', website = web, parking = coalesce((p ->> 'parking')::boolean, false),
      lat = coalesce(la, lat), lng = coalesce(ln, lng), geo_status = case when la is not null then 'confirmed' else geo_status end where venue_id = vid;
    if not found then raise exception 'not_allowed'; end if;
  end if;
  return vid;
end $$;

create function public.save_space(p jsonb) returns text language plpgsql security definer set search_path = '' as $$
declare sid text := nullif(p ->> 'space_id', ''); old public.spaces; adm boolean := public.is_admin(); own boolean; vid text := p ->> 'venue_id'; st text; rt jsonb; ph bigint := (p ->> 'price_hour')::bigint; pw bigint := (p ->> 'price_weekend')::bigint;
  am text[] := array(select jsonb_array_elements_text(coalesce(p -> 'amenities', '[]'))); ev text[] := array(select jsonb_array_elements_text(coalesce(p -> 'event_types', '[]')));
begin
  if auth.uid() is null then raise exception 'not_signed_in'; end if;
  if sid is not null then select * into old from public.spaces where space_id = sid for update; if not found then raise exception 'not_allowed'; end if; vid := old.venue_id; end if;
  own := public.owns_venue(vid); if not (own or adm) then raise exception 'not_allowed'; end if;
  if coalesce(length(trim(p ->> 'space_name')), 0) not between 2 and 80 or coalesce(length(p ->> 'description'), 0) > 1500 or greatest(length(p ->> 'rules'), length(p ->> 'cancellation'), length(p ->> 'opening_hours')) > 1000 then raise exception 'invalid_fields'; end if;
  if not am <@ array['wifi', 'ac', 'projector', 'screen', 'whiteboard', 'microphone', 'pa', 'stage', 'tables_chairs', 'natural_light', 'wheelchair', 'catering', 'own_catering', 'support'] then raise exception 'invalid_fields'; end if;
  if exists (select 1 from jsonb_each(coalesce(p -> 'layouts', '{}')) l where l.key not in ('Rạp hát', 'Lớp học', 'Bàn họp', 'Chữ U', 'Bàn tiệc', 'Đứng') or jsonb_typeof(l.value) <> 'number' or (l.value)::numeric not between 1 and 5000) then raise exception 'invalid_fields'; end if;
  if jsonb_array_length(coalesce(p -> 'photos', '[]')) > 12 or exists (select 1 from jsonb_array_elements_text(coalesce(p -> 'photos', '[]')) u where u !~ '^https://[a-z0-9]+\.supabase\.co/storage/v1/object/public/space-photos/[A-Za-z0-9/_.-]+$') then raise exception 'invalid_photos'; end if;
  if ph is not null then
    if ph not between 10000 and 100000000 or coalesce(pw, ph) not between 10000 and 100000000 then raise exception 'invalid_price'; end if;
    rt := jsonb_build_array(jsonb_build_object('amount', ph, 'unit', 'hour', 'label', case when pw is null then 'Giá theo giờ' else 'Ngày thường' end, 'days', case when pw is not null then 'weekday' end, 'headline', true, 'min_hours', (p ->> 'min_hours')::numeric, 'vat', (p ->> 'vat')::boolean));
    if pw is not null then rt := rt || jsonb_build_array(jsonb_build_object('amount', pw, 'unit', 'hour', 'label', 'Cuối tuần', 'days', 'weekend', 'headline', true, 'min_hours', (p ->> 'min_hours')::numeric, 'vat', (p ->> 'vat')::boolean)); end if;
  elsif (p ->> 'quote_only')::boolean then rt := '[]'; else rt := coalesce(old.rates, '[]'); end if;
  -- owners cannot publish: a new or hidden space waits for an admin
  st := case when old.status = 'published' then 'published' when (p ->> 'submit')::boolean then case when adm then 'published' else 'submitted' end else coalesce(old.status, 'draft') end;
  if sid is null then
    if (select count(*) from public.spaces where venue_id = vid) >= 40 then raise exception 'too_many'; end if;
    sid := 'p' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 10);
    insert into public.spaces (space_id, venue_id, space_name, space_type, event_types, record_mode) values (sid, vid, trim(p ->> 'space_name'), p ->> 'space_type', '{}', (select record_mode from public.venues where venue_id = vid));
  end if;
  update public.spaces set space_name = trim(p ->> 'space_name'), space_type = p ->> 'space_type', event_types = ev, max_capacity = (p ->> 'max_capacity')::int, layouts = coalesce(p -> 'layouts', '{}'), floor_area = (p ->> 'floor_area')::numeric,
    amenities = am, description = p ->> 'description', rules = nullif(trim(p ->> 'rules'), ''), cancellation = nullif(trim(p ->> 'cancellation'), ''), opening_hours = nullif(trim(p ->> 'opening_hours'), ''),
    photos = coalesce(p -> 'photos', '[]'), rates = rt, quote_note = case when rt = '[]' then coalesce(quote_note, 'Địa điểm báo giá theo từng yêu cầu.') end, status = st,
    verification = case when own and record_mode = 'real' then 'owner_confirmed' else verification end, verified_date = case when own and record_mode = 'real' then (now() at time zone 'Asia/Ho_Chi_Minh')::date else verified_date end
    where space_id = sid;
  if st = 'submitted' and old.status is distinct from 'submitted' then perform public.notify_admins('space_submitted', null); end if;
  return sid;
end $$;

create or replace function public.set_space_status(p_space_id text, p_status text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not (public.is_admin() or (public.owns_space(p_space_id) and p_status in ('archived', 'submitted'))) then raise exception 'not_allowed'; end if;
  update public.spaces set status = p_status where space_id = p_space_id;
  if not found then raise exception 'space_unavailable'; end if;
  if p_status = 'published' then perform public.notify(public.venue_owner(p_space_id), 'space_published', null); end if;
  if p_status = 'submitted' then perform public.notify_admins('space_submitted', null); end if;
end $$;

create function public.send_quote(p_id uuid, p_amount bigint, p_deposit bigint, p_note text, p_days int) returns void language plpgsql security definer set search_path = '' as $$
declare b public.bookings;
begin
  if public.booking_role(p_id) is distinct from 'partner' and not exists (select 1 from public.bookings x where x.id = p_id and x.request_mode <> 'real' and public.owns_space(x.space_id)) then raise exception 'not_allowed'; end if;
  select * into b from public.bookings where id = p_id for update;
  if b.state not in ('pending', 'quoted') then raise exception 'not_pending'; end if;
  if p_amount is null or p_amount not between 10000 and 10000000000 or coalesce(p_deposit, 0) not between 0 and p_amount then raise exception 'invalid_price'; end if;
  if p_days is null or p_days not between 1 and 30 then raise exception 'invalid_fields'; end if;
  if public.slot_taken(b.space_id, b.start_at, b.end_at, b.id) then raise exception 'slot_taken'; end if;
  update public.bookings set state = 'quoted', quote_amount = p_amount, quote_deposit = coalesce(p_deposit, 0), quote_note = nullif(left(trim(p_note), 500), ''), quote_expires_at = least(now() + make_interval(days => p_days), b.start_at) where id = p_id;
  perform public.log_step(p_id, b.state, 'quoted', p_amount::text);
  perform public.notify(b.customer_id, 'quote_new', p_id);
end $$;

-- Requests for my venues. Contact details appear only once the booking is confirmed.
create function public.partner_inbox() returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(to_jsonb(b) - array['customer_id', 'customer_email', 'contact_phone', 'request_key', 'disclosure_accepted_at']
    || case when b.state in ('confirmed', 'confirmed_demo') then jsonb_build_object('customer_email', b.customer_email, 'contact_phone', b.contact_phone) else '{}' end order by b.created_at desc), '[]')
  from public.bookings b join public.spaces s using (space_id) join public.venues v using (venue_id) where v.owner_id = auth.uid() and b.request_mode <> 'real' $$;

-- 7. Deciding: the venue for partner requests, an admin for the rest ----------
create or replace function public.decide_booking(p_id uuid, p_approve boolean, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
declare b public.bookings; st text; why text := nullif(left(trim(p_reason), 300), ''); adm boolean := public.is_admin(); own boolean;
begin
  select * into b from public.bookings where id = p_id;
  own := b.id is not null and b.request_mode <> 'real' and public.owns_space(b.space_id);
  if not (adm or own) then raise exception 'not_allowed'; end if;
  perform 1 from public.spaces where space_id = b.space_id for update;
  select * into b from public.bookings where id = p_id for update;
  if b.id is null or b.state not in ('pending', 'quoted') then raise exception 'not_pending'; end if;
  if p_approve is true then
    if not adm or b.request_mode = 'partner' or b.state <> 'pending' then raise exception 'quote_first'; end if;   -- partner bookings are confirmed by the customer accepting a quote
    st := case when b.request_mode = 'demo' then 'confirmed_demo' else 'reviewed_test' end;
    if st = 'confirmed_demo' and public.slot_taken(b.space_id, b.start_at, b.end_at, b.id) then raise exception 'slot_taken'; end if;
  else st := 'declined'; end if;
  update public.bookings set state = st, decision_reason = why where id = p_id;
  perform public.log_step(p_id, b.state, st, why);
  perform public.notify(b.customer_id, 'request_' || st, p_id);
end $$;

create function public.decide_claim(p_id uuid, p_approve boolean) returns void language plpgsql security definer set search_path = '' as $$
declare c public.venue_claims;
begin
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  select * into c from public.venue_claims where id = p_id and state = 'pending' for update;
  if c.id is null then raise exception 'not_pending'; end if;
  if p_approve then
    update public.venues set owner_id = c.user_id where venue_id = c.venue_id and owner_id is null;
    if not found then raise exception 'already_owned'; end if;
    update public.venue_claims set state = 'declined', decided_at = now() where venue_id = c.venue_id and state = 'pending' and id <> p_id;
  end if;
  update public.venue_claims set state = case when p_approve then 'approved' else 'declined' end, decided_at = now() where id = p_id;
  perform public.notify(c.user_id, case when p_approve then 'claim_approved' else 'claim_declined' end, null);
end $$;

-- 8. Photos: partners and admins upload into their own folder; everyone can view
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('space-photos', 'space-photos', true, 5242880, array['image/jpeg', 'image/png', 'image/webp']) on conflict (id) do nothing;
create policy "partners add photos" on storage.objects for insert to authenticated with check (bucket_id = 'space-photos' and (storage.foldername(name))[1] = (select auth.uid())::text and ((select public.is_admin()) or exists (select 1 from public.venues where owner_id = (select auth.uid()))));

-- 9. Only what the site needs can be called ----------------------------------
revoke execute on function public.owns_venue(text), public.owns_space(text), public.booking_role(uuid), public.notify(uuid, text, uuid), public.notify_admins(text, uuid), public.log_step(uuid, text, text, text), public.venue_owner(text), public.slot_taken(text, timestamptz, timestamptz, uuid),
  public.request_booking(text, text, date, time, time, int, text, boolean, uuid, text, text, boolean), public.answer_quote(uuid, boolean), public.send_message(uuid, text), public.mark_read(uuid), public.claim_venue(text, text), public.save_venue(jsonb), public.save_space(jsonb), public.send_quote(uuid, bigint, bigint, text, int), public.partner_inbox(), public.decide_claim(uuid, boolean) from public, anon, authenticated;
grant execute on function public.owns_venue(text), public.owns_space(text), public.booking_role(uuid),
  public.request_booking(text, text, date, time, time, int, text, boolean, uuid, text, text, boolean), public.answer_quote(uuid, boolean), public.send_message(uuid, text), public.mark_read(uuid), public.claim_venue(text, text), public.save_venue(jsonb), public.save_space(jsonb), public.send_quote(uuid, bigint, bigint, text, int), public.partner_inbox(), public.decide_claim(uuid, boolean) to authenticated;
