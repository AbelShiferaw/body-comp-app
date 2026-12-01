-- Export my data (HLD "Security, privacy and consent": export gives all
-- scans, regions and estimates). One JSON document of everything the app
-- stores for the caller. Runs as the caller (security invoker), so RLS limits
-- every query to their own rows; the explicit user_id filters only make that
-- plain. Server-only tables (feature flags, allowlist, waitlist) are not
-- user data the app holds for them and are left out.

create function public.export_my_data()
returns jsonb
language plpgsql
stable
security invoker
set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null then
    raise exception 'not signed in' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'format', 'obsessed-export-1',
    'exported_at', now(),
    'profile', (select to_jsonb(p) from public.profiles p where p.id = uid),
    'consents', coalesce((
      select jsonb_agg(to_jsonb(c) - 'user_id' order by c.granted_at)
      from public.consents c where c.user_id = uid), '[]'),
    'provider_connections', coalesce((
      select jsonb_agg(to_jsonb(pc) - 'user_id' order by pc.linked_at)
      from public.provider_connections pc where pc.user_id = uid), '[]'),
    'sync_runs', coalesce((
      select jsonb_agg(to_jsonb(r) - 'user_id' order by r.started_at)
      from public.sync_runs r where r.user_id = uid), '[]'),
    'scans', coalesce((
      select jsonb_agg(
        (to_jsonb(s) - 'user_id') || jsonb_build_object(
          'regions', coalesce((
            select jsonb_agg(to_jsonb(x) - 'user_id' - 'scan_id' order by x.region)
            from public.scan_regions x where x.scan_id = s.id), '[]'),
          'bone_density', coalesce((
            select jsonb_agg(to_jsonb(x) - 'user_id' - 'scan_id' order by x.site)
            from public.bone_density x where x.scan_id = s.id), '[]'),
          'percentiles', coalesce((
            select jsonb_agg(to_jsonb(x) - 'user_id' - 'scan_id' order by x.metric)
            from public.percentiles x where x.scan_id = s.id), '[]'))
        order by s.scanned_at)
      from public.scans s where s.user_id = uid), '[]'),
    'raw_payloads', coalesce((
      select jsonb_agg(to_jsonb(r) - 'user_id' order by r.fetched_at)
      from public.raw_payloads r where r.user_id = uid), '[]'),
    'photo_sessions', coalesce((
      select jsonb_agg(to_jsonb(ps) - 'user_id' order by ps.captured_at)
      from public.photo_sessions ps where ps.user_id = uid), '[]'),
    'body_measurements', coalesce((
      select jsonb_agg(to_jsonb(m) - 'user_id' order by m.measured_at)
      from public.body_measurements m where m.user_id = uid), '[]')
  );
end;
$$;

revoke execute on function public.export_my_data() from public, anon;
grant execute on function public.export_my_data() to authenticated;
