-- Phase 01 T04: rules for the app's direct PostgREST writes (online-only V1).
--
-- The app upserts on id (Prefer: resolution=merge-duplicates), so two members writing
-- the same fixed-id row both land on one row. skip_stale_update makes the later edit win:
-- an update whose client_updated_at is not newer than the stored one is silently skipped
-- (the BEFORE trigger returns null), and PostgREST returns no row for it.
--
-- The check applies to client writes only (role authenticated). Server-side work such as
-- Phase 02 repricing and settle_month runs as the function owner and is never skipped.
--
-- Other write rules live elsewhere: set_audit keeps created_at/created_by (security
-- migration), ledger_append_only refuses ledger updates and deletes, and hard deletes
-- fail because authenticated has no DELETE privilege and there are no delete policies.

create function public.skip_stale_update()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user = 'authenticated'
     and new.client_updated_at <= old.client_updated_at then
    return null;
  end if;
  return new;
end;
$$;

revoke execute on function public.skip_stale_update() from public, anon, authenticated;

do $$
declare
  t text;
begin
  foreach t in array array[
    'category', 'account', 'entity', 'entity_schedule', 'entity_rate', 'entry', 'settlement'
  ] loop
    execute format(
      'create trigger t10_skip_stale_update before update on public.%I
         for each row execute function public.skip_stale_update()', t);
  end loop;
end;
$$;
