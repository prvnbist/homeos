-- Reset the test household ("Test Home", members test-a and test-b) to its freshly
-- seeded state, for agent and manual app tests. Run against the hosted dev project:
--
--   npx -y supabase@3.5.0 db query --remote --yes -f supabase/seed/reset_test_household.sql
--
-- Keeps the household, its members and their codes. Deletes every data row (entities,
-- schedules, rates, entries, settlements, ledger), replaces categories and accounts with
-- the defaults seed_household creates, and clears login lockouts. One statement: on any
-- error nothing changes.
--
-- The household is found through the member test-a, and the script refuses to run if that
-- household has any member whose username doesn't start with "test-", so it can never
-- touch the real household. The default lists below copy seed_household
-- (migrations/20261202000500_seed_helpers.sql): keep them in step.

do $$
declare
  hid      uuid;
  first_id uuid;
  cat      text;
  n_ledger int; n_settlement int; n_entry int; n_rate int; n_schedule int; n_entity int;
  n_category int; n_account int;
begin
  -- db query --remote connects as a temporary login role.
  perform set_config('role', 'postgres', true);

  select household_id into hid from public.member where username = 'test-a';
  if hid is null then
    raise exception 'No test household: member test-a not found. Seed it first (see .docs/test-household.md).';
  end if;

  if exists (
    select 1 from public.member where household_id = hid and username not like 'test-%'
  ) then
    raise exception 'Household % has non-test members; refusing to reset it.', hid;
  end if;

  -- ledger is append-only by trigger; lift it for this transaction only.
  alter table public.ledger disable trigger t10_ledger_append_only;

  delete from public.ledger          where household_id = hid; get diagnostics n_ledger = row_count;
  delete from public.settlement      where household_id = hid; get diagnostics n_settlement = row_count;
  delete from public.entry           where household_id = hid; get diagnostics n_entry = row_count;
  delete from public.entity_rate     where household_id = hid; get diagnostics n_rate = row_count;
  delete from public.entity_schedule where household_id = hid; get diagnostics n_schedule = row_count;
  delete from public.entity          where household_id = hid; get diagnostics n_entity = row_count;

  alter table public.ledger enable trigger t10_ledger_append_only;

  delete from public.category where household_id = hid; get diagnostics n_category = row_count;
  delete from public.account  where household_id = hid; get diagnostics n_account = row_count;

  -- Members: restore and unlock. Codes are left as seeded.
  update public.member
     set failed_attempts = 0, locked_until = null, deleted_at = null
   where household_id = hid;

  -- Defaults, as seed_household creates them: recorded as created by the first member.
  select id into first_id from public.member where household_id = hid order by username limit 1;

  foreach cat in array array[
    'Groceries & dairy', 'Household help', 'Subscriptions', 'Utilities', 'Other'
  ] loop
    insert into public.category (id, household_id, name, created_by)
    values (gen_random_uuid(), hid, cat, first_id);
  end loop;

  insert into public.account (id, household_id, name, kind, created_by)
  values (gen_random_uuid(), hid, 'Cash', 'cash', first_id);

  raise notice 'Test household % reset. Deleted ledger=%, settlement=%, entry=%, entity_rate=%, entity_schedule=%, entity=%, category=%, account=%; defaults restored.',
    hid, n_ledger, n_settlement, n_entry, n_rate, n_schedule, n_entity, n_category, n_account;
end
$$;
