-- Trigger functions are never called over the API; pin search_path on the text helpers.
revoke all on function public.hach_appointment_messages() from public, anon, authenticated;
revoke all on function public.hach_on_appointment() from public, anon, authenticated;
revoke all on function public.hach_request_messages() from public, anon, authenticated;
revoke all on function public.hach_star_messages() from public, anon, authenticated;
revoke all on function public.hach_redeem(uuid) from anon;
alter function public.hach_render(text, jsonb) set search_path = public;
alter function public.hach_nice_time(timestamptz) set search_path = public;
alter function public.hach_nice_date(timestamptz) set search_path = public;
alter function public.hach_daytime(timestamptz) set search_path = public;
