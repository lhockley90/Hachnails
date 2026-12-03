# Nails by Hach: website, online booking, CRM, loyalty and automatic messages

Website and client system for **Nails by Hach**, Rachel Keating's nail business in Northampton
(BIAB, acrylic, gel polish and nail art). Instagram [@nailsbyhach_](https://www.instagram.com/nailsbyhach_/). Built by AiEngineered.

Plain HTML, CSS and JavaScript with no build step on the server. Hosted on Vercel. Data in Supabase (project
`areugkrecpsgygndplfk`, London region; every table is prefixed `hach_` and locked with row level security).

## What's in it

| Path | What it is |
| --- | --- |
| `/` | Home: hero, services, gallery with style filters, price list (live), calendar booking, Hach Stars, VIP list sign-up, about Rachel, FAQ |
| `/biab-nails-northampton/` and 3 more | Keyword landing pages for Google, Gemini and ChatGPT (BIAB, acrylic, gel, nail art) |
| `/card/` | Each client's Hach Stars card: stars, reward, upcoming bookings (cancel), referral code to share |
| `/admin/` | **Hach Studio**, Rachel's dashboard (add it to the phone home screen) |
| `/api/calendar` | Private calendar feed so bookings appear in Rachel's phone calendar |
| `/privacy/` | Privacy notice |
| `site.config.json` | Business details, website address, preview switch |
| `tools/` | `build.mjs` builds every page; `content.mjs` holds the page copy, gallery and FAQs |
| `supabase/` | Database migrations and the `hach-messenger` edge function (not deployed to Vercel) |

## The system

**Calendar booking.** Clients pick a treatment and a real free time; the database works out free slots from Rachel's
hours, existing appointments, a gap between clients and blocked time off, and refuses overlapping bookings outright.
Step two asks what's on their nails now (so removal time is planned), length, shape, extras (French, chrome, art, charms)
and up to four inspo photos. Custom design sets are quoted first, so they arrive as requests with photos.

**CRM.** Every booking, inspo request and VIP sign-up lands in one client record (matched by mobile or email). Inbox with
photos, nail details and where the client found the site (Instagram, Google, ChatGPT and so on). Client records hold a
style card (shape, length, shades and products), tags, notes and a full timeline. CSV export.

**Hach Stars loyalty.** A star for every completed visit (added automatically when Rachel taps "Complete visit"),
a reward at 6 stars (£10 off a set), and bonus stars when a friend books with your code and comes in. All adjustable in Settings.

**Automatic messages.** Booking confirmation, reminder the day before, moved, cancelled, thank-you with star count
(and review link), reward unlocked, infill nudge at three weeks, birthday treat, win-back for lapsed clients, VIP welcome,
and alerts to Rachel for new bookings, requests and cancellations. Offers only go to VIP list members.
A sender runs every 5 minutes. Templates are editable in the dashboard. The patch test message is off by default.

## Going live checklist

1. **Rachel confirms the details**: prices and timings (Dashboard > Settings > Services and prices), online booking
   hours (Settings), reward and birthday offer, her address for confirmations (Settings > Messages), and the copy in
   `tools/content.mjs`. Hours, prices and the address are placeholders.
2. **Her login**: Supabase > Authentication > Users > Add user (tick auto-confirm), then add her email in
   Dashboard > Settings > Team access. `hello@aiengineered.co.uk` already has access.
3. **Remove demo data** if you loaded it (Settings > Demo data).
4. **Messages by email/SMS** (optional; without them, messages wait in the dashboard for one-tap WhatsApp):
   - Email: Resend account, verify the sending domain (e.g. aiengineered.co.uk in Cloudflare), then add edge function
     secrets `HACH_RESEND_KEY`, `HACH_MAIL_FROM` (e.g. `Nails by Hach <bookings@aiengineered.co.uk>`) and `HACH_REPLY_TO`.
   - SMS: Twilio account, then `HACH_TWILIO_SID`, `HACH_TWILIO_TOKEN`, `HACH_TWILIO_FROM` (`NailsByHach` or a +44 number).
   - Set Rachel's alert email or mobile in Dashboard > Settings > Messages.
5. **Calendar**: Dashboard > Diary > "Add to iPhone calendar" on Rachel's phone.
6. **Domain**: `nailsbyhach.aiengineered.co.uk` (Cloudflare CNAME `nailsbyhach` to `bc4323f22b79ab03.vercel-dns-017.com`, DNS only, grey cloud).
   For her own domain later: add it to the Vercel project, set `siteUrl` in `site.config.json`, run
   `node tools/build.mjs`, and update "Website address used in messages" in Dashboard > Settings.
7. **Switch on Google**: set `"preview": false` in `site.config.json`, run `node tools/build.mjs`, commit. This removes
   the noindex tags and preview bar, opens robots.txt (including AI crawlers) and publishes the sitemap.
8. Submit the sitemap in Google Search Console, link the site from Instagram and a Google Business Profile, and paste the
   Google review link into Dashboard > Settings > Messages.

## Editing

Change `site.config.json` or `tools/content.mjs`, then run `node tools/build.mjs` (Node 18+, no installs) and commit.
CSS and JS are in `assets/`. The dashboard (`admin/`) and card page script are not generated.

## Photos

The gallery uses crops of Rachel's Instagram posts (`assets/img/work/`, 438 x 584) and her logo. Swap in her original
photos when she sends them for sharper images.
