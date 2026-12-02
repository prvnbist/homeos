-- Phase 02 T03: the SQL money logic against the shared fixtures, the same JSON files the
-- Swift tests read (supabase/tests/fixtures, linked as shared/fixtures). psql runs the
-- tests from supabase/tests, so the paths below are relative to it.
\set money_json `cat fixtures/money.json`
\set fixed_ids_json `cat fixtures/fixed_ids.json`
\set rrule_json `cat fixtures/rrule.json`
\set bills_json `cat fixtures/bills.json`

begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

create temp table fixture (name text primary key, doc jsonb not null) on commit drop;
insert into fixture (name, doc) values
  ('money', :'money_json'),
  ('fixed_ids', :'fixed_ids_json'),
  ('rrule', :'rrule_json'),
  ('bills', :'bills_json');

select ok(
  (select jsonb_array_length(doc -> 'amount') > 0 from fixture where name = 'money')
  and (select jsonb_array_length(doc -> 'cases') > 0 from fixture where name = 'fixed_ids')
  and (select jsonb_array_length(doc -> 'valid') > 0 from fixture where name = 'rrule')
  and (select jsonb_array_length(doc -> 'scenarios') > 0 from fixture where name = 'bills'),
  'fixtures loaded');

-- ---------------------------------------------------------------------------
-- money.json
-- ---------------------------------------------------------------------------

select is(
  amount_paise((c ->> 'qty')::bigint, (c ->> 'rate_paise')::bigint, (c ->> 'unit_scale')::bigint),
  (c ->> 'amount_paise')::bigint,
  'amount: ' || (c ->> 'working'))
from fixture f, jsonb_array_elements(f.doc -> 'amount') c
where f.name = 'money';

select is(
  prorate_paise((c ->> 'rate_paise')::bigint, (c ->> 'days')::int, (c ->> 'cycle_days')::int),
  (c ->> 'amount_paise')::bigint,
  'prorate: ' || (c ->> 'working'))
from fixture f, jsonb_array_elements(f.doc -> 'prorate') c
where f.name = 'money';

-- ---------------------------------------------------------------------------
-- fixed_ids.json
-- ---------------------------------------------------------------------------

select is(fixed_id_namespace(), (doc ->> 'namespace')::uuid, 'fixed id namespace matches')
from fixture where name = 'fixed_ids';

select is(fixed_id(c ->> 'name'), (c ->> 'uuid')::uuid, 'fixed id: ' || (c ->> 'name'))
from fixture f, jsonb_array_elements(f.doc -> 'cases') c
where f.name = 'fixed_ids';

select is(fixed_id_entry((b ->> 'entity')::uuid, (b -> 'entry_day' ->> 'date')::date, 'day'),
          (b -> 'entry_day' ->> 'uuid')::uuid, 'fixed_id_entry day')
from (select doc -> 'builders' as b from fixture where name = 'fixed_ids') x;
select is(fixed_id_entry((b ->> 'entity')::uuid, (b -> 'entry_renewal' ->> 'date')::date, 'renewal'),
          (b -> 'entry_renewal' ->> 'uuid')::uuid, 'fixed_id_entry renewal')
from (select doc -> 'builders' as b from fixture where name = 'fixed_ids') x;
select is(fixed_id_settlement((b ->> 'entity')::uuid, (b -> 'settlement' ->> 'month')::date),
          (b -> 'settlement' ->> 'uuid')::uuid, 'fixed_id_settlement')
from (select doc -> 'builders' as b from fixture where name = 'fixed_ids') x;
select is(fixed_id_settlement((b ->> 'entity')::uuid, '2026-11-17'),
          (b -> 'settlement' ->> 'uuid')::uuid, 'fixed_id_settlement uses the 1st of the month')
from (select doc -> 'builders' as b from fixture where name = 'fixed_ids') x;
select is(fixed_id_rate((b ->> 'entity')::uuid, (b -> 'rate' ->> 'date')::date),
          (b -> 'rate' ->> 'uuid')::uuid, 'fixed_id_rate')
from (select doc -> 'builders' as b from fixture where name = 'fixed_ids') x;
select is(fixed_id_schedule((b ->> 'entity')::uuid, (b -> 'schedule' ->> 'date')::date),
          (b -> 'schedule' ->> 'uuid')::uuid, 'fixed_id_schedule')
from (select doc -> 'builders' as b from fixture where name = 'fixed_ids') x;
select is(fixed_id_ledger_renewal((b ->> 'entity')::uuid, (b -> 'ledger_renewal' ->> 'date')::date),
          (b -> 'ledger_renewal' ->> 'uuid')::uuid, 'fixed_id_ledger_renewal')
from (select doc -> 'builders' as b from fixture where name = 'fixed_ids') x;

-- ---------------------------------------------------------------------------
-- rrule.json
-- ---------------------------------------------------------------------------

select ok(rrule_valid(c ->> 'rrule'), 'valid rrule: ' || (c ->> 'name'))
from fixture f, jsonb_array_elements(f.doc -> 'valid') c
where f.name = 'rrule';

select is(
  array(
    select d
    from rrule_dates(c ->> 'rrule', (x ->> 'month')::date) as d
    where (c ->> 'from' is null or d >= (c ->> 'from')::date)
      and (c ->> 'until' is null or d <= (c ->> 'until')::date)
    order by d),
  array(select jsonb_array_elements_text(x -> 'dates')::date),
  'rrule dates: ' || (c ->> 'name') || ', ' || (x ->> 'month'))
from fixture f, jsonb_array_elements(f.doc -> 'valid') c, jsonb_array_elements(c -> 'expect') x
where f.name = 'rrule';

select ok(not rrule_valid(c ->> 'rrule'), 'invalid rrule: ' || (c ->> 'why'))
from fixture f, jsonb_array_elements(f.doc -> 'invalid') c
where f.name = 'rrule';

-- ---------------------------------------------------------------------------
-- bills.json: each scenario goes into the real tables (so price_entry and repricing run),
-- then month_bill must match every expected month.
-- ---------------------------------------------------------------------------

insert into auth.users (id, email, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'alice@homeos.invalid', 'authenticated', 'authenticated');
insert into household (id, name) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'A');
insert into member (id, household_id, username, display_name, code_hash) values
  ('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'alice', 'Alice', 'x');

create function pg_temp.load_scenario(s jsonb)
returns uuid
language plpgsql
as $$
declare
  hh  constant uuid := 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  mem constant uuid := '11111111-1111-1111-1111-111111111111';
  ent uuid := gen_random_uuid();
  x   jsonb;
begin
  insert into public.entity
    (id, household_id, name, type, billing, unit, unit_scale, prorate, status, ends_on, created_by)
  values
    (ent, hh, s ->> 'name', s -> 'entity' ->> 'type', s -> 'entity' ->> 'billing',
     s -> 'entity' ->> 'unit', (s -> 'entity' ->> 'unit_scale')::int,
     coalesce((s -> 'entity' ->> 'prorate')::boolean, false),
     coalesce(s -> 'entity' ->> 'status', 'active'), (s -> 'entity' ->> 'ends_on')::date, mem);

  -- Rates first, except backdated ones, which go in after the entries.
  for x in
    select value from jsonb_array_elements(s -> 'rates')
    where not coalesce((value ->> 'added_after_entries')::boolean, false)
  loop
    insert into public.entity_rate (id, household_id, entity_id, rate_paise, effective_from, deleted_at, created_by)
    values (public.fixed_id_rate(ent, (x ->> 'effective_from')::date), hh, ent,
            (x ->> 'rate_paise')::bigint, (x ->> 'effective_from')::date,
            case when (x ->> 'deleted')::boolean then now() end, mem);
  end loop;

  for x in select value from jsonb_array_elements(s -> 'schedules') loop
    insert into public.entity_schedule (id, household_id, entity_id, rrule, effective_from, deleted_at, created_by)
    values (public.fixed_id_schedule(ent, (x ->> 'effective_from')::date), hh, ent,
            x ->> 'rrule', (x ->> 'effective_from')::date,
            case when (x ->> 'deleted')::boolean then now() end, mem);
  end loop;

  for x in select value from jsonb_array_elements(s -> 'entries') loop
    insert into public.entry
      (id, household_id, entity_id, date, slot, status, qty, rate_paise, rate_overridden,
       amount_paise, deleted_at, created_by)
    values
      (case when x ->> 'slot' is null then gen_random_uuid()
            else public.fixed_id_entry(ent, (x ->> 'date')::date, x ->> 'slot') end,
       hh, ent, (x ->> 'date')::date, x ->> 'slot', x ->> 'status', (x ->> 'qty')::bigint,
       (x ->> 'rate_paise')::bigint, coalesce((x ->> 'rate_overridden')::boolean, false),
       coalesce((x ->> 'amount_paise')::bigint, 0),
       case when (x ->> 'deleted')::boolean then now() end, mem);
  end loop;

  for x in
    select value from jsonb_array_elements(s -> 'rates')
    where coalesce((value ->> 'added_after_entries')::boolean, false)
  loop
    insert into public.entity_rate (id, household_id, entity_id, rate_paise, effective_from, created_by)
    values (public.fixed_id_rate(ent, (x ->> 'effective_from')::date), hh, ent,
            (x ->> 'rate_paise')::bigint, (x ->> 'effective_from')::date, mem);
  end loop;

  return ent;
end;
$$;

create temp table scenario on commit drop as
select s as doc, pg_temp.load_scenario(s) as entity_id
from fixture f, jsonb_array_elements(f.doc -> 'scenarios') s
where f.name = 'bills';

select is(
  month_bill(entity_id, (x ->> 'month')::date),
  (x ->> 'amount_paise')::bigint,
  'bill: ' || (doc ->> 'name') || ', ' || (x ->> 'month') || ': ' || (x ->> 'working'))
from scenario, jsonb_array_elements(doc -> 'expect') x;

select * from finish();
rollback;
