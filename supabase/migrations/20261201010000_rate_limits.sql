-- Fixed-window rate limits for edge functions. Server-only, like
-- feature_flags: RLS on, no policies, no grants. Only the service role (edge
-- functions) can count a hit, through take_rate_limit().
--
-- A subject is an opaque key such as 'user:<uuid>' or 'ip:<hmac>' (never a
-- raw IP or email). Rows last one window; each call clears the subject's
-- older windows, so the table stays small without a cron job.

create table public.rate_limits (
  subject text not null check (length(subject) between 1 and 128),
  bucket text not null check (bucket ~ '^[a-z_]{1,40}$'),
  window_start timestamptz not null,
  hits integer not null check (hits > 0),
  primary key (subject, bucket, window_start)
);

comment on table public.rate_limits is 'Per-subject hit counts for edge-function rate limits. Written only via take_rate_limit().';

alter table public.rate_limits enable row level security;
revoke all on public.rate_limits from anon, authenticated;

-- Counts one hit and returns true while the subject is within p_limit hits
-- for the current window of p_window_seconds.
create function public.take_rate_limit(
  p_subject text,
  p_bucket text,
  p_limit integer,
  p_window_seconds integer
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_start timestamptz;
  v_hits integer;
begin
  if p_limit < 1 or p_window_seconds < 1 then
    raise exception 'limit and window must be positive' using errcode = '22023';
  end if;
  v_start := to_timestamp(
    floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds
  );

  delete from public.rate_limits
  where subject = p_subject and bucket = p_bucket and window_start < v_start;

  insert into public.rate_limits as r (subject, bucket, window_start, hits)
  values (p_subject, p_bucket, v_start, 1)
  on conflict (subject, bucket, window_start)
    do update set hits = r.hits + 1
  returning r.hits into v_hits;

  return v_hits <= p_limit;
end;
$$;

comment on function public.take_rate_limit is 'Counts one hit for (subject, bucket) and returns whether it is within the limit for the current window. Service role only.';

revoke all on function public.take_rate_limit(text, text, integer, integer) from public, anon, authenticated;
grant execute on function public.take_rate_limit(text, text, integer, integer) to service_role;

-- The website now goes through the join-waitlist edge function, which checks
-- a CAPTCHA and rate-limits before calling join_waitlist() as the service
-- role. Close the direct route so nobody can call the RPC around those checks.
revoke execute on function public.join_waitlist(text, text, text, text) from public, anon, authenticated;
grant execute on function public.join_waitlist(text, text, text, text) to service_role;
