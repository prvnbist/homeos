-- Phase 06 T01 + T03: create_renewals (who, what, once, which subscriptions), the pg_cron
-- job, edit_renewal, and the ledger's reversal and transfer rules.
begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

-- Transfer checks run at commit; this test never commits, so check at each statement.
set constraints all immediate;

-- Household A: alice, bob.
insert into auth.users (id, email, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'alice@homeos.invalid', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'bob@homeos.invalid', 'authenticated', 'authenticated');
insert into household (id, name) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'A');
insert into member (id, household_id, username, display_name, code_hash) values
  ('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'alice', 'Alice', 'x'),
  ('22222222-2222-2222-2222-222222222222', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'bob', 'Bob', 'x');
insert into category (id, household_id, name, created_by) values
  ('ca000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Subscriptions',
   '11111111-1111-1111-1111-111111111111');
-- HDFC is alice's; the card is joint; Cash is joint.
insert into account (id, household_id, name, kind, owner_member_id, created_by) values
  ('ac000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'HDFC', 'bank',
   '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111'),
  ('ac000000-0000-0000-0000-00000000000b', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Card', 'card',
   null, '11111111-1111-1111-1111-111111111111'),
  ('ac000000-0000-0000-0000-00000000000c', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Cash', 'cash',
   null, '11111111-1111-1111-1111-111111111111');

-- Netflix (monthly on the 5th, HDFC), Prime (yearly 15 Jan, joint card, last edited by bob),
-- Broadband (monthly on the 1st, paused after 20 Dec), Old (cancelled, no last day),
-- NoCard (monthly on the 5th, no default account), Gone (deleted).
insert into entity (id, household_id, name, type, billing, status, ends_on, category_id,
                    default_account_id, created_by, deleted_at) values
  ('e0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Netflix',
   'subscription', 'per_cycle', 'active', null, 'ca000000-0000-0000-0000-00000000000a',
   'ac000000-0000-0000-0000-00000000000a', '22222222-2222-2222-2222-222222222222', null),
  ('e0000000-0000-0000-0000-00000000000b', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Prime',
   'subscription', 'per_cycle', 'active', null, null,
   'ac000000-0000-0000-0000-00000000000b', '22222222-2222-2222-2222-222222222222', null),
  ('e0000000-0000-0000-0000-00000000000c', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Broadband',
   'subscription', 'per_cycle', 'paused', '2026-12-20', null,
   'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111', null),
  ('e0000000-0000-0000-0000-00000000000d', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Old',
   'subscription', 'per_cycle', 'cancelled', null, null,
   'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111', null),
  ('e0000000-0000-0000-0000-00000000000e', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'NoCard',
   'subscription', 'per_cycle', 'active', null, null,
   null, '11111111-1111-1111-1111-111111111111', null),
  ('e0000000-0000-0000-0000-00000000000f', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Gone',
   'subscription', 'per_cycle', 'active', null, null,
   'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111', now());

insert into entity_schedule (id, household_id, entity_id, rrule, effective_from, created_by)
select fixed_id_schedule(v.entity, v.start), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', v.entity, v.rrule,
       v.start, '11111111-1111-1111-1111-111111111111'
from (values
  ('e0000000-0000-0000-0000-00000000000a'::uuid, E'DTSTART:20260905\nRRULE:FREQ=MONTHLY', '2026-09-05'::date),
  ('e0000000-0000-0000-0000-00000000000b'::uuid, E'DTSTART:20260115\nRRULE:FREQ=YEARLY', '2026-01-15'::date),
  ('e0000000-0000-0000-0000-00000000000c'::uuid, E'DTSTART:20260801\nRRULE:FREQ=MONTHLY', '2026-08-01'::date),
  ('e0000000-0000-0000-0000-00000000000d'::uuid, E'DTSTART:20260905\nRRULE:FREQ=MONTHLY', '2026-09-05'::date),
  ('e0000000-0000-0000-0000-00000000000e'::uuid, E'DTSTART:20260905\nRRULE:FREQ=MONTHLY', '2026-09-05'::date),
  ('e0000000-0000-0000-0000-00000000000f'::uuid, E'DTSTART:20260905\nRRULE:FREQ=MONTHLY', '2026-09-05'::date)
) as v(entity, rrule, start);

insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, created_by)
select fixed_id_rate(v.entity, v.start), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', v.entity, v.rate,
       v.start, '11111111-1111-1111-1111-111111111111'
from (values
  ('e0000000-0000-0000-0000-00000000000a'::uuid, 64900::bigint, '2026-09-05'::date),
  ('e0000000-0000-0000-0000-00000000000b'::uuid, 149900::bigint, '2026-01-15'::date),
  ('e0000000-0000-0000-0000-00000000000c'::uuid, 29900::bigint, '2026-08-01'::date),
  ('e0000000-0000-0000-0000-00000000000d'::uuid, 19900::bigint, '2026-09-05'::date),
  ('e0000000-0000-0000-0000-00000000000e'::uuid, 9900::bigint, '2026-09-05'::date),
  ('e0000000-0000-0000-0000-00000000000f'::uuid, 9900::bigint, '2026-09-05'::date)
) as v(entity, rate, start);

create temp view renewal_entries as
  select entity_id, date, id, status, amount_paise, rate_paise, created_by, updated_by
  from entry where slot = 'renewal';

-- ---------------------------------------------------------------------------
-- create_renewals
-- ---------------------------------------------------------------------------

select is(create_renewals('2026-12-05'), 2, 'on 5 Dec, Netflix and NoCard renew');

select is((select id from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal'),
  'the renewal entry has its fixed id');
select is((select status from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  'renewed', 'and status renewed');
select is((select amount_paise from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  64900::bigint, 'at the rate on file');
select is((select created_by from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'recorded as the HDFC owner (alice)');
select is((select updated_by from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'updated_by too');

select is((select id from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  fixed_id_ledger_renewal('e0000000-0000-0000-0000-00000000000a', '2026-12-05'),
  'the renewal ledger row has its fixed id');
select is((select amount_paise from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  -64900::bigint, 'money out, negative');
select is((select account_id from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  'ac000000-0000-0000-0000-00000000000a'::uuid, 'from the default account');
select is((select member_id from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'paid by the account owner');
select is((select created_by from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'created_by is the same member');
select is((select category_id from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  'ca000000-0000-0000-0000-00000000000a'::uuid, 'with the subscription''s category');
select is((select entry_id from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal'), 'linked to its entry');

select is((select count(*)::int from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000e'),
  1, 'without a default account the renewal entry is still recorded');
select is((select count(*)::int from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000e'),
  0, 'but no ledger row');
select is((select count(*)::int from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000d'),
  0, 'a cancelled subscription with no last day doesn''t renew');
select is((select count(*)::int from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000f'),
  0, 'a deleted subscription doesn''t renew');

select is(create_renewals('2026-12-05'), 0, 'a second run the same day creates nothing');
select is((select count(*)::int from renewal_entries where date = '2026-12-05'), 2, 'still two entries');
select is((select count(*)::int from ledger where date = '2026-12-05'), 1, 'and one ledger row');

select is(create_renewals('2026-12-06'), 0, 'nothing renews on 6 Dec');
select is(create_renewals('2026-12-01'), 1, 'on 1 Dec broadband renews (before its last day)');
select is(create_renewals('2027-01-01'), 0, 'on 1 Jan broadband is past its last day');

select is(create_renewals('2027-01-15'), 1, 'Prime renews on 15 Jan');
select is((select member_id from ledger where entity_id = 'e0000000-0000-0000-0000-00000000000b'),
  '22222222-2222-2222-2222-222222222222'::uuid,
  'a joint account records the member who last updated the subscription (bob)');
select is((select created_by from renewal_entries where entity_id = 'e0000000-0000-0000-0000-00000000000b'),
  '22222222-2222-2222-2222-222222222222'::uuid, 'on the entry too');

-- A removed renewal stays removed.
update entry set deleted_at = now(), client_updated_at = clock_timestamp()
where id = fixed_id_entry('e0000000-0000-0000-0000-00000000000e', '2026-12-05', 'renewal');
select is(create_renewals('2026-12-05'), 0, 'a renewal a member removed is not recreated');

-- A settled month is skipped without stopping the run.
insert into settlement (id, household_id, entity_id, month, status, created_by)
values (fixed_id_settlement('e0000000-0000-0000-0000-00000000000a', '2027-02-01'),
        'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'e0000000-0000-0000-0000-00000000000a', '2027-02-01',
        'settled', '11111111-1111-1111-1111-111111111111');
select is(create_renewals('2027-02-05'), 1, 'Netflix''s settled February is skipped; NoCard still renews');

-- A missed day is caught up by the next run.
select is(create_recent_renewals('2027-03-07', 7), 2,
  'a run on 7 Mar records the 5 Mar renewals it missed (Netflix and NoCard)');
select is((select count(*)::int from renewal_entries where date = '2027-03-05'), 2, 'two entries on 5 Mar');
select is((select count(*)::int from ledger where date = '2027-03-05'), 1, 'and Netflix''s ledger row');
select is(create_recent_renewals('2027-03-08', 7), 0, 'the next run adds nothing again');
select is(create_recent_renewals('2027-04-05', 0), 2, 'zero days back is just that day');
select throws_ok($$select create_recent_renewals('2027-04-05', -1)$$, '22023', null,
  'a negative look-back is refused');

select is((select schedule from cron.job where jobname = 'create-renewals'), '40 18 * * *',
  'pg_cron runs it at 18:40 UTC (00:10 IST)');
select is((select command from cron.job where jobname = 'create-renewals'),
  'select public.create_recent_renewals()', 'for today and the 7 days before it');

-- ---------------------------------------------------------------------------
-- As alice
-- ---------------------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
set local role authenticated;

select throws_ok($$select create_renewals('2026-12-05')$$, '42501', null,
  'members can''t run the renewals job');
select throws_ok($$select create_recent_renewals()$$, '42501', null,
  'or its catch-up');

-- edit_renewal
select is((edit_renewal(fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal'),
                        79900)).amount_paise, 79900::bigint, 'edit_renewal sets the entry''s amount');
select is((select count(*)::int from ledger
           where entry_id = fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal')),
  3, 'and adds a reversal and a new row');
select is((select amount_paise from ledger
           where reverses_id = fixed_id_ledger_renewal('e0000000-0000-0000-0000-00000000000a', '2026-12-05')),
  64900::bigint, 'the reversal undoes the original');
select is((select sum(amount_paise)::bigint from ledger
           where entry_id = fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal')),
  -79900::bigint, 'the renewal now nets to the new amount');
select is((select count(*)::int from ledger
           where entry_id = fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal')
             and (date <> '2026-12-05' or account_id <> 'ac000000-0000-0000-0000-00000000000a'
                  or member_id <> '11111111-1111-1111-1111-111111111111')),
  0, 'every row keeps the original''s date, account and member');

select edit_renewal(fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal'), 70000);
select is((select sum(amount_paise)::bigint from ledger
           where entry_id = fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal')),
  -70000::bigint, 'a second edit reverses the first correction');
select is(month_bill('e0000000-0000-0000-0000-00000000000a', '2026-12-01'), 70000::bigint,
  'the bill follows the entry');
select is((select sum(spend_paise)::bigint from monthly_spend
           where entity_id = 'e0000000-0000-0000-0000-00000000000a' and month = '2026-12-01'),
  70000::bigint, 'and so does spend');
select throws_ok(
  $$select edit_renewal(fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'day'), 1)$$,
  'P0002', null, 'only recorded renewals can be edited');
select throws_ok(
  $$select edit_renewal(fixed_id_entry('e0000000-0000-0000-0000-00000000000a', '2026-12-05', 'renewal'), -1)$$,
  '22023', null, 'amounts can''t be negative');

-- Reversals
insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, category_id) values
  ('1e000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-03', 'expense',
   -50000, 'ac000000-0000-0000-0000-00000000000c', '11111111-1111-1111-1111-111111111111',
   'ca000000-0000-0000-0000-00000000000a');

select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, category_id, reverses_id)
    values (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-03', 'expense', 40000,
            'ac000000-0000-0000-0000-00000000000c', '11111111-1111-1111-1111-111111111111',
            'ca000000-0000-0000-0000-00000000000a', '1e000000-0000-0000-0000-000000000001')$$,
  '23514', null, 'a reversal must have the opposite amount');
select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, category_id, reverses_id)
    values (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-03', 'expense', 50000,
            'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111',
            'ca000000-0000-0000-0000-00000000000a', '1e000000-0000-0000-0000-000000000001')$$,
  '23514', null, 'and the same account');
select lives_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, category_id, reverses_id)
    values ('1e000000-0000-0000-0000-000000000002', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-03',
            'expense', 50000, 'ac000000-0000-0000-0000-00000000000c', '11111111-1111-1111-1111-111111111111',
            'ca000000-0000-0000-0000-00000000000a', '1e000000-0000-0000-0000-000000000001')$$,
  'an exact reversal is accepted');
select is((select coalesce(sum(spend_paise), 0)::bigint from monthly_spend
           where source = 'expense' and month = '2026-12-01'), 0::bigint,
  'a reversed expense nets to zero spend');
select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, category_id, reverses_id)
    values (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-03', 'expense', 50000,
            'ac000000-0000-0000-0000-00000000000c', '11111111-1111-1111-1111-111111111111',
            'ca000000-0000-0000-0000-00000000000a', '1e000000-0000-0000-0000-000000000001')$$,
  '23514', null, 'a row is reversed only once');
select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, category_id, reverses_id)
    values (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-03', 'expense', -50000,
            'ac000000-0000-0000-0000-00000000000c', '11111111-1111-1111-1111-111111111111',
            'ca000000-0000-0000-0000-00000000000a', '1e000000-0000-0000-0000-000000000002')$$,
  '23514', null, 'a reversal can''t be reversed');

-- Transfers
select lives_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, transfer_group_id) values
    ('7e000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', -500000,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111', '7e000000-0000-0000-0000-000000000001'),
    ('7e000000-0000-0000-0000-00000000000b', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', 500000,
     'ac000000-0000-0000-0000-00000000000c', '11111111-1111-1111-1111-111111111111', '7e000000-0000-0000-0000-000000000001')$$,
  'a transfer HDFC -> Cash is two rows in one write');
select is((select count(*)::int from monthly_spend where source = 'transfer'), 0, 'transfers are not spend');
select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, transfer_group_id) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', -100,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111', '7e000000-0000-0000-0000-000000000002')$$,
  '23514', null, 'one leg alone is refused');
select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, transfer_group_id) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', -100,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111', '7e000000-0000-0000-0000-000000000003'),
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', 100,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111', '7e000000-0000-0000-0000-000000000003')$$,
  '23514', null, 'so is a transfer into the same account');
select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id)
    values (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', -100,
            'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'a transfer needs a transfer group');
select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, transfer_group_id,
                        reverses_id) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', 500000,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111',
     '7e000000-0000-0000-0000-000000000001', '7e000000-0000-0000-0000-00000000000a')$$,
  '23514', null, 'reversing one leg alone is refused');
select lives_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, transfer_group_id,
                        reverses_id) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', 500000,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111',
     '7e000000-0000-0000-0000-000000000001', '7e000000-0000-0000-0000-00000000000a'),
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-04', 'transfer', -500000,
     'ac000000-0000-0000-0000-00000000000c', '11111111-1111-1111-1111-111111111111',
     '7e000000-0000-0000-0000-000000000001', '7e000000-0000-0000-0000-00000000000b')$$,
  'reversing both legs together is accepted');

-- Accounts with history can be archived but not deleted (guard_account_delete).
select lives_ok(
  $$update account set archived_at = now(), client_updated_at = clock_timestamp()
    where id = 'ac000000-0000-0000-0000-00000000000c'$$,
  'a used account can be archived');
select throws_ok(
  $$update account set deleted_at = now(), client_updated_at = clock_timestamp() + interval '1 minute'
    where id = 'ac000000-0000-0000-0000-00000000000c'$$,
  '23514', null, 'but not deleted');

-- An account something is charged to can't be deleted either, even with no payments yet.
insert into account (id, household_id, name, kind) values
  ('ac000000-0000-0000-0000-00000000000d', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Spare', 'card');
update entity set default_account_id = 'ac000000-0000-0000-0000-00000000000d',
                  client_updated_at = clock_timestamp() + interval '1 hour'
where id = 'e0000000-0000-0000-0000-00000000000e';
select throws_ok(
  $$update account set deleted_at = now(), client_updated_at = clock_timestamp()
    where id = 'ac000000-0000-0000-0000-00000000000d'$$,
  '23514', 'NoCard is charged to this account. Pick another account for it, or archive this one.',
  'an account a subscription is charged to can''t be deleted');
update entity set default_account_id = null,
                  client_updated_at = clock_timestamp() + interval '2 hours'
where id = 'e0000000-0000-0000-0000-00000000000e';
select lives_ok(
  $$update account set deleted_at = now(), client_updated_at = clock_timestamp() + interval '1 minute'
    where id = 'ac000000-0000-0000-0000-00000000000d'$$,
  'once nothing uses it, it can be deleted');
select isnt((select deleted_at from account where id = 'ac000000-0000-0000-0000-00000000000d'), null,
  'and is');

set local role postgres;
select * from finish();
rollback;
