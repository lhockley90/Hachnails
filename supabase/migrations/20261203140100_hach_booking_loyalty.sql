-- Nails by Hach: calendar auto-booking + Hach Stars loyalty scheme.
-- Visitors see free times and book instantly. The database refuses overlapping appointments,
-- so two people can never take the same slot. Completed visits earn stars automatically.

-- ---------- settings (one row) ----------
create table if not exists public.hach_settings (
  id int primary key default 1 check (id = 1),
  booking_open boolean not null default true,
  slot_step_mins int not null default 30 check (slot_step_mins between 10 and 120),
  buffer_mins int not null default 15 check (buffer_mins between 0 and 120),
  min_notice_hours int not null default 24 check (min_notice_hours between 0 and 336),
  max_days_ahead int not null default 60 check (max_days_ahead between 7 and 365),
  patch_test_hours int not null default 72 check (patch_test_hours between 48 and 336),
  cancel_notice_hours int not null default 24 check (cancel_notice_hours between 0 and 168),
  stars_needed int not null default 6 check (stars_needed between 2 and 50),
  reward_text text not null default '£10 off your next set' check (char_length(reward_text) <= 120),
  referral_stars int not null default 2 check (referral_stars between 0 and 10),
  calendar_key text not null default (replace(gen_random_uuid()::text, '-', '')),
  updated_at timestamptz not null default now()
);
insert into public.hach_settings (id) values (1) on conflict (id) do nothing;

-- ---------- working hours (several windows per day allowed) ----------
create table if not exists public.hach_availability (
  id uuid primary key default gen_random_uuid(),
  weekday smallint not null check (weekday between 0 and 6), -- 0 = Sunday
  start_time time not null,
  end_time time not null,
  check (end_time > start_time)
);

-- ---------- holidays, breaks, blocked time ----------
create table if not exists public.hach_time_off (
  id uuid primary key default gen_random_uuid(),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  note text check (note is null or char_length(note) <= 120),
  check (ends_at > starts_at)
);

-- ---------- inbox: an enquiry stays "new" for Rachel until she has opened it ----------
alter table public.hach_requests add column if not exists seen_at timestamptz;

-- ---------- services: which ones can be booked straight into the diary ----------
alter table public.hach_services add column if not exists online_booking boolean not null default true;
update public.hach_services set online_booking = false where slug = 'custom-design' or category = 'addon';

-- ---------- clients: loyalty + referral + personal card link ----------
alter table public.hach_clients add column if not exists stars int not null default 0;
alter table public.hach_clients add column if not exists stars_lifetime int not null default 0;
alter table public.hach_clients add column if not exists rewards_redeemed int not null default 0;
alter table public.hach_clients add column if not exists card_token text;
alter table public.hach_clients add column if not exists referral_code text;
alter table public.hach_clients add column if not exists referred_by uuid references public.hach_clients(id) on delete set null;
update public.hach_clients set card_token = replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '') where card_token is null;
alter table public.hach_clients alter column card_token set default (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''));
alter table public.hach_clients alter column card_token set not null;
create unique index if not exists hach_clients_card_idx on public.hach_clients(card_token);
create unique index if not exists hach_clients_referral_idx on public.hach_clients(referral_code);
do $$ begin
  alter table public.hach_clients add constraint hach_stars_ok check (stars >= 0 and stars_lifetime >= 0 and rewards_redeemed >= 0);
exception when duplicate_object then null; end $$;

create or replace function public.hach_client_codes() returns trigger language plpgsql set search_path = public as $$
declare v_base text; v_code text; i int := 0;
begin
  if new.referral_code is null then
    v_base := upper(left(regexp_replace(split_part(btrim(new.full_name), ' ', 1), '[^A-Za-z]', '', 'g'), 8));
    if v_base = '' then v_base := 'HACH'; end if;
    loop
      v_code := v_base || '-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 4));
      exit when not exists (select 1 from public.hach_clients where referral_code = v_code) or i > 20;
      i := i + 1;
    end loop;
    new.referral_code := v_code;
  end if;
  return new;
end $$;
drop trigger if exists hach_clients_codes on public.hach_clients;
create trigger hach_clients_codes before insert or update of full_name on public.hach_clients
  for each row when (new.referral_code is null) execute function public.hach_client_codes();
update public.hach_clients set full_name = full_name where referral_code is null;

-- ---------- appointments (the diary) ----------
create table if not exists public.hach_appointments (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  client_id uuid not null references public.hach_clients(id) on delete cascade,
  request_id uuid references public.hach_requests(id) on delete set null,
  service_slug text references public.hach_services(slug) on delete set null,
  title text check (title is null or char_length(title) <= 80),
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  blocks_until timestamptz not null,
  status text not null default 'booked' check (status in ('booked', 'completed', 'cancelled', 'no_show')),
  source text not null default 'online' check (source in ('online', 'manual')),
  price_pence int check (price_pence is null or price_pence between 0 and 500000),
  note text check (note is null or char_length(note) <= 600),
  counted boolean not null default false,
  cancelled_at timestamptz,
  is_sample boolean not null default false,
  check (ends_at > starts_at and blocks_until >= ends_at)
);
create index if not exists hach_appointments_start_idx on public.hach_appointments(starts_at);
create index if not exists hach_appointments_client_idx on public.hach_appointments(client_id);
do $$ begin
  alter table public.hach_appointments add constraint hach_no_double_booking
    exclude using gist (tstzrange(starts_at, blocks_until) with &&) where (status = 'booked');
exception when duplicate_object then null; end $$;

drop trigger if exists hach_appointments_touch on public.hach_appointments;
create trigger hach_appointments_touch before update on public.hach_appointments for each row execute function public.hach_touch();
drop trigger if exists hach_settings_touch on public.hach_settings;
create trigger hach_settings_touch before update on public.hach_settings for each row execute function public.hach_touch();

-- Completing a visit: stars, visit count, spend, rebook date, referral bonus, timeline entry.
create or replace function public.hach_on_appointment() returns trigger language plpgsql security definer set search_path = public as $$
declare s public.hach_settings; v_weeks int; v_first boolean; v_name text; v_day date;
begin
  v_day := (new.starts_at at time zone 'Europe/London')::date;
  if new.status = 'completed' and not new.counted then
    select * into s from public.hach_settings where id = 1;
    select rebook_weeks, name into v_weeks, v_name from public.hach_services where slug = new.service_slug;
    select visits = 0 into v_first from public.hach_clients where id = new.client_id;
    update public.hach_clients set
      visits = visits + 1,
      stars = stars + 1,
      stars_lifetime = stars_lifetime + 1,
      last_visit = greatest(coalesce(last_visit, v_day), v_day),
      next_due = case when v_weeks is not null then v_day + v_weeks * 7 else next_due end,
      spend_pence = spend_pence + coalesce(new.price_pence, 0),
      status = case when visits + 1 >= 3 then 'regular' else 'client' end
    where id = new.client_id;
    if v_first and s.referral_stars > 0 then
      update public.hach_clients r set stars = r.stars + s.referral_stars, stars_lifetime = r.stars_lifetime + s.referral_stars
        from public.hach_clients c where c.id = new.client_id and r.id = c.referred_by;
      insert into public.hach_events (client_id, kind, body)
        select c.referred_by, 'note', 'Referral bonus: +' || s.referral_stars || ' stars for introducing ' || c.full_name
        from public.hach_clients c where c.id = new.client_id and c.referred_by is not null;
    end if;
    insert into public.hach_events (client_id, request_id, kind, body, amount_pence, is_sample)
      values (new.client_id, new.request_id, 'visit', coalesce(v_name, new.title, 'Visit') || ' (+1 star)', new.price_pence, new.is_sample);
    new.counted := true;
  end if;
  if new.status = 'booked' then
    update public.hach_clients set status = 'booked' where id = new.client_id and status in ('new', 'contacted', 'lapsed', 'archived');
  end if;
  if new.request_id is not null and (tg_op = 'INSERT' or new.status is distinct from old.status) then
    update public.hach_requests set status = case new.status when 'booked' then 'booked' when 'completed' then 'completed'
      when 'cancelled' then 'cancelled' else 'no_show' end, booked_for = new.starts_at
    where id = new.request_id;
  end if;
  if new.status = 'cancelled' and new.cancelled_at is null then new.cancelled_at := now(); end if;
  return new;
end $$;
drop trigger if exists hach_appointments_flow on public.hach_appointments;
create trigger hach_appointments_flow before insert or update on public.hach_appointments
  for each row execute function public.hach_on_appointment();

-- ---------- security ----------
alter table public.hach_settings enable row level security;
alter table public.hach_availability enable row level security;
alter table public.hach_time_off enable row level security;
alter table public.hach_appointments enable row level security;
revoke all on public.hach_settings, public.hach_availability, public.hach_time_off, public.hach_appointments from anon;

drop policy if exists "team manages settings" on public.hach_settings;
drop policy if exists "team manages hours" on public.hach_availability;
drop policy if exists "team manages time off" on public.hach_time_off;
drop policy if exists "team manages appointments" on public.hach_appointments;
create policy "team manages settings" on public.hach_settings for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team manages hours" on public.hach_availability for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team manages time off" on public.hach_time_off for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team manages appointments" on public.hach_appointments for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());

-- ---------- public: what the booking page needs to know ----------
create or replace function public.hach_booking_info() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('open', booking_open, 'stars_needed', stars_needed, 'reward', reward_text,
    'referral_stars', referral_stars, 'min_notice_hours', min_notice_hours, 'max_days_ahead', max_days_ahead,
    'patch_test_hours', patch_test_hours, 'cancel_notice_hours', cancel_notice_hours)
  from public.hach_settings where id = 1;
$$;

-- ---------- public: free start times for a service ----------
create or replace function public.hach_slots(p_service text, p_from date default null, p_days int default 14, p_new_client boolean default false)
returns table(day date, starts_at timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare s public.hach_settings; v_dur int; v_patch boolean; v_online boolean; v_from date; v_to date; v_earliest timestamptz;
  v_today date := (now() at time zone 'Europe/London')::date;
begin
  select * into s from public.hach_settings where id = 1;
  if not s.booking_open then return; end if;
  select coalesce(duration_mins, 60), patch_test, online_booking into v_dur, v_patch, v_online
    from public.hach_services where slug = p_service and active;
  if not found or not v_online then return; end if;
  v_earliest := now() + make_interval(hours => s.min_notice_hours);
  if v_patch and coalesce(p_new_client, false) then
    v_earliest := greatest(v_earliest, now() + make_interval(hours => s.patch_test_hours));
  end if;
  v_from := greatest(coalesce(p_from, v_today), v_today);
  v_to := least(v_from + greatest(least(coalesce(p_days, 14), 42), 1) - 1, v_today + s.max_days_ahead);
  if v_to < v_from then return; end if;
  return query
    with days as (select g::date as d from generate_series(v_from::timestamp, v_to::timestamp, interval '1 day') g),
    windows as (
      select dd.d, ((dd.d + a.start_time) at time zone 'Europe/London') as w_start,
             ((dd.d + a.end_time) at time zone 'Europe/London') as w_end
      from days dd join public.hach_availability a on a.weekday = extract(dow from dd.d)::int
    ),
    cand as (
      select w.d, g as st
      from windows w,
      lateral generate_series(w.w_start, w.w_end - make_interval(mins => v_dur), make_interval(mins => s.slot_step_mins)) g
    )
    select c.d, c.st from cand c
    where c.st >= v_earliest
      and not exists (
        select 1 from public.hach_appointments ap
        where ap.status = 'booked'
          and tstzrange(ap.starts_at, ap.blocks_until) && tstzrange(c.st, c.st + make_interval(mins => v_dur + s.buffer_mins)))
      and not exists (
        select 1 from public.hach_time_off t
        where tstzrange(t.starts_at, t.ends_at) && tstzrange(c.st, c.st + make_interval(mins => v_dur)))
    order by c.st;
end $$;

-- ---------- public: book a slot ----------
create or replace function public.hach_book(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  s public.hach_settings; v_svc public.hach_services; v_start timestamptz; v_end timestamptz;
  v_client public.hach_clients; v_new_client boolean := coalesce((p->>'new_client')::boolean, true);
  v_name text := btrim(coalesce(p->>'name', '')); v_phone text; v_email text; v_created boolean := false;
  v_opt boolean := coalesce((p->>'opt_in')::boolean, false); v_bday int; v_touch text;
  v_req uuid; v_ref text; v_appt uuid; v_history text[] := '{}'; v_photos text[] := '{}'; v_path text; v_referrer uuid;
begin
  if coalesce(p->>'company', '') <> '' or coalesce((p->>'elapsed_ms')::int, 99999) < 3000 then
    raise exception 'Something went wrong. Refresh the page and try again';
  end if;
  select * into s from public.hach_settings where id = 1;
  if not s.booking_open then raise exception 'Online booking is paused. Send a request instead and Rachel will reply'; end if;
  select * into v_svc from public.hach_services where slug = p->>'service' and active;
  if not found then raise exception 'Pick a service from the list'; end if;
  if not v_svc.online_booking then raise exception 'This one is quoted first. Send Rachel a request with your inspo instead'; end if;
  v_start := (p->>'starts_at')::timestamptz;
  if v_start is null then raise exception 'Pick a time'; end if;

  -- returning client on this device (personal card link)
  if coalesce(p->>'card', '') <> '' then
    select * into v_client from public.hach_clients where card_token = p->>'card';
    if found then v_new_client := false; end if;
  end if;

  if not exists (select 1 from public.hach_slots(v_svc.slug, (v_start at time zone 'Europe/London')::date, 1, v_new_client) x where x.starts_at = v_start) then
    raise exception 'That time is no longer free. Pick another time';
  end if;

  if v_client.id is null then
    if char_length(v_name) < 2 or char_length(v_name) > 80 then raise exception 'Add your name (2 to 80 characters)'; end if;
    v_phone := nullif(regexp_replace(coalesce(p->>'phone', ''), '[^0-9+]', '', 'g'), '');
    if v_phone like '+44%' then v_phone := '0' || substr(v_phone, 4); end if;
    if v_phone ~ '^44[0-9]{10}$' then v_phone := '0' || substr(v_phone, 3); end if;
    if v_phone is null or char_length(v_phone) not between 10 and 14 then raise exception 'Add a mobile number so Rachel can reach you'; end if;
    v_email := nullif(lower(btrim(coalesce(p->>'email', ''))), '');
    if v_email is not null and (char_length(v_email) > 120 or v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$') then raise exception 'Check your email address'; end if;
    select * into v_client from public.hach_clients
      where phone = v_phone or (v_email is not null and email = v_email) order by created_at limit 1;
  end if;

  if (select count(*) from public.hach_appointments where created_at > now() - interval '10 minutes' and source = 'online') >= 30 then
    raise exception 'Booking is busy right now. Try again in a few minutes';
  end if;
  if v_client.id is not null and (select count(*) from public.hach_appointments
      where client_id = v_client.id and status = 'booked' and starts_at > now()) >= 3 then
    raise exception 'You already have three appointments coming up. Message Rachel to add another';
  end if;

  v_bday := nullif(p->>'birthday_month', '')::int;
  if v_bday is not null and v_bday not between 1 and 12 then v_bday := null; end if;
  v_touch := left(coalesce(nullif(p->>'utm_source', ''), case
      when p->>'referrer' ~* 'instagram' then 'instagram' when p->>'referrer' ~* 'facebook|fb\.' then 'facebook'
      when p->>'referrer' ~* 'tiktok' then 'tiktok' when p->>'referrer' ~* 'google\.' then 'google'
      when p->>'referrer' ~* 'bing\.|duckduckgo|yahoo' then 'search'
      when p->>'referrer' ~* 'chatgpt|openai|gemini|perplexity|copilot|claude' then 'ai-search'
      when coalesce(p->>'referrer', '') = '' then 'direct' else 'other' end), 60);

  if v_client.id is null then
    if coalesce(p->>'referral', '') <> '' then
      select id into v_referrer from public.hach_clients where referral_code = upper(btrim(p->>'referral'));
    end if;
    insert into public.hach_clients (full_name, phone, email, birthday_month, marketing_opt_in, opt_in_at, source, first_touch, referred_by)
    values (v_name, v_phone, v_email, v_bday, v_opt, case when v_opt then now() end, 'booking', v_touch, v_referrer)
    returning * into v_client;
    v_created := true;
  else
    update public.hach_clients set
      phone = coalesce(phone, v_phone), email = coalesce(email, v_email),
      birthday_month = coalesce(v_bday, birthday_month),
      opt_in_at = case when v_opt and not marketing_opt_in then now() else opt_in_at end,
      marketing_opt_in = marketing_opt_in or v_opt
    where id = v_client.id returning * into v_client;
  end if;

  select coalesce(array_agg(left(x, 40)), '{}') into v_history
    from (select jsonb_array_elements_text(coalesce(p->'history', '[]'::jsonb)) x limit 8) h;
  for v_path in select jsonb_array_elements_text(coalesce(p->'photos', '[]'::jsonb)) limit 4 loop
    if v_path ~ '^inbox/[0-9a-f-]{36}/[1-4]\.jpg$' and exists (select 1 from storage.objects where bucket_id = 'hach-photos' and name = v_path) then
      v_photos := v_photos || v_path;
    end if;
  end loop;

  v_end := v_start + make_interval(mins => coalesce(v_svc.duration_mins, 60));
  insert into public.hach_requests (client_id, kind, service_slug, new_client, preferred_date, nail_length, nail_history,
      goal, message, photos, status, booked_for, utm_source, utm_medium, utm_campaign, referrer, landing_page, device)
  values (v_client.id, 'booking', v_svc.slug, v_new_client, (v_start at time zone 'Europe/London')::date,
      case when p->>'length' in ('short', 'medium', 'long', 'extra-long') then p->>'length' end, v_history,
      left(nullif(btrim(coalesce(p->>'goal', '')), ''), 600), left(nullif(btrim(coalesce(p->>'message', '')), ''), 800),
      v_photos, 'new', v_start,
      left(nullif(p->>'utm_source', ''), 60), left(nullif(p->>'utm_medium', ''), 60), left(nullif(p->>'utm_campaign', ''), 80),
      left(nullif(p->>'referrer', ''), 200), left(nullif(p->>'landing', ''), 200),
      case when p->>'device' in ('mobile', 'tablet', 'desktop') then p->>'device' end)
  returning id, ref into v_req, v_ref;

  begin
    insert into public.hach_appointments (client_id, request_id, service_slug, starts_at, ends_at, blocks_until, source, price_pence)
    values (v_client.id, v_req, v_svc.slug, v_start, v_end, v_end + make_interval(mins => s.buffer_mins), 'online', v_svc.from_pence)
    returning id into v_appt;
  exception when exclusion_violation then
    raise exception 'Someone just booked that time. Pick another time';
  end;

  return jsonb_build_object('ok', true, 'ref', v_ref, 'appointment_id', v_appt,
    'starts_at', v_start, 'ends_at', v_end, 'service', v_svc.name,
    'first_name', split_part(v_client.full_name, ' ', 1), 'card', v_client.card_token,
    'patch_test', v_svc.patch_test and v_new_client, 'returning', not v_created);
end $$;

-- ---------- public: personal loyalty card (by secret link) ----------
create or replace function public.hach_card(p_token text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when c.id is null then null else jsonb_build_object(
    'first_name', split_part(c.full_name, ' ', 1),
    'stars', c.stars, 'stars_lifetime', c.stars_lifetime, 'visits', c.visits, 'rewards_redeemed', c.rewards_redeemed,
    'referral_code', c.referral_code, 'member_since', (c.created_at at time zone 'Europe/London')::date,
    'next_due', c.next_due,
    'stars_needed', s.stars_needed, 'reward', s.reward_text, 'referral_stars', s.referral_stars,
    'cancel_notice_hours', s.cancel_notice_hours,
    'upcoming', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'starts_at', a.starts_at, 'ends_at', a.ends_at,
        'service', coalesce(v.name, a.title, 'Appointment'),
        'can_cancel', a.starts_at > now() + make_interval(hours => s.cancel_notice_hours)) order by a.starts_at)
      from public.hach_appointments a left join public.hach_services v on v.slug = a.service_slug
      where a.client_id = c.id and a.status = 'booked' and a.starts_at > now()), '[]'::jsonb)
  ) end
  from public.hach_settings s
  left join public.hach_clients c on c.card_token = p_token and char_length(p_token) >= 40
  where s.id = 1;
$$;

create or replace function public.hach_cancel(p_card text, p_appointment uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_a public.hach_appointments; s public.hach_settings;
begin
  select * into s from public.hach_settings where id = 1;
  select a.* into v_a from public.hach_appointments a join public.hach_clients c on c.id = a.client_id
    where a.id = p_appointment and c.card_token = p_card and char_length(p_card) >= 40;
  if not found or v_a.status <> 'booked' then raise exception 'Appointment not found'; end if;
  if v_a.starts_at <= now() + make_interval(hours => s.cancel_notice_hours) then
    raise exception 'It''s less than % hours to go, so message Rachel to change this one', s.cancel_notice_hours;
  end if;
  update public.hach_appointments set status = 'cancelled' where id = v_a.id;
  insert into public.hach_events (client_id, request_id, kind, body) values (v_a.client_id, v_a.request_id, 'status', 'Client cancelled online');
  return jsonb_build_object('ok', true);
end $$;

-- ---------- private calendar feed for Rachel's phone (key-protected) ----------
create or replace function public.hach_calendar(p_key text)
returns table(id uuid, starts_at timestamptz, ends_at timestamptz, status text, service text, client text, phone text, note text, updated_at timestamptz)
language sql stable security definer set search_path = public as $$
  select a.id, a.starts_at, a.ends_at, a.status, coalesce(v.name, a.title, 'Appointment'), c.full_name, c.phone,
         concat_ws(E'\n', nullif(a.note, ''), case when r.goal is not null then 'Wants: ' || r.goal end,
                   case when array_length(r.nail_history, 1) > 0 then 'Nails now: ' || array_to_string(r.nail_history, ', ') end),
         a.updated_at
  from public.hach_appointments a
  join public.hach_clients c on c.id = a.client_id
  left join public.hach_services v on v.slug = a.service_slug
  left join public.hach_requests r on r.id = a.request_id
  join public.hach_settings s on s.id = 1
  where s.calendar_key = p_key and char_length(p_key) >= 32
    and a.status in ('booked', 'completed') and a.starts_at > now() - interval '45 days'
  union all
  select t.id, t.starts_at, t.ends_at, 'time_off', coalesce(t.note, 'Time off'), null, null, null, now()
  from public.hach_time_off t join public.hach_settings s on s.id = 1
  where s.calendar_key = p_key and char_length(p_key) >= 32 and t.ends_at > now() - interval '45 days';
$$;

-- ---------- team: redeem a reward ----------
create or replace function public.hach_redeem(p_client uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.hach_settings; v_left int;
begin
  if not public.hach_is_admin() then raise exception 'Not allowed'; end if;
  select * into s from public.hach_settings where id = 1;
  update public.hach_clients set stars = stars - s.stars_needed, rewards_redeemed = rewards_redeemed + 1
    where id = p_client and stars >= s.stars_needed returning stars into v_left;
  if not found then raise exception 'Not enough stars yet'; end if;
  insert into public.hach_events (client_id, kind, body, by_email)
    values (p_client, 'note', 'Reward redeemed: ' || s.reward_text, lower(auth.jwt()->>'email'));
  return jsonb_build_object('ok', true, 'stars', v_left);
end $$;

revoke all on function public.hach_booking_info() from public;
revoke all on function public.hach_slots(text, date, int, boolean) from public;
revoke all on function public.hach_book(jsonb) from public;
revoke all on function public.hach_card(text) from public;
revoke all on function public.hach_cancel(text, uuid) from public;
revoke all on function public.hach_calendar(text) from public;
revoke all on function public.hach_redeem(uuid) from public;
grant execute on function public.hach_booking_info() to anon, authenticated;
grant execute on function public.hach_slots(text, date, int, boolean) to anon, authenticated;
grant execute on function public.hach_book(jsonb) to anon, authenticated;
grant execute on function public.hach_card(text) to anon, authenticated;
grant execute on function public.hach_cancel(text, uuid) to anon, authenticated;
grant execute on function public.hach_calendar(text) to anon, authenticated;
grant execute on function public.hach_redeem(uuid) to authenticated;

-- ---------- starting hours (PLACEHOLDER: Rachel sets her real hours in the dashboard) ----------
insert into public.hach_availability (weekday, start_time, end_time)
select * from (values (1, '10:00'::time, '19:00'::time), (2, '10:00', '19:00'), (3, '10:00', '19:00'), (4, '10:00', '20:00'), (5, '10:00', '18:00'), (6, '09:00', '15:00')) v(w, s, e)
where not exists (select 1 from public.hach_availability);
