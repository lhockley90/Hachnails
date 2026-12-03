-- Nails by Hach CRM: clients, enquiries, inspo photos, price list, activity log, click tracking.
-- Lives in the AiEngineered client project (areugkrecpsgygndplfk) next to the sirius_* and rubie_* tables.
-- Every table is prefixed hach_ and locked by row level security: website visitors can only
-- submit through hach_capture() / hach_track() and upload photos into the private bucket.
-- (kind 'consultation' = an inspo / quote request for a custom set; 'circle' = a VIP list sign-up.)

-- ---------- team access ----------
create table if not exists public.hach_admins (
  email text primary key check (email = lower(email) and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  role text not null default 'owner' check (role in ('owner', 'staff', 'developer')),
  added_at timestamptz not null default now()
);

-- Signed-in user is on the team list AND has a confirmed email in Supabase Auth.
create or replace function public.hach_is_admin() returns boolean
language sql stable security definer set search_path = public, auth as $$
  select exists (
    select 1 from public.hach_admins a
    join auth.users u on lower(u.email) = a.email
    where u.id = auth.uid() and u.email_confirmed_at is not null
  );
$$;

-- ---------- price list (editable in the dashboard, shown on the website) ----------
create table if not exists public.hach_services (
  slug text primary key check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null check (char_length(name) between 2 and 60),
  category text not null check (category in ('biab', 'acrylic', 'gel', 'extras', 'addon')),
  blurb text check (blurb is null or char_length(blurb) <= 160),
  from_pence int check (from_pence is null or from_pence between 0 and 500000),
  duration_mins int check (duration_mins is null or duration_mins between 5 and 720),
  patch_test boolean not null default false,
  rebook_weeks int check (rebook_weeks is null or rebook_weeks between 1 and 52),
  sort int not null default 0,
  active boolean not null default true,
  updated_at timestamptz not null default now()
);

-- ---------- clients ----------
create table if not exists public.hach_clients (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  full_name text not null check (char_length(full_name) between 2 and 80),
  phone text check (phone is null or char_length(phone) between 7 and 20),
  email text check (email is null or (char_length(email) <= 120 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$')),
  birthday_month smallint check (birthday_month between 1 and 12),
  marketing_opt_in boolean not null default false,
  opt_in_at timestamptz,
  source text not null default 'booking' check (source in ('booking', 'consultation', 'circle', 'contact', 'manual')),
  first_touch text check (first_touch is null or char_length(first_touch) <= 60),
  status text not null default 'new' check (status in ('new', 'contacted', 'booked', 'client', 'regular', 'lapsed', 'archived')),
  tags text[] not null default '{}',
  style_card text check (style_card is null or char_length(style_card) <= 2000),
  patch_test_on date,
  visits int not null default 0 check (visits >= 0),
  last_visit date,
  next_due date,
  spend_pence int not null default 0 check (spend_pence >= 0),
  notes text check (notes is null or char_length(notes) <= 4000),
  is_sample boolean not null default false
);
create index if not exists hach_clients_phone_idx on public.hach_clients(phone);
create index if not exists hach_clients_email_idx on public.hach_clients(email);
create index if not exists hach_clients_next_due_idx on public.hach_clients(next_due);

-- ---------- enquiries from the website ----------
create table if not exists public.hach_requests (
  id uuid primary key default gen_random_uuid(),
  ref text not null unique default ('NH-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 5))),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  client_id uuid not null references public.hach_clients(id) on delete cascade,
  kind text not null check (kind in ('booking', 'consultation', 'circle', 'contact')),
  service_slug text references public.hach_services(slug) on delete set null,
  new_client boolean,
  preferred_date date,
  preferred_time text check (preferred_time is null or preferred_time in ('morning', 'afternoon', 'evening', 'any')),
  nail_length text check (nail_length is null or nail_length in ('short', 'medium', 'long', 'extra-long')),
  nail_history text[] not null default '{}',
  goal text check (goal is null or char_length(goal) <= 600),
  message text check (message is null or char_length(message) <= 800),
  photos text[] not null default '{}',
  status text not null default 'new' check (status in ('new', 'contacted', 'booked', 'completed', 'cancelled', 'no_show', 'lost')),
  booked_for timestamptz,
  quote_pence int check (quote_pence is null or quote_pence between 0 and 500000),
  utm_source text check (utm_source is null or char_length(utm_source) <= 60),
  utm_medium text check (utm_medium is null or char_length(utm_medium) <= 60),
  utm_campaign text check (utm_campaign is null or char_length(utm_campaign) <= 80),
  referrer text check (referrer is null or char_length(referrer) <= 200),
  landing_page text check (landing_page is null or char_length(landing_page) <= 200),
  device text check (device is null or device in ('mobile', 'tablet', 'desktop')),
  is_sample boolean not null default false
);
create index if not exists hach_requests_client_idx on public.hach_requests(client_id);
create index if not exists hach_requests_created_idx on public.hach_requests(created_at desc);

-- ---------- activity timeline (notes, messages sent, visits) ----------
create table if not exists public.hach_events (
  id uuid primary key default gen_random_uuid(),
  at timestamptz not null default now(),
  client_id uuid not null references public.hach_clients(id) on delete cascade,
  request_id uuid references public.hach_requests(id) on delete set null,
  kind text not null check (kind in ('note', 'status', 'whatsapp', 'call', 'email', 'visit')),
  body text check (body is null or char_length(body) <= 2000),
  amount_pence int check (amount_pence is null or amount_pence between 0 and 500000),
  by_email text,
  is_sample boolean not null default false
);
create index if not exists hach_events_client_idx on public.hach_events(client_id, at desc);

-- ---------- call / WhatsApp / directions clicks (anonymous, for lead-source stats) ----------
create table if not exists public.hach_clicks (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  kind text not null check (kind in ('call', 'whatsapp', 'instagram', 'directions', 'email')),
  page text check (page is null or char_length(page) <= 120),
  utm_source text check (utm_source is null or char_length(utm_source) <= 60),
  referrer text check (referrer is null or char_length(referrer) <= 200)
);
create index if not exists hach_clicks_at_idx on public.hach_clicks(at desc);

-- ---------- housekeeping ----------
create or replace function public.hach_touch() returns trigger language plpgsql set search_path = public as $$
begin new.updated_at := now(); return new; end $$;
drop trigger if exists hach_clients_touch on public.hach_clients;
create trigger hach_clients_touch before update on public.hach_clients for each row execute function public.hach_touch();
drop trigger if exists hach_requests_touch on public.hach_requests;
create trigger hach_requests_touch before update on public.hach_requests for each row execute function public.hach_touch();
drop trigger if exists hach_services_touch on public.hach_services;
create trigger hach_services_touch before update on public.hach_services for each row execute function public.hach_touch();

-- ---------- row level security ----------
alter table public.hach_admins enable row level security;
alter table public.hach_services enable row level security;
alter table public.hach_clients enable row level security;
alter table public.hach_requests enable row level security;
alter table public.hach_events enable row level security;
alter table public.hach_clicks enable row level security;

revoke all on public.hach_admins, public.hach_clients, public.hach_requests, public.hach_events, public.hach_clicks from anon;
revoke insert, update, delete on public.hach_services from anon;

drop policy if exists "team reads team" on public.hach_admins;
drop policy if exists "team manages team" on public.hach_admins;
drop policy if exists "public reads live prices" on public.hach_services;
drop policy if exists "team manages prices" on public.hach_services;
drop policy if exists "team manages clients" on public.hach_clients;
drop policy if exists "team manages requests" on public.hach_requests;
drop policy if exists "team manages events" on public.hach_events;
drop policy if exists "team reads clicks" on public.hach_clicks;

create policy "team reads team" on public.hach_admins for select to authenticated using (public.hach_is_admin());
create policy "team manages team" on public.hach_admins for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "public reads live prices" on public.hach_services for select to anon, authenticated using (active or public.hach_is_admin());
create policy "team manages prices" on public.hach_services for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team manages clients" on public.hach_clients for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team manages requests" on public.hach_requests for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team manages events" on public.hach_events for all to authenticated using (public.hach_is_admin()) with check (public.hach_is_admin());
create policy "team reads clicks" on public.hach_clicks for select to authenticated using (public.hach_is_admin());

-- ---------- consultation photos: private bucket, visitors can upload but never read ----------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('hach-photos', 'hach-photos', false, 6291456, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

create or replace function public.hach_upload_ok() returns boolean
language sql stable security definer set search_path = public, storage as $$
  select (select count(*) from storage.objects where bucket_id = 'hach-photos' and created_at > now() - interval '10 minutes') < 120;
$$;

drop policy if exists "hach visitors upload consultation photos" on storage.objects;
drop policy if exists "hach team reads photos" on storage.objects;
drop policy if exists "hach team deletes photos" on storage.objects;
create policy "hach visitors upload consultation photos" on storage.objects for insert to anon, authenticated
  with check (
    bucket_id = 'hach-photos'
    and name ~ '^inbox/[0-9a-f-]{36}/[1-4]\.jpg$'
    and public.hach_upload_ok()
  );
create policy "hach team reads photos" on storage.objects for select to authenticated
  using (bucket_id = 'hach-photos' and public.hach_is_admin());
create policy "hach team deletes photos" on storage.objects for delete to authenticated
  using (bucket_id = 'hach-photos' and public.hach_is_admin());

-- ---------- public capture: booking requests, consultations, VIP list, messages ----------
-- One record per person: returning clients are matched by phone or email.
create or replace function public.hach_capture(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_kind text := p->>'kind';
  v_name text := btrim(coalesce(p->>'name', ''));
  v_phone text; v_email text; v_client uuid; v_service text; v_svc_cat text;
  v_date date; v_time text; v_len text; v_photos text[] := '{}'; v_history text[] := '{}';
  v_opt boolean := coalesce((p->>'opt_in')::boolean, false);
  v_bday int; v_touch text; v_req public.hach_requests%rowtype; v_path text;
begin
  -- bots: honeypot filled, or the form was submitted faster than a person can type
  if coalesce(p->>'company', '') <> '' or coalesce((p->>'elapsed_ms')::int, 99999) < 2500 then
    return jsonb_build_object('ok', true, 'ref', 'NH-00000');
  end if;
  if v_kind not in ('booking', 'consultation', 'circle', 'contact') then raise exception 'Unknown form type'; end if;
  if char_length(v_name) < 2 or char_length(v_name) > 80 then raise exception 'Add your name (2 to 80 characters)'; end if;

  v_phone := nullif(regexp_replace(coalesce(p->>'phone', ''), '[^0-9+]', '', 'g'), '');
  if v_phone like '+44%' then v_phone := '0' || substr(v_phone, 4); end if;
  if v_phone ~ '^44[0-9]{10}$' then v_phone := '0' || substr(v_phone, 3); end if;
  if v_phone is not null and char_length(v_phone) not between 10 and 14 then raise exception 'Check your phone number'; end if;
  v_email := nullif(lower(btrim(coalesce(p->>'email', ''))), '');
  if v_email is not null and (char_length(v_email) > 120 or v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$') then raise exception 'Check your email address'; end if;
  if v_phone is null and v_email is null then raise exception 'Add a mobile number or email so Rachel can reply'; end if;
  if v_kind in ('booking', 'consultation') and v_phone is null then raise exception 'Add a mobile number so Rachel can confirm your appointment'; end if;

  v_bday := nullif(p->>'birthday_month', '')::int;
  if v_bday is not null and v_bday not between 1 and 12 then v_bday := null; end if;

  if v_kind in ('booking', 'consultation') then
    v_service := nullif(p->>'service', '');
    if v_service is null then raise exception 'Choose the treatment you would like'; end if;
    select category into v_svc_cat from public.hach_services where slug = v_service and active;
    if not found then raise exception 'Pick a service from the list'; end if;
    v_date := nullif(p->>'date', '')::date;
    if v_date is not null and (v_date < (now() at time zone 'Europe/London')::date or v_date > (now() at time zone 'Europe/London')::date + 180) then
      raise exception 'Pick a date within the next six months';
    end if;
    v_time := nullif(p->>'time', '');
    if v_time is not null and v_time not in ('morning', 'afternoon', 'evening', 'any') then v_time := 'any'; end if;
    v_len := nullif(p->>'length', '');
    if v_len is not null and v_len not in ('short', 'medium', 'long', 'extra-long') then v_len := null; end if;
    select coalesce(array_agg(left(x, 40)), '{}') into v_history
      from (select jsonb_array_elements_text(coalesce(p->'history', '[]'::jsonb)) x limit 8) h;
    for v_path in select jsonb_array_elements_text(coalesce(p->'photos', '[]'::jsonb)) limit 4 loop
      if v_path !~ '^inbox/[0-9a-f-]{36}/[1-4]\.jpg$' then raise exception 'Photo upload failed. Try again or send them to Rachel on Instagram'; end if;
      if not exists (select 1 from storage.objects where bucket_id = 'hach-photos' and name = v_path) then
        raise exception 'Photo upload failed. Try again or send them to Rachel on Instagram';
      end if;
      v_photos := v_photos || v_path;
    end loop;
  end if;

  -- flood protection
  if (select count(*) from public.hach_requests where created_at > now() - interval '10 minutes') >= 60 then
    raise exception 'The form is busy right now. Message Rachel on Instagram instead';
  end if;

  select id into v_client from public.hach_clients
   where (v_phone is not null and phone = v_phone) or (v_email is not null and email = v_email)
   order by created_at limit 1;

  if v_client is not null and (select count(*) from public.hach_requests where client_id = v_client and created_at > now() - interval '10 minutes') >= 4 then
    raise exception 'You have already sent a few requests. Rachel will be in touch';
  end if;

  v_touch := left(coalesce(nullif(p->>'utm_source', ''), case
      when p->>'referrer' ~* 'instagram' then 'instagram'
      when p->>'referrer' ~* 'facebook|fb\.' then 'facebook'
      when p->>'referrer' ~* 'tiktok' then 'tiktok'
      when p->>'referrer' ~* 'google\.' then 'google'
      when p->>'referrer' ~* 'bing\.|duckduckgo|yahoo' then 'search'
      when p->>'referrer' ~* 'chatgpt|openai|gemini|perplexity|copilot|claude' then 'ai-search'
      when coalesce(p->>'referrer', '') = '' then 'direct'
      else 'other' end), 60);

  if v_client is null then
    insert into public.hach_clients (full_name, phone, email, birthday_month, marketing_opt_in, opt_in_at, source, first_touch)
    values (v_name, v_phone, v_email, v_bday, v_opt, case when v_opt then now() end, v_kind, v_touch)
    returning id into v_client;
  else
    update public.hach_clients set
      phone = coalesce(phone, v_phone),
      email = coalesce(email, v_email),
      birthday_month = coalesce(v_bday, birthday_month),
      opt_in_at = case when v_opt and not marketing_opt_in then now() else opt_in_at end,
      marketing_opt_in = marketing_opt_in or v_opt,
      status = case when status in ('lapsed', 'archived') then 'contacted' else status end
    where id = v_client;
  end if;

  insert into public.hach_requests (
    client_id, kind, service_slug, new_client, preferred_date, preferred_time, nail_length, nail_history,
    goal, message, photos, utm_source, utm_medium, utm_campaign, referrer, landing_page, device)
  values (
    v_client, v_kind, v_service,
    case when v_kind in ('booking', 'consultation') then (p->>'new_client')::boolean end,
    v_date, v_time, v_len, v_history,
    left(nullif(btrim(coalesce(p->>'goal', '')), ''), 600),
    left(nullif(btrim(coalesce(p->>'message', '')), ''), 800),
    v_photos,
    left(nullif(p->>'utm_source', ''), 60), left(nullif(p->>'utm_medium', ''), 60), left(nullif(p->>'utm_campaign', ''), 80),
    left(nullif(p->>'referrer', ''), 200), left(nullif(p->>'landing', ''), 200),
    case when p->>'device' in ('mobile', 'tablet', 'desktop') then p->>'device' end)
  returning * into v_req;

  return jsonb_build_object('ok', true, 'ref', v_req.ref, 'request_id', v_req.id,
    'patch_test', coalesce((select patch_test from public.hach_services where slug = v_service), false));
end $$;

create or replace function public.hach_track(p_kind text, p_page text default null, p_source text default null, p_referrer text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_kind not in ('call', 'whatsapp', 'instagram', 'directions', 'email') then return; end if;
  if (select count(*) from public.hach_clicks where at > now() - interval '10 minutes') >= 300 then return; end if;
  insert into public.hach_clicks (kind, page, utm_source, referrer)
  values (p_kind, left(p_page, 120), left(p_source, 60), left(p_referrer, 200));
end $$;

revoke all on function public.hach_capture(jsonb) from public;
grant execute on function public.hach_capture(jsonb) to anon, authenticated;
revoke all on function public.hach_track(text, text, text, text) from public;
grant execute on function public.hach_track(text, text, text, text) to anon, authenticated;
revoke all on function public.hach_is_admin() from public;
grant execute on function public.hach_is_admin() to anon, authenticated;
revoke all on function public.hach_upload_ok() from public;
grant execute on function public.hach_upload_ok() to anon, authenticated;

-- ---------- starting price list (PLACEHOLDER PRICES: Rachel edits these in the dashboard) ----------
-- 'addon' items show on the price list and as extras in the booking form, but aren't booked on their own.
insert into public.hach_services (slug, name, category, blurb, from_pence, duration_mins, patch_test, rebook_weeks, sort) values
  ('biab-overlay', 'BIAB overlay', 'biab', 'Builder gel on your natural nails for strength and growth, finished in your choice of colour.', 2500, 60, false, 3, 10),
  ('biab-infill', 'BIAB infill', 'biab', 'Rebalance the regrowth and refresh your colour on an existing BIAB set.', 2200, 60, false, 3, 20),
  ('biab-tips', 'BIAB with tips', 'biab', 'Added length with tips and builder gel, shaped to suit you.', 3000, 90, false, 3, 30),
  ('acrylic-full-set', 'Acrylic full set', 'acrylic', 'Tips and acrylic in your choice of shape and length, finished with gel colour.', 2800, 90, false, 3, 40),
  ('acrylic-infill', 'Acrylic infill', 'acrylic', 'Fill the regrowth, rebalance and reshape, with fresh gel colour.', 2200, 75, false, 3, 50),
  ('gel-hands', 'Gel polish, hands', 'gel', 'Shape, cuticle tidy and gel colour that lasts two to three weeks.', 1800, 45, false, 3, 60),
  ('gel-toes', 'Gel polish, toes', 'gel', 'Tidy, shape and long-lasting gel colour on your toes.', 1800, 45, false, 4, 70),
  ('soak-off', 'Soak-off removal', 'extras', 'Gentle removal of gel, BIAB or acrylic, with a tidy and cuticle oil.', 1000, 30, false, null, 80),
  ('nail-repair', 'Single nail repair', 'extras', 'A broken or lifted nail put right between appointments.', 300, 15, false, null, 90),
  ('custom-design', 'Custom design set', 'extras', 'Got an inspo picture? Send it and Rachel will quote the price and time.', null, 120, false, 3, 100),
  ('french', 'French tips', 'addon', 'Classic white, coloured or micro French.', 500, null, false, null, 110),
  ('chrome-glitter', 'Chrome, glitter or ombré', 'addon', 'Chrome powder, glitter fade or a soft ombré on any set.', 500, null, false, null, 120),
  ('nail-art', 'Hand-drawn nail art', 'addon', 'Marble, florals, animal print and seasonal designs. Priced per nail.', 100, null, false, null, 130),
  ('charms', 'Charms and gems', 'addon', 'Butterflies, bows, rhinestones and 3D charms.', 300, null, false, null, 140)
on conflict (slug) do nothing;

-- ---------- team ----------
insert into public.hach_admins (email, role) values ('hello@aiengineered.co.uk', 'developer') on conflict (email) do nothing;
-- To give Rachel access: create her user in Supabase Auth (Authentication > Users > Add user,
-- tick auto-confirm), then add her email in the dashboard (Settings > Team) or run:
-- insert into public.hach_admins (email, role) values ('rachel@example.com', 'owner');
