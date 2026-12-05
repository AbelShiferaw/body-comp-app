-- pgTAP: deleting a user the way the dashboard and the Auth admin API do
-- (as supabase_auth_admin) removes a user with scans and everything they
-- own. Run: supabase test db
begin;
select plan(4);

insert into auth.users (id, email)
values ('11111111-1111-1111-1111-111111111111', 'alice@example.test');
insert into public.consents (user_id, kind, document_version)
values ('11111111-1111-1111-1111-111111111111', 'health_data', 'v1');

set local role service_role;
select public.ingest_normalized_scan(
  '11111111-1111-1111-1111-111111111111',
  jsonb_build_object(
    'fetched_at', '2026-11-02T00:00:00Z',
    'payload', '{"entry": {}}'::jsonb,
    'content_sha256', repeat('a', 64)),
  $json${
    "source": "manual", "provider_scan_id": "scan-a",
    "scanned_at": "2026-11-01T12:00:00Z", "normalizer_version": "manual-n1",
    "fat_g": 16000, "lean_g": 60800, "regions": [],
    "bone_density": [], "percentiles": []
  }$json$::jsonb
);
reset role;

select is(
  (select count(*)::int from public.raw_payloads),
  1,
  'Alice has a scan with its raw payload'
);

set local role supabase_auth_admin;
select lives_ok(
  $$ delete from auth.users where id = '11111111-1111-1111-1111-111111111111' $$,
  'the Auth admin can delete a user who has scans'
);
reset role;

select is(
  (select count(*)::int from public.scans) + (select count(*)::int from public.raw_payloads),
  0,
  'her scans and raw payloads are gone'
);
select is(
  (select count(*)::int from public.deleted_provider_scans),
  0,
  'and no tombstones are left'
);

select * from finish();
