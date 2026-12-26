-- Sảnh pilot database. Paste into Supabase > SQL Editor and run once, then run 02_data.sql.
-- Rule of thumb: visitors read published listings; signed-in customers read only their own rows;
-- every booking change goes through a function below, so the browser can never set a state, owner or price.

create table public.profiles (
  id uuid primary key references auth.users on delete cascade,
  role text not null default 'customer' check (role in ('customer', 'admin')),
  created_at timestamptz not null default now()
);
create table public.venues (
  venue_id text primary key, venue_name text not null, area text not null, address text not null, ward text, about text, website text,
  parking boolean not null default false, lat double precision, lng double precision,
  owner_id uuid references auth.users,           -- empty until a venue owner portal exists
  record_mode text not null check (record_mode in ('demo', 'real'))
);
create table public.spaces (
  space_id text primary key, venue_id text not null references public.venues, space_name text not null,
  space_type text not null check (space_type in ('meeting_room', 'workshop_space', 'studio')),
  event_types text[] not null check (event_types <@ array['meeting', 'workshop', 'training', 'photo_shoot', 'filming']),
  max_capacity int check (max_capacity > 0), capacity_note text, layouts jsonb not null default '{}', floor_area numeric,
  rates jsonb not null default '[]', quote_note text, amenities text[] not null default '{}', description text, image text,
  status text not null default 'draft' check (status in ('draft', 'published', 'archived')),
  featured boolean not null default false, record_mode text not null check (record_mode in ('demo', 'real')),
  verification text, verified_date date, source_url text,
  constraint published_needs_capacity check (status <> 'published' or max_capacity is not null),
  constraint published_needs_event check (status <> 'published' or cardinality(event_types) > 0),
  constraint published_real_needs_source check (status <> 'published' or record_mode = 'demo' or source_url is not null)
);
create index on public.spaces (venue_id);
create table public.favourites (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  space_id text not null references public.spaces, created_at timestamptz not null default now(),
  primary key (user_id, space_id)
);
create table public.bookings (
  id uuid primary key default gen_random_uuid(),
  reference text not null unique default 'SR-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8)),
  customer_id uuid not null references auth.users on delete cascade, customer_email text,
  space_id text not null references public.spaces, space_name text not null, venue_name text not null,
  request_mode text not null check (request_mode in ('demo', 'real')),
  event_type text not null, guests int not null check (guests > 0),
  start_at timestamptz not null, end_at timestamptz not null check (end_at > start_at),
  note text not null default '' check (length(note) <= 500), estimate bigint,
  state text not null default 'pending' check (state in ('pending', 'confirmed_demo', 'reviewed_test', 'declined', 'withdrawn')),
  decision_reason text, disclosure_accepted_at timestamptz not null default now(),
  request_key uuid not null, created_at timestamptz not null default now(),
  unique (customer_id, request_key)
);
create table public.booking_events (
  id bigint generated always as identity primary key, booking_id uuid not null references public.bookings on delete cascade,
  from_state text, to_state text not null, actor_id uuid, reason text, created_at timestamptz not null default now()
);
create index on public.booking_events (booking_id);

-- helpers -------------------------------------------------------------------
create function public.is_admin() returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin') $$;

create function public.new_profile() returns trigger language plpgsql security definer set search_path = '' as
$$ begin insert into public.profiles (id) values (new.id) on conflict do nothing; return new; end $$;
create trigger on_signup after insert on auth.users for each row execute function public.new_profile();

-- customer actions ----------------------------------------------------------
create function public.create_booking(p_space_id text, p_event_type text, p_date date, p_start time, p_end time, p_guests int, p_note text, p_accepted boolean, p_request_key uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare s public.spaces; v text; uid uuid := auth.uid(); t0 timestamptz; t1 timestamptz; hrs numeric; minh numeric; rate bigint; bid uuid;
begin
  if uid is null then raise exception 'not_signed_in'; end if;
  if p_accepted is not true then raise exception 'disclosure_required'; end if;
  select id into bid from public.bookings where customer_id = uid and request_key = p_request_key;
  if found then return bid; end if;                                  -- a double click or retry is the same request
  select * into s from public.spaces where space_id = p_space_id and status = 'published';
  if not found then raise exception 'space_unavailable'; end if;
  if p_event_type is null or not p_event_type = any (s.event_types) then raise exception 'event_not_supported'; end if;
  if p_guests is null or p_guests < 1 or p_guests > s.max_capacity then raise exception 'guests_out_of_range'; end if;
  t0 := (p_date + p_start) at time zone 'Asia/Ho_Chi_Minh'; t1 := (p_date + p_end) at time zone 'Asia/Ho_Chi_Minh';
  if t0 is null or t1 is null or t1 <= t0 or t0 <= now() then raise exception 'invalid_time'; end if;
  hrs := extract(epoch from t1 - t0) / 3600;
  select coalesce(max((r ->> 'min_hours')::numeric), 0), min((r ->> 'amount')::bigint) filter (where (r ->> 'headline')::boolean and r ->> 'unit' = 'hour')
    into minh, rate from jsonb_array_elements(s.rates) r;
  if hrs < minh then raise exception 'below_minimum_hours'; end if;
  select venue_name into v from public.venues where venue_id = s.venue_id;
  insert into public.bookings (customer_id, customer_email, space_id, space_name, venue_name, request_mode, event_type, guests, start_at, end_at, note, estimate, request_key)
  values (uid, (select email from auth.users where id = uid), s.space_id, s.space_name, v, s.record_mode, p_event_type, p_guests, t0, t1, left(coalesce(trim(p_note), ''), 500), round(rate * hrs), p_request_key)
  on conflict (customer_id, request_key) do nothing returning id into bid;
  if bid is null then select id into bid from public.bookings where customer_id = uid and request_key = p_request_key; return bid; end if;
  insert into public.booking_events (booking_id, to_state, actor_id) values (bid, 'pending', uid);
  return bid;
end $$;

create function public.withdraw_booking(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.bookings set state = 'withdrawn' where id = p_id and customer_id = auth.uid() and state = 'pending';
  if not found then raise exception 'not_pending'; end if;
  insert into public.booking_events (booking_id, from_state, to_state, actor_id) values (p_id, 'pending', 'withdrawn', auth.uid());
end $$;

-- admin actions -------------------------------------------------------------
create function public.decide_booking(p_id uuid, p_approve boolean, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
declare st text; why text := nullif(left(trim(p_reason), 300), '');
begin
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  -- real listings can only be marked "reviewed": no venue has agreed to anything in this pilot
  update public.bookings set decision_reason = why, state = case when p_approve is not true then 'declined' when request_mode = 'demo' then 'confirmed_demo' else 'reviewed_test' end
    where id = p_id and state = 'pending' returning state into st;
  if not found then raise exception 'not_pending'; end if;
  insert into public.booking_events (booking_id, from_state, to_state, actor_id, reason) values (p_id, 'pending', st, auth.uid(), why);
end $$;

create function public.set_space_status(p_space_id text, p_status text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'not_allowed'; end if;
  update public.spaces set status = p_status where space_id = p_space_id;
  if not found then raise exception 'space_unavailable'; end if;
end $$;

-- access rules --------------------------------------------------------------
alter table public.profiles enable row level security;       alter table public.venues enable row level security;
alter table public.spaces enable row level security;         alter table public.favourites enable row level security;
alter table public.bookings enable row level security;       alter table public.booking_events enable row level security;

revoke all on public.profiles, public.venues, public.spaces, public.favourites, public.bookings, public.booking_events from anon, authenticated;
grant select on public.venues, public.spaces to anon, authenticated;
grant select on public.profiles, public.bookings, public.booking_events to authenticated;
grant select, insert, delete on public.favourites to authenticated;

create policy "own profile" on public.profiles for select to authenticated using (id = (select auth.uid()));
create policy "published spaces" on public.spaces for select to anon, authenticated using (status = 'published' or (select public.is_admin()));
create policy "venues with a published space" on public.venues for select to anon, authenticated using ((select public.is_admin()) or exists (select 1 from public.spaces s where s.venue_id = venues.venue_id and s.status = 'published'));
create policy "own favourites" on public.favourites for all to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "own bookings or admin" on public.bookings for select to authenticated using (customer_id = (select auth.uid()) or (select public.is_admin()));
create policy "events of visible bookings" on public.booking_events for select to authenticated using (exists (select 1 from public.bookings b where b.id = booking_id));

revoke execute on function public.is_admin(), public.new_profile(), public.create_booking(text, text, date, time, time, int, text, boolean, uuid), public.withdraw_booking(uuid), public.decide_booking(uuid, boolean, text), public.set_space_status(text, text) from public, anon, authenticated;
grant execute on function public.is_admin() to anon, authenticated;
grant execute on function public.create_booking(text, text, date, time, time, int, text, boolean, uuid), public.withdraw_booking(uuid), public.decide_booking(uuid, boolean, text), public.set_space_status(text, text) to authenticated;
