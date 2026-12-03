-- pgTAP tests for export_my_data(). Run: supabase test db
begin;
select plan(8);

insert into auth.users (id, email)
values
  ('11111111-1111-1111-1111-111111111111', 'alice@example.test'),
  ('22222222-2222-2222-2222-222222222222', 'bob@example.test');

insert into public.consents (user_id, kind, document_version)
values
  ('11111111-1111-1111-1111-111111111111', 'health_data', 'test'),
  ('22222222-2222-2222-2222-222222222222', 'health_data', 'test');

-- One scan each, written as the edge function would.
select public.ingest_normalized_scan(
  u.id,
  null,
  jsonb_build_object(
    'source', 'manual', 'provider_scan_id', 'p-' || u.n,
    'scanned_at', '2026-11-08T12:00:00Z', 'normalizer_version', 'manual-n1',
    'weight_g', 70000, 'fat_g', 7000, 'lean_g', 60000, 'body_fat_pct', 10,
    'regions', jsonb_build_array(jsonb_build_object('region', 'trunk', 'lean_g', 28000, 'fat_g', 2000)),
    'bone_density', '[]'::jsonb, 'percentiles', '[]'::jsonb))
from (values
  ('11111111-1111-1111-1111-111111111111'::uuid, 'a'),
  ('22222222-2222-2222-2222-222222222222'::uuid, 'b')) as u (id, n);

set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
select throws_ok(
  $$ select public.export_my_data() $$,
  '42501', null, 'anonymous users cannot export'
);

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);

select is(
  (select public.export_my_data() ->> 'format'),
  'obsessed-export-1',
  'the export names its format'
);
select is(
  (select jsonb_array_length(public.export_my_data() -> 'scans')),
  1,
  'Alice exports only her own scan'
);
select is(
  (select public.export_my_data() -> 'scans' -> 0 ->> 'provider_scan_id'),
  'p-a',
  'and it is hers'
);
select is(
  (select public.export_my_data() -> 'scans' -> 0 -> 'regions' -> 0 ->> 'lean_g'),
  '28000',
  'scans carry their regions'
);
select is(
  (select public.export_my_data() -> 'profile' ->> 'id'),
  '11111111-1111-1111-1111-111111111111',
  'the profile is the caller''s'
);
select is(
  (select jsonb_array_length(public.export_my_data() -> 'consents')),
  1,
  'consents are included'
);
select ok(
  (select not (public.export_my_data()::text like '%22222222-2222-2222-2222-222222222222%')),
  'nothing of Bob''s appears anywhere in Alice''s export'
);

select * from finish();
rollback;
