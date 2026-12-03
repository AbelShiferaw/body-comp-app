# Security: auth, abuse limits and dashboard settings

What protects the backend, and the settings that live in dashboards rather than in this repo.

## What the code enforces

| Layer | Protection |
| --- | --- |
| Data | RLS on every table, per-user policies, pgTAP tests prove isolation (`supabase/tests/`). The app holds only the publishable key. |
| `ingest-scan` | Requires a user JWT, 256 KB body cap, consent and beta-flag checks, and **60 uploads per user per hour** (`INGEST_LIMIT_PER_HOUR`, answered with 429 `too_many_requests`). |
| `join-waitlist` | No JWT (the website calls it). Checks a **Turnstile** token when `TURNSTILE_SECRET_KEY` is set, then **5 signups per visitor IP per hour** and **1,000 per hour in total**. The IP is stored only as a keyed hash, for one hour. |
| Waitlist RPC | `join_waitlist()` is callable only by the service role, so nobody can go around the edge function's checks. |
| Rate-limit store | `public.rate_limits` + `take_rate_limit()`, service role only, fixed one-hour windows. |
| Sign-up / sign-in | Supabase Auth rate limits per IP, plus a Turnstile token on every email, Apple and Google sign-in once the app has `TURNSTILE_SITE_KEY` (see `app/config/README.md`). |
| Platform | Supabase's API gateway and Vercel's edge both have built-in DDoS protection; nothing to configure. |

Other tables the app writes directly (profile, consents, photo sessions, measurements) are limited by RLS to the user's own rows but not rate-limited. Add a trigger on `take_rate_limit()` if abuse shows up there.

## Turnstile (Cloudflare, free)

Create two widgets at **Cloudflare dashboard → Turnstile → Add widget**:

| Widget | Mode | Hostnames | Site key goes to | Secret key goes to |
| --- | --- | --- | --- | --- |
| Obsessed app | Invisible | the website's domain (the `*.vercel.app` one works until a custom domain exists) | `TURNSTILE_SITE_KEY` in the app's `APP_CONFIG` secret, plus `TURNSTILE_BASE_URL` = `https://<that hostname>/` | Supabase: **Authentication → Attack Protection → Enable CAPTCHA protection**, provider Turnstile |
| Obsessed website | Managed | the website's domain | Vercel env `NEXT_PUBLIC_TURNSTILE_SITE_KEY` | Supabase edge secret: `supabase secrets set TURNSTILE_SECRET_KEY=... --project-ref <ref>` (or **Edge Functions → Secrets**) |

**Order matters for the app.** Once CAPTCHA protection is on in Supabase Auth, every sign-up and sign-in without a token fails. Ship a build with `TURNSTILE_SITE_KEY` to every tester first, then switch it on.

The website can go in either order: `join-waitlist` skips the check while its secret is unset, and the form shows no widget while the site key is unset.

## Supabase dashboard settings

Project `pmzturwklwngfhrppgwe`. Menu names drift; search the dashboard if one moved.

| Where | Setting | Value |
| --- | --- | --- |
| Authentication → Rate Limits | Sign-ups and sign-ins | 30 per 5 min per IP (the default; lower to 15 if spam starts) |
| | Token refreshes | 150 per 5 min per IP (default) |
| | Token verifications | 30 per 5 min per IP (default) |
| | Emails sent | 2 per hour (fixed while on Supabase's built-in email) |
| Authentication → Sign In / Providers → Email | Minimum password length | 8, matching the app's copy |
| | Confirm email | Off for the beta; turn on before public launch |
| Authentication → Sign In / Providers | Anonymous sign-ins | Off |
| Authentication → Attack Protection | CAPTCHA | Turnstile, after the app build ships (above) |
| | Leaked password protection | On, if the plan offers it (Pro) |
| Organization → Billing → Cost Control | Spend cap | On, so traffic spikes cannot run up a bill |

## Still open

- Custom SMTP (needs a sending domain) lifts the 2 emails/hour limit and is needed for password reset at any scale.
