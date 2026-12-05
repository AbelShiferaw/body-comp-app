-- pgTAP: the scans delete triggers run as their owner, so the cascade from
-- auth.users works when the Auth admin (supabase_auth_admin, which has no
-- rights on public tables) deletes a user who has scans. The real admin
-- delete is exercised end to end by tool/smoke/smoke_test.ts in CI.
-- Run: supabase test db
begin;
select plan(2);

select ok(
  (select prosecdef from pg_proc where oid = 'public.delete_scan_raw_payloads()'::regprocedure),
  'delete_scan_raw_payloads runs as its owner'
);
select ok(
  (select prosecdef from pg_proc where oid = 'public.remember_deleted_provider_scan()'::regprocedure),
  'remember_deleted_provider_scan runs as its owner'
);

select * from finish();
