-- Phase 02 T04: pricing, repricing after rate changes (backdated, corrected, deleted),
-- locked months, settling and unlocking, Recalculate, the per-month rate rule,
-- the rrule check and monthly_spend.
begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

-- Household A: alice, bob. Household B: carol.
insert into auth.users (id, email, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'alice@homeos.invalid', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'bob@homeos.invalid', 'authenticated', 'authenticated'),
  ('33333333-3333-3333-3333-333333333333', 'carol@homeos.invalid', 'authenticated', 'authenticated');
insert into household (id, name) values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'A'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'B');
insert into member (id, household_id, username, display_name, code_hash) values
  ('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'alice', 'Alice', 'x'),
  ('22222222-2222-2222-2222-222222222222', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'bob', 'Bob', 'x'),
  ('33333333-3333-3333-3333-333333333333', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'carol', 'Carol', 'x');
insert into category (id, household_id, name, created_by) values
  ('ca000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Groceries & dairy',
   '11111111-1111-1111-1111-111111111111');
insert into account (id, household_id, name, kind, created_by) values
  ('ac000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Cash', 'cash',
   '11111111-1111-1111-1111-111111111111'),
  ('ac000000-0000-0000-0000-00000000000b', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'HDFC', 'bank',
   '11111111-1111-1111-1111-111111111111');
-- Milk (per unit), cook (per month, no proration), maid (per month, prorated), Netflix.
insert into entity (id, household_id, name, type, billing, unit, unit_scale, prorate, category_id,
                    default_account_id, created_by) values
  ('e0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Milk', 'delivery',
   'per_unit', 'litre', 1000, false, 'ca000000-0000-0000-0000-00000000000a',
   'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111'),
  ('e0000000-0000-0000-0000-00000000000b', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Cook', 'help',
   'per_month', null, null, false, null, null, '11111111-1111-1111-1111-111111111111'),
  ('e0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Maid', 'help',
   'per_month', null, null, true, null, null, '11111111-1111-1111-1111-111111111111'),
  ('e0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Netflix', 'subscription',
   'per_cycle', null, null, false, null, null, '11111111-1111-1111-1111-111111111111');
insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, created_by) values
  (fixed_id_rate('e0000000-0000-0000-0000-00000000000a', '2026-10-01'), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'e0000000-0000-0000-0000-00000000000a', 6800, '2026-10-01', '11111111-1111-1111-1111-111111111111'),
  (fixed_id_rate('e0000000-0000-0000-0000-00000000000b', '2026-10-01'), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
   'e0000000-0000-0000-0000-00000000000b', 450000, '2026-10-01', '11111111-1111-1111-1111-111111111111');

-- ---------------------------------------------------------------------------
-- price_entry
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
set local role authenticated;

insert into entry (id, household_id, entity_id, date, slot, status, qty, client_updated_at) values
  (fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-10-20', 'day'),
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', '2026-10-20', 'day',
   'done', 1000, clock_timestamp()),
  (fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-11-05', 'day'),
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', '2026-11-05', 'day',
   'done', 1000, clock_timestamp());
insert into entry (id, household_id, entity_id, date, slot, status, qty, rate_paise, rate_overridden,
                   client_updated_at) values
  (fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-11-25', 'day'),
   'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', '2026-11-25', 'day',
   'done', 1500, 6500, true, clock_timestamp());

create temp view milk as
  select date, rate_paise, rate_id, amount_paise from entry
  where entity_id = 'e0000000-0000-0000-0000-00000000000a';

select is((select amount_paise from milk where date = '2026-10-20'), 6800::bigint,
  'a per-unit entry is priced from rate history');
select is((select rate_id from milk where date = '2026-10-20'),
  fixed_id_rate('e0000000-0000-0000-0000-00000000000a', '2026-10-01'), 'and records the rate it used');
select is((select amount_paise from milk where date = '2026-11-25'), 9750::bigint,
  'a hand-set rate is kept: 1.5 L x 65.00');
select is((select rate_id from milk where date = '2026-11-25'), null::uuid,
  'a hand-set rate has no rate version');

select throws_ok(
  $$update entry set date = '2026-11-06', client_updated_at = clock_timestamp()
    where id = fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-11-05', 'day')$$,
  '23514', null, 'an entry''s date can''t be changed');

-- ---------------------------------------------------------------------------
-- settle_month and locked months
-- ---------------------------------------------------------------------------

select is((settle_month('e0000000-0000-0000-0000-00000000000a', '2026-10-15')).amount_due_paise, 6800::bigint,
  'settle_month freezes the bill');
select is((select settled_by from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-10-01'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'settled_by is the member who settled');
select is((select id from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-10-01'),
  fixed_id_settlement('e0000000-0000-0000-0000-00000000000a', '2026-10-01'), 'the settlement has its fixed id');
select isnt((select settled_at from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
             and month = '2026-10-01'), null::timestamptz, 'settled_at is set');

select throws_ok(
  $$insert into entry (id, household_id, entity_id, date, slot, status, qty, client_updated_at)
    values (fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-10-21', 'day'),
            'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', '2026-10-21',
            'day', 'done', 1000, clock_timestamp())$$,
  '23514', null, 'no new entries in a settled month');
select throws_ok(
  $$update entry set qty = 2000, client_updated_at = clock_timestamp() + interval '1 minute'
    where id = fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-10-20', 'day')$$,
  '23514', null, 'entries in a settled month can''t change');
select throws_ok(
  $$update entry set deleted_at = now(), client_updated_at = clock_timestamp() + interval '1 minute'
    where id = fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-10-20', 'day')$$,
  '23514', null, 'entries in a settled month can''t be deleted');

-- ---------------------------------------------------------------------------
-- Backdated rate from 15 Oct, by bob: October is settled, November is open.
-- ---------------------------------------------------------------------------

set local role postgres;
select set_config('request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
set local role authenticated;

insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, client_updated_at)
values (fixed_id_rate('e0000000-0000-0000-0000-00000000000a', '2026-10-15'),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', 7000, '2026-10-15',
        clock_timestamp() + interval '2 minutes')
on conflict (id) do update
  set rate_paise = excluded.rate_paise, deleted_at = excluded.deleted_at,
      client_updated_at = excluded.client_updated_at;

select is((select amount_paise from milk where date = '2026-11-05'), 7000::bigint,
  'a backdated rate reprices open months');
select is((select amount_paise from milk where date = '2026-10-20'), 6800::bigint,
  'a backdated rate leaves settled months alone');
select is((select amount_paise from milk where date = '2026-11-25'), 9750::bigint,
  'a backdated rate leaves hand-set rates alone');
select is((select amount_due_paise from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-10-01'), 6800::bigint, 'the settled bill stays frozen');

-- The same rate corrected for the same start date arrives as an upsert update.
insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, client_updated_at)
values (fixed_id_rate('e0000000-0000-0000-0000-00000000000a', '2026-10-15'),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', 7200, '2026-10-15',
        clock_timestamp() + interval '3 minutes')
on conflict (id) do update
  set rate_paise = excluded.rate_paise, deleted_at = excluded.deleted_at,
      client_updated_at = excluded.client_updated_at;

select is((select amount_paise from milk where date = '2026-11-05'), 7200::bigint,
  'correcting a rate (upsert update) reprices open-month entries');
select is((select rate_id from milk where date = '2026-11-05'),
  fixed_id_rate('e0000000-0000-0000-0000-00000000000a', '2026-10-15'), 'and points them at that rate');
select is(month_bill('e0000000-0000-0000-0000-00000000000a', '2026-11-01'), 16950::bigint,
  'November bill: 7200 + 9750');

-- ---------------------------------------------------------------------------
-- Unlock October, Recalculate, delete the rate, settle again.
-- ---------------------------------------------------------------------------

insert into settlement (id, household_id, entity_id, month, status, client_updated_at)
values (fixed_id_settlement('e0000000-0000-0000-0000-00000000000a', '2026-10-01'),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', '2026-10-01', 'open',
        clock_timestamp() + interval '4 minutes')
on conflict (id) do update set status = excluded.status, client_updated_at = excluded.client_updated_at;

select is((select amount_due_paise from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-10-01'), null::bigint, 'unlocking clears the frozen amount');
select is((select settled_at from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-10-01'), null::timestamptz, 'and settled_at');
select is((select amount_paise from milk where date = '2026-10-20'), 6800::bigint,
  'unlocking does not reprice');

select is(recalculate_month('e0000000-0000-0000-0000-00000000000a', '2026-10-01'), 7200::bigint,
  'Recalculate reprices the month and returns its bill');
select is((select amount_paise from milk where date = '2026-10-20'), 7200::bigint,
  'the entry now has the backdated rate');

update entity_rate set deleted_at = now(), client_updated_at = clock_timestamp() + interval '5 minutes'
where id = fixed_id_rate('e0000000-0000-0000-0000-00000000000a', '2026-10-15');

select is((select amount_paise from milk where date = '2026-10-20'), 6800::bigint,
  'deleting a rate reprices back to the previous one');
select is((select amount_paise from milk where date = '2026-11-05'), 6800::bigint,
  'in every open month');

select is((settle_month('e0000000-0000-0000-0000-00000000000a', '2026-10-01')).status, 'settled',
  'a month can be settled again');
select throws_ok(
  $$select recalculate_month('e0000000-0000-0000-0000-00000000000a', '2026-10-01')$$,
  '23514', null, 'Recalculate refuses a settled month');

-- A client sending a settled row can't choose the frozen amount or who settled it.
insert into settlement (id, household_id, entity_id, month, status, amount_due_paise, settled_by,
                        client_updated_at)
values (fixed_id_settlement('e0000000-0000-0000-0000-00000000000a', '2026-11-01'),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', '2026-11-01',
        'settled', 1, '11111111-1111-1111-1111-111111111111', clock_timestamp() + interval '6 minutes')
on conflict (id) do update
  set status = excluded.status, amount_due_paise = excluded.amount_due_paise,
      client_updated_at = excluded.client_updated_at;

select is((select amount_due_paise from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-11-01'), 16550::bigint, 'an upserted settled row freezes month_bill, not the client amount');
select is((select settled_by from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-11-01'), '22222222-2222-2222-2222-222222222222'::uuid,
  'settled_by is the member who settled, not the client value');

update settlement set amount_due_paise = 5, client_updated_at = clock_timestamp() + interval '7 minutes'
where id = fixed_id_settlement('e0000000-0000-0000-0000-00000000000a', '2026-11-01');
select is((select amount_due_paise from settlement where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-11-01'), 16550::bigint, 'a settled amount can''t be edited');

-- ---------------------------------------------------------------------------
-- Per-month rates start on the 1st unless prorated; schedules need a valid rrule.
-- ---------------------------------------------------------------------------

select throws_ok(
  $$insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, client_updated_at)
    values (fixed_id_rate('e0000000-0000-0000-0000-00000000000b', '2026-11-15'),
            'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000b', 500000,
            '2026-11-15', clock_timestamp())$$,
  '23514', null, 'a monthly rate without proration can''t start mid-month');
select lives_ok(
  $$insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, client_updated_at)
    values (fixed_id_rate('e0000000-0000-0000-0000-00000000000c', '2026-11-15'),
            'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000c', 450000,
            '2026-11-15', clock_timestamp())$$,
  'a prorated monthly rate can start mid-month');

select throws_ok(
  $$insert into entity_schedule (id, household_id, entity_id, rrule, effective_from, client_updated_at)
    values (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000d',
            'FREQ=MONTHLY', '2026-09-05', clock_timestamp())$$,
  '23514', null, 'a schedule without DTSTART is refused');
select lives_ok(
  $$insert into entity_schedule (id, household_id, entity_id, rrule, effective_from, client_updated_at)
    values (fixed_id_schedule('e0000000-0000-0000-0000-00000000000d', '2026-09-05'),
            'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000d',
            E'DTSTART:20260905\nRRULE:FREQ=MONTHLY', '2026-09-05', clock_timestamp())$$,
  'a schedule with DTSTART and a supported rule is accepted');

-- ---------------------------------------------------------------------------
-- monthly_spend
-- ---------------------------------------------------------------------------

-- Cook: settle October at 4500.00, then correct the rate for the same start date to 5000.00.
select settle_month('e0000000-0000-0000-0000-00000000000b', '2026-10-01');
insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, client_updated_at)
values (fixed_id_rate('e0000000-0000-0000-0000-00000000000b', '2026-10-01'),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000b', 500000, '2026-10-01',
        clock_timestamp() + interval '8 minutes')
on conflict (id) do update
  set rate_paise = excluded.rate_paise, client_updated_at = excluded.client_updated_at;

insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, category_id,
                    entity_id, settlement_id, transfer_group_id) values
  (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-05', 'renewal', -64900,
   'ac000000-0000-0000-0000-00000000000b', '22222222-2222-2222-2222-222222222222', null,
   'e0000000-0000-0000-0000-00000000000d', null, null),
  (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-01', 'expense', -50000,
   'ac000000-0000-0000-0000-00000000000a', '22222222-2222-2222-2222-222222222222',
   'ca000000-0000-0000-0000-00000000000a', null, null, null),
  (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02', 'refund', 10000,
   'ac000000-0000-0000-0000-00000000000a', '22222222-2222-2222-2222-222222222222',
   'ca000000-0000-0000-0000-00000000000a', null, null, null),
  (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02', 'bill_payment', -6800,
   'ac000000-0000-0000-0000-00000000000a', '22222222-2222-2222-2222-222222222222', null,
   'e0000000-0000-0000-0000-00000000000a',
   fixed_id_settlement('e0000000-0000-0000-0000-00000000000a', '2026-10-01'), null),
  (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02', 'transfer', -100000,
   'ac000000-0000-0000-0000-00000000000b', '22222222-2222-2222-2222-222222222222', null, null, null,
   '7e000000-0000-0000-0000-000000000001'),
  (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02', 'transfer', 100000,
   'ac000000-0000-0000-0000-00000000000a', '22222222-2222-2222-2222-222222222222', null, null, null,
   '7e000000-0000-0000-0000-000000000001');

create temp view spend as
  select entity_id, month, source, spend_paise, category_id, account_id from monthly_spend;

select is((select spend_paise from spend where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-10-01'), 6800::bigint, 'milk October: the frozen bill');
select is((select spend_paise from spend where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-11-01'), 16550::bigint, 'milk November: the frozen bill');
select is((select category_id from spend where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-11-01'), 'ca000000-0000-0000-0000-00000000000a'::uuid,
  'a bill carries its entity''s category');
select is((select account_id from spend where entity_id = 'e0000000-0000-0000-0000-00000000000a'
           and month = '2026-11-01'), 'ac000000-0000-0000-0000-00000000000a'::uuid,
  'and its default account');
select is((select spend_paise from spend where entity_id = 'e0000000-0000-0000-0000-00000000000b'
           and month = '2026-10-01'), 450000::bigint, 'cook October: frozen at 4500.00 despite the correction');
select is(month_bill('e0000000-0000-0000-0000-00000000000b', '2026-10-01'), 500000::bigint,
  'while the live bill is 5000.00');
select is((select spend_paise from spend where entity_id = 'e0000000-0000-0000-0000-00000000000b'
           and month = '2026-11-01'), 500000::bigint, 'cook November: the live bill');
select is((select count(*)::int from spend where entity_id = 'e0000000-0000-0000-0000-00000000000d'
           and source = 'bill'), 0, 'subscriptions count through the ledger, not as bills');
select is((select count(*)::int from spend where source in ('bill_payment', 'transfer')), 0,
  'bill payments and transfers are not spend');
select is((select sum(spend_paise)::bigint from spend where source <> 'bill' and month = '2026-12-01'),
  104900::bigint, 'December ledger spend: 649.00 renewal + 500.00 expense - 100.00 refund');

-- ---------------------------------------------------------------------------
-- Other households
-- ---------------------------------------------------------------------------

set local role postgres;
select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
set local role authenticated;

select throws_ok(
  $$select settle_month('e0000000-0000-0000-0000-00000000000a', '2026-12-01')$$,
  'P0002', null, 'another household can''t settle our month');
select throws_ok(
  $$select recalculate_month('e0000000-0000-0000-0000-00000000000a', '2026-12-01')$$,
  'P0002', null, 'or recalculate it');
select is(month_bill('e0000000-0000-0000-0000-00000000000a', '2026-11-01'), 0::bigint,
  'or see its bill');
select is((select count(*)::int from monthly_spend), 0, 'or its spending');

set local role postgres;
select * from finish();
rollback;
