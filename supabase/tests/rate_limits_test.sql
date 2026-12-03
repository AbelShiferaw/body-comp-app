-- pgTAP: take_rate_limit() counts hits per subject and bucket, and only the
-- service role can call it or see the table.
-- Run: supabase test db
begin;
select plan(11);

select ok(
  (select relrowsecurity from pg_class where oid = 'public.rate_limits'::regclass),
  'RLS is enabled on rate_limits'
);

set local role service_role;
select ok(public.take_rate_limit('user:a', 'ingest_scan', 2, 3600), 'first hit is allowed');
select ok(public.take_rate_limit('user:a', 'ingest_scan', 2, 3600), 'second hit is allowed');
select ok(not public.take_rate_limit('user:a', 'ingest_scan', 2, 3600), 'third hit is over the limit');
select ok(public.take_rate_limit('user:b', 'ingest_scan', 2, 3600), 'another subject has its own count');
select ok(public.take_rate_limit('user:a', 'join_waitlist', 2, 3600), 'another bucket has its own count');

-- An old window is cleared on the next hit and does not count.
insert into public.rate_limits (subject, bucket, window_start, hits)
values ('user:c', 'ingest_scan', now() - interval '2 hours', 99);
select ok(public.take_rate_limit('user:c', 'ingest_scan', 2, 3600), 'a past window does not count');
select is(
  (select count(*) from public.rate_limits where subject = 'user:c'),
  1::bigint, 'the past window is deleted'
);

select throws_ok(
  $$ select public.take_rate_limit('user:a', 'ingest_scan', 0, 3600) $$,
  '22023', null, 'a zero limit is refused'
);
reset role;

set local role authenticated;
set local request.jwt.claims = '{"sub": "11111111-1111-1111-1111-111111111111", "role": "authenticated"}';
select throws_ok(
  $$ select public.take_rate_limit('user:a', 'ingest_scan', 1000, 1) $$,
  '42501', null, 'users cannot call take_rate_limit'
);
select throws_ok(
  $$ delete from public.rate_limits $$,
  '42501', null, 'users cannot touch the table'
);
reset role;

select * from finish();
rollback;
