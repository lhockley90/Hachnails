-- Nails by Hach: automatic messaging.
-- Database events queue messages (confirmations, reminders, thank-yous, rewards, rebook nudges,
-- birthdays, win-backs, alerts for Rachel). The hach-messenger edge function sends them every
-- 5 minutes by email (Resend) or SMS (Twilio). With no provider connected, client messages land
-- in the dashboard Outbox as "ready to send" for one-tap WhatsApp.

alter table public.hach_settings add column if not exists site_url text not null default 'https://nailsbyhach.aiengineered.co.uk';
alter table public.hach_settings add column if not exists address_text text not null default 'Northampton (Rachel will message you the address)' check (char_length(address_text) <= 160);
alter table public.hach_settings add column if not exists review_url text;
alter table public.hach_settings add column if not exists birthday_offer text not null default '£5 off';
alter table public.hach_settings add column if not exists winback_weeks int not null default 10 check (winback_weeks between 6 and 104);
alter table public.hach_settings add column if not exists reminder_hours int not null default 24 check (reminder_hours between 2 and 72);
alter table public.hach_settings add column if not exists thank_you_hours int not null default 2 check (thank_you_hours between 0 and 48);
alter table public.hach_settings add column if not exists alert_email text;
alter table public.hach_settings add column if not exists alert_phone text;
alter table public.hach_settings add column if not exists messaging_on boolean not null default true;
alter table public.hach_settings add column if not exists cron_secret text not null default (replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''));

create table if not exists public.hach_templates (
  kind text primary key,
  label text not null,
  audience text not null default 'client' check (audience in ('client', 'team')),
  marketing boolean not null default false,
  enabled boolean not null default true,
  subject text not null check (char_length(subject) <= 140),
  body text not null check (char_length(body) <= 1200),
  sort int not null default 0,
  updated_at timestamptz not null default now()
);

create table if not exists public.hach_messages (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  kind text not null,
  audience text not null default 'client',
  client_id uuid references public.hach_clients(id) on delete cascade,
  appointment_id uuid references public.hach_appointments(id) on delete set null,
  to_name text,
  to_email text,
  to_phone text,
  subject text not null,
  body text not null,
  send_after timestamptz not null default now(),
  status text not null default 'queued' check (status in ('queued', 'sending', 'sent', 'manual', 'failed', 'skipped', 'cancelled')),
  channel text check (channel is null or channel in ('email', 'sms', 'whatsapp')),
  attempts int not null default 0,
  sent_at timestamptz,
  error text,
  dedupe_key text unique,
  is_sample boolean not null default false
);
create index if not exists hach_messages_due_idx on public.hach_messages(status, send_after);
create index if not exists hach_messages_client_idx on public.hach_messages(client_id, created_at desc);

alter table public.hach_templates enable row level security;
alter table public.hach_messages enable row level security;
revoke all on public.hach_templates, public.hach_messages from anon;
drop policy if exists "team manages templates" on public.hach_templates;
drop policy if exists "team manages messages" on public.hach_messages;
create policy "team manages templates" on public.hach_templates for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team manages messages" on public.hach_messages for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());

-- ---------- helpers ----------
create or replace function public.hach_render(p_text text, p_vars jsonb) returns text
language plpgsql immutable as $$
declare k text; v text; r text := p_text;
begin
  for k, v in select key, value from jsonb_each_text(p_vars) loop
    r := replace(r, '{' || k || '}', coalesce(v, ''));
  end loop;
  return btrim(regexp_replace(r, E'\n{3,}', E'\n\n', 'g'));
end $$;

create or replace function public.hach_nice_time(p timestamptz) returns text language sql immutable as $$
  select replace(lower(to_char(p at time zone 'Europe/London', 'FMHH12:MIam')), ':00', '');
$$;
create or replace function public.hach_nice_date(p timestamptz) returns text language sql immutable as $$
  select to_char(p at time zone 'Europe/London', 'FMDay FMDD FMMonth');
$$;

-- Keep non-urgent messages inside 9am to 8pm UK time.
create or replace function public.hach_daytime(p timestamptz) returns timestamptz language plpgsql immutable as $$
declare l timestamp := p at time zone 'Europe/London';
begin
  if l::time < '09:00' then return (l::date + time '09:00') at time zone 'Europe/London'; end if;
  if l::time >= '20:00' then return (l::date + 1 + time '10:00') at time zone 'Europe/London'; end if;
  return p;
end $$;

-- Queue one message from a template. Returns the message id, or null when skipped.
create or replace function public.hach_enqueue(p_kind text, p_client uuid, p_appt uuid default null,
  p_send_after timestamptz default now(), p_dedupe text default null, p_extra jsonb default '{}'::jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare t public.hach_templates; s public.hach_settings; c public.hach_clients; a public.hach_appointments;
  v_service text; v_last text; v_vars jsonb; v_id uuid; v_email text; v_phone text; v_name text;
begin
  select * into s from public.hach_settings where id = 1;
  if not s.messaging_on then return null; end if;
  select * into t from public.hach_templates where kind = p_kind;
  if not found or not t.enabled then return null; end if;
  select * into c from public.hach_clients where id = p_client;
  if p_client is not null and not found then return null; end if;
  if t.marketing and not coalesce(c.marketing_opt_in, false) then return null; end if;
  if p_appt is not null then
    select * into a from public.hach_appointments where id = p_appt;
    select name into v_service from public.hach_services where slug = a.service_slug;
  end if;
  select coalesce(v.name, ap.title) into v_last from public.hach_appointments ap
    left join public.hach_services v on v.slug = ap.service_slug
    where ap.client_id = p_client and ap.status = 'completed' order by ap.starts_at desc limit 1;

  v_vars := jsonb_build_object(
    'first_name', split_part(coalesce(c.full_name, ''), ' ', 1),
    'name', coalesce(c.full_name, ''),
    'phone', coalesce(c.phone, 'not given'),
    'service', coalesce(v_service, a.title, 'your appointment'),
    'last_service', coalesce(v_last, 'last appointment'),
    'date', case when a.id is not null then public.hach_nice_date(a.starts_at) else '' end,
    'time', case when a.id is not null then public.hach_nice_time(a.starts_at) else '' end,
    'address', s.address_text,
    'card_link', s.site_url || '/card/?c=' || coalesce(c.card_token, ''),
    'book_link', s.site_url || '/#book',
    'admin_link', s.site_url || '/admin/',
    'stars', coalesce(c.stars, 0)::text,
    'stars_needed', s.stars_needed::text,
    'reward', s.reward_text,
    'birthday_offer', s.birthday_offer,
    'referral_code', coalesce(c.referral_code, ''),
    'review_line', case when coalesce(s.review_url, '') <> '' then E'\n\nLoved your nails? A quick review helps Rachel so much: ' || s.review_url else '' end,
    'optout', 'Don''t want these messages? Reply STOP or tell Rachel.'
  ) || coalesce(p_extra, '{}'::jsonb);

  if t.audience = 'team' then
    v_email := nullif(s.alert_email, ''); v_phone := nullif(s.alert_phone, ''); v_name := 'Rachel';
  else
    v_email := c.email; v_phone := c.phone; v_name := c.full_name;
  end if;
  if v_email is null and v_phone is null then return null; end if;

  insert into public.hach_messages (kind, audience, client_id, appointment_id, to_name, to_email, to_phone, subject, body, send_after, dedupe_key, is_sample)
  values (p_kind, t.audience, p_client, p_appt, v_name, v_email, v_phone,
          public.hach_render(t.subject, v_vars), public.hach_render(t.body, v_vars),
          greatest(p_send_after, now()), p_dedupe, coalesce(c.is_sample, false))
  on conflict (dedupe_key) do nothing
  returning id into v_id;
  return v_id;
end $$;

-- ---------- appointment events ----------
create or replace function public.hach_appointment_messages() returns trigger
language plpgsql security definer set search_path = public as $$
declare s public.hach_settings; v_patch boolean; v_new boolean; v_goal text; v_by_client boolean;
begin
  select * into s from public.hach_settings where id = 1;
  v_by_client := coalesce(current_setting('hach.actor', true), '') = 'client';

  if tg_op = 'INSERT' and new.status = 'booked' then
    perform public.hach_enqueue('booking_confirmed', new.client_id, new.id, now(), 'confirm:' || new.id);
    if new.starts_at - make_interval(hours => s.reminder_hours) > now() + interval '1 hour' then
      perform public.hach_enqueue('reminder', new.client_id, new.id, new.starts_at - make_interval(hours => s.reminder_hours),
        'remind:' || new.id || ':' || extract(epoch from new.starts_at)::bigint);
    end if;
    select v.patch_test, r.new_client, r.goal into v_patch, v_new, v_goal
      from public.hach_services v left join public.hach_requests r on r.id = new.request_id
      where v.slug = new.service_slug;
    if coalesce(v_patch, false) and coalesce(v_new, false) then
      perform public.hach_enqueue('patch_test', new.client_id, new.id, now() + interval '2 minutes', 'patch:' || new.id);
    end if;
    if new.source = 'online' then
      perform public.hach_enqueue('team_new_booking', new.client_id, new.id, now(), 'team-booking:' || new.id,
        jsonb_build_object('goal_line', case when v_goal is not null then 'Wants: ' || v_goal else '' end));
    end if;
  elsif tg_op = 'UPDATE' then
    if old.status = 'booked' and new.status = 'cancelled' then
      update public.hach_messages set status = 'cancelled'
        where appointment_id = new.id and status = 'queued' and kind in ('reminder', 'patch_test');
      perform public.hach_enqueue('booking_cancelled', new.client_id, new.id, now(), 'cancel:' || new.id);
      if v_by_client then
        perform public.hach_enqueue('team_cancelled', new.client_id, new.id, now(), 'team-cancel:' || new.id);
      end if;
    elsif new.status = 'booked' and old.status = 'booked' and new.starts_at <> old.starts_at then
      update public.hach_messages set status = 'cancelled'
        where appointment_id = new.id and status = 'queued' and kind = 'reminder';
      perform public.hach_enqueue('booking_moved', new.client_id, new.id, now(), 'moved:' || new.id || ':' || extract(epoch from new.starts_at)::bigint);
      if new.starts_at - make_interval(hours => s.reminder_hours) > now() + interval '1 hour' then
        perform public.hach_enqueue('reminder', new.client_id, new.id, new.starts_at - make_interval(hours => s.reminder_hours),
          'remind:' || new.id || ':' || extract(epoch from new.starts_at)::bigint);
      end if;
    elsif old.status <> 'completed' and new.status = 'completed' then
      update public.hach_messages set status = 'cancelled' where appointment_id = new.id and status = 'queued' and kind = 'reminder';
      perform public.hach_enqueue('thank_you', new.client_id, new.id,
        public.hach_daytime(now() + make_interval(hours => s.thank_you_hours)), 'thanks:' || new.id);
    end if;
  end if;
  return null;
end $$;
drop trigger if exists hach_appointments_messages on public.hach_appointments;
create trigger hach_appointments_messages after insert or update on public.hach_appointments
  for each row execute function public.hach_appointment_messages();

-- Client cancelling from their card counts as "by client" (Rachel gets an alert).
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
  perform set_config('hach.actor', 'client', true);
  update public.hach_appointments set status = 'cancelled' where id = v_a.id;
  insert into public.hach_events (client_id, request_id, kind, body) values (v_a.client_id, v_a.request_id, 'status', 'Client cancelled online');
  return jsonb_build_object('ok', true);
end $$;

-- ---------- enquiries (inspo / quote requests, messages, VIP list sign-ups) ----------
create or replace function public.hach_request_messages() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_service text;
begin
  if new.kind = 'booking' then return null; end if;
  select name into v_service from public.hach_services where slug = new.service_slug;
  if new.kind = 'circle' then
    perform public.hach_enqueue('circle_welcome', new.client_id, null, now(), 'circle:' || new.client_id);
  end if;
  perform public.hach_enqueue('team_new_enquiry', new.client_id, null, now(), 'team-enquiry:' || new.id,
    jsonb_build_object(
      'kind_label', case new.kind when 'consultation' then 'inspo and quote request' when 'circle' then 'VIP list sign-up' else 'message' end,
      'service_part', case when v_service is not null then ' about ' || v_service else '' end,
      'goal_line', concat_ws(E'\n', case when new.goal is not null then 'Wants: ' || new.goal end,
                             case when new.message is not null then 'Message: ' || new.message end,
                             case when array_length(new.photos, 1) > 0 then array_length(new.photos, 1) || ' photo(s) attached' end)));
  return null;
end $$;
drop trigger if exists hach_requests_messages on public.hach_requests;
create trigger hach_requests_messages after insert on public.hach_requests
  for each row execute function public.hach_request_messages();

-- ---------- loyalty: reward unlocked ----------
create or replace function public.hach_star_messages() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_needed int;
begin
  select stars_needed into v_needed from public.hach_settings where id = 1;
  if old.stars < v_needed and new.stars >= v_needed then
    perform public.hach_enqueue('reward_ready', new.id, null, public.hach_daytime(now() + interval '5 minutes'),
      'reward:' || new.id || ':' || (new.rewards_redeemed + 1));
  end if;
  return null;
end $$;
drop trigger if exists hach_clients_stars on public.hach_clients;
create trigger hach_clients_stars after update of stars on public.hach_clients
  for each row execute function public.hach_star_messages();

-- ---------- daily: rebook nudges, birthdays, win-backs, lapsed status ----------
create or replace function public.hach_daily_messages() returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.hach_settings; v_today date := (now() at time zone 'Europe/London')::date; r record;
  n_rebook int := 0; n_bday int := 0; n_win int := 0;
begin
  select * into s from public.hach_settings where id = 1;
  update public.hach_clients set status = 'lapsed'
    where status in ('client', 'regular') and last_visit < v_today - (s.winback_weeks * 7)
      and not exists (select 1 from public.hach_appointments a where a.client_id = hach_clients.id and a.status = 'booked' and a.starts_at > now());

  for r in select c.id, c.next_due from public.hach_clients c
    where c.marketing_opt_in and c.next_due between v_today - 3 and v_today and c.status not in ('archived')
      and not exists (select 1 from public.hach_appointments a where a.client_id = c.id and a.status = 'booked' and a.starts_at > now())
  loop
    if public.hach_enqueue('rebook', r.id, null, public.hach_daytime(now()), 'rebook:' || r.id || ':' || r.next_due) is not null then n_rebook := n_rebook + 1; end if;
  end loop;

  if extract(day from v_today) = 1 then
    for r in select c.id from public.hach_clients c
      where c.marketing_opt_in and c.birthday_month = extract(month from v_today) and c.status <> 'archived'
    loop
      if public.hach_enqueue('birthday', r.id, null, public.hach_daytime(now()), 'birthday:' || r.id || ':' || extract(year from v_today)) is not null then n_bday := n_bday + 1; end if;
    end loop;
  end if;

  for r in select c.id from public.hach_clients c
    where c.marketing_opt_in and c.status = 'lapsed'
      and not exists (select 1 from public.hach_messages m where m.client_id = c.id and m.kind = 'win_back' and m.created_at > now() - interval '120 days')
  loop
    if public.hach_enqueue('win_back', r.id, null, public.hach_daytime(now()), 'winback:' || r.id || ':' || to_char(v_today, 'YYYY-MM')) is not null then n_win := n_win + 1; end if;
  end loop;

  return jsonb_build_object('rebook', n_rebook, 'birthday', n_bday, 'win_back', n_win);
end $$;

-- ---------- sender API for the edge function (secret-protected, or a signed-in team member) ----------
create or replace function public.hach_messenger_claim(p_secret text default null, p_limit int default 40)
returns setof public.hach_messages language plpgsql security definer set search_path = public as $$
begin
  if not (exists (select 1 from public.hach_settings where id = 1 and cron_secret = p_secret) or public.hach_is_admin()) then
    raise exception 'Not allowed';
  end if;
  update public.hach_messages set status = 'queued' where status = 'sending' and send_after < now() - interval '15 minutes';
  return query
    with u as (
      update public.hach_messages m set status = 'sending', attempts = m.attempts + 1
      where m.id in (select x.id from public.hach_messages x where x.status = 'queued' and x.send_after <= now()
                     order by x.send_after limit least(coalesce(p_limit, 40), 100) for update skip locked)
      returning m.*)
    select * from u;
end $$;

create or replace function public.hach_messenger_report(p_secret text, p_results jsonb) returns int
language plpgsql security definer set search_path = public as $$
declare r jsonb; n int := 0;
begin
  if not (exists (select 1 from public.hach_settings where id = 1 and cron_secret = p_secret) or public.hach_is_admin()) then
    raise exception 'Not allowed';
  end if;
  for r in select * from jsonb_array_elements(p_results) loop
    update public.hach_messages set
      status = case when r->>'status' in ('sent', 'manual', 'failed', 'skipped', 'queued') then r->>'status' else 'failed' end,
      channel = case when r->>'channel' in ('email', 'sms', 'whatsapp') then r->>'channel' end,
      sent_at = case when r->>'status' = 'sent' then now() end,
      error = left(r->>'error', 300),
      send_after = case when r->>'status' = 'queued' then now() + interval '10 minutes' else send_after end
    where id = (r->>'id')::uuid and status = 'sending';
    n := n + 1;
  end loop;
  return n;
end $$;

revoke all on function public.hach_enqueue(text, uuid, uuid, timestamptz, text, jsonb) from public, anon, authenticated;
revoke all on function public.hach_daily_messages() from public, anon, authenticated;
revoke all on function public.hach_messenger_claim(text, int) from public;
revoke all on function public.hach_messenger_report(text, jsonb) from public;
grant execute on function public.hach_messenger_claim(text, int) to anon, authenticated;
grant execute on function public.hach_messenger_report(text, jsonb) to anon, authenticated;

-- ---------- default message templates (Rachel can edit or switch off each one) ----------
insert into public.hach_templates (kind, label, audience, marketing, enabled, subject, body, sort) values
('booking_confirmed', 'Booking confirmation', 'client', false, true, 'You''re booked in with Nails by Hach',
 E'Hi {first_name}, you''re booked in for {service} on {date} at {time}.\n\nNails by Hach, {address}\n\nManage or cancel your booking, and see your Hach Stars: {card_link}\n\nSee you soon,\nRachel', 10),
('patch_test', 'Patch test reminder (off by default)', 'client', false, false, 'A quick patch test before your nails',
 E'Hi {first_name}, before your first {service} on {date} Rachel would like to do a quick patch test. She''ll message you to arrange it. It only takes a couple of minutes.', 20),
('reminder', 'Appointment reminder', 'client', false, true, 'See you tomorrow, {first_name}',
 E'Hi {first_name}, a reminder of your {service} on {date} at {time}, {address}.\n\nCome with clean, bare hands, and let Rachel know if you need anything removed first.\n\nNeed to change it? {card_link}\n\nRachel', 30),
('booking_moved', 'Appointment moved', 'client', false, true, 'Your appointment has moved',
 E'Hi {first_name}, your {service} is now on {date} at {time}. If that doesn''t work, just let Rachel know.\n\n{card_link}', 40),
('booking_cancelled', 'Cancellation', 'client', false, true, 'Your appointment is cancelled',
 E'Hi {first_name}, your {service} on {date} at {time} has been cancelled. Book a new time whenever suits: {book_link}', 50),
('thank_you', 'Thank you and stars update', 'client', false, true, 'Thank you for coming in',
 E'Thank you for coming in today, {first_name}! You now have {stars} of {stars_needed} Hach Stars.{review_line}\n\nYour card: {card_link}', 60),
('reward_ready', 'Reward unlocked', 'client', false, true, 'You''ve earned a Hach Stars reward',
 E'{first_name}, you''ve collected {stars_needed} Hach Stars! Your reward: {reward}. Mention it at your next appointment.\n\nBook: {book_link}', 70),
('rebook', 'Time to rebook (infill nudge)', 'client', true, true, 'Ready for your next set?',
 E'Hi {first_name}, it''s about three weeks since your {last_service}, so your nails are due some love. Pick a time that suits: {book_link}\n\n{optout}', 80),
('birthday', 'Birthday month treat', 'client', true, true, 'Happy birthday month, {first_name}',
 E'Happy birthday month, {first_name}! Enjoy {birthday_offer} any set this month. Book here: {book_link}\n\n{optout}', 90),
('win_back', 'We miss you', 'client', true, true, 'We miss you at Nails by Hach',
 E'Hi {first_name}, it''s been a while! If your nails need some love, Rachel has times free soon: {book_link}\n\n{optout}', 100),
('circle_welcome', 'VIP list welcome', 'client', true, true, 'Welcome to the Nails by Hach VIP list',
 E'Welcome, {first_name}! You''ll be first to hear about cancellation slots, offers and your birthday treat. Share your code {referral_code} with friends: you get bonus stars when they visit.\n\nYour Hach Stars card: {card_link}\n\n{optout}', 110),
('team_new_booking', 'New booking alert (to Rachel)', 'team', false, true, 'New booking: {name}, {service}',
 E'{name} booked {service} for {date} at {time}.\nMobile: {phone}\n{goal_line}\n\nDashboard: {admin_link}', 200),
('team_new_enquiry', 'New enquiry alert (to Rachel)', 'team', false, true, 'New {kind_label}: {name}',
 E'{name} sent a {kind_label}{service_part}.\nMobile: {phone}\n{goal_line}\n\nDashboard: {admin_link}', 210),
('team_cancelled', 'Client cancelled alert (to Rachel)', 'team', false, true, 'Cancelled: {name}, {date} {time}',
 E'{name} cancelled {service} on {date} at {time}. The slot is free again for online booking.', 220)
on conflict (kind) do nothing;

-- ---------- schedules ----------
do $$ begin perform cron.unschedule('hach-messenger'); exception when others then null; end $$;
do $$ begin perform cron.unschedule('hach-daily'); exception when others then null; end $$;
select cron.schedule('hach-messenger', '2-59/5 * * * *', $cron$
  select net.http_post(
    url := 'https://areugkrecpsgygndplfk.supabase.co/functions/v1/hach-messenger',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-hach-secret', (select cron_secret from public.hach_settings where id = 1)),
    body := '{"action":"run"}'::jsonb,
    timeout_milliseconds := 20000)
  where exists (select 1 from public.hach_messages where status = 'queued' and send_after <= now());
$cron$);
select cron.schedule('hach-daily', '5 9 * * *', $cron$ select public.hach_daily_messages(); $cron$);
