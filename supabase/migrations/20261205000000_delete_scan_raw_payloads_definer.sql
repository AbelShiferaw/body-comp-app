-- Deleting a user from the dashboard or the Auth admin API failed for anyone
-- with a scan ("permission denied for table raw_payloads"): the cascade from
-- auth.users runs the scans delete trigger as supabase_auth_admin, which has
-- no rights on public tables. Found by the post-deploy smoke test.
--
-- Security definer, like remember_deleted_provider_scan(): the trigger only
-- removes the deleted scan's own payloads, which its owner may delete anyway.

create or replace function public.delete_scan_raw_payloads()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.raw_payloads r
  where r.user_id = old.user_id
    and r.source = old.source
    and r.provider_scan_id = old.provider_scan_id;
  return old;
end;
$$;

revoke execute on function public.delete_scan_raw_payloads() from public, anon, authenticated;
