-- Phase 01 T07: CHECK constraints from the core tables migration.
begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

-- Fixture: household A with alice; dave has an auth user but no member row yet.
insert into auth.users (id, email, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'alice@homeos.invalid', 'authenticated', 'authenticated'),
  ('44444444-4444-4444-4444-444444444444', 'dave@homeos.invalid', 'authenticated', 'authenticated');
insert into household (id, name) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'A');
insert into member (id, household_id, username, display_name, code_hash) values
  ('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'alice', 'Alice', 'x');
insert into account (id, household_id, name, kind, created_by) values
  ('ac000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Cash', 'cash',
   '11111111-1111-1111-1111-111111111111');

select throws_ok(
  $$insert into member (id, household_id, username, display_name, code_hash) values
    ('44444444-4444-4444-4444-444444444444', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Dave', 'Dave', 'x')$$,
  '23514', null, 'upper-case username is refused');

select throws_ok(
  $$insert into entity (id, household_id, name, type, billing, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Netflix', 'subscription', 'per_month',
     '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'subscription billed per month is refused (type x billing)');

select throws_ok(
  $$insert into entity (id, household_id, name, type, billing, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Milk', 'delivery', 'per_unit',
     '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'per-unit entity without unit/unit_scale is refused');

select throws_ok(
  $$insert into entity (id, household_id, name, type, billing, unit, unit_scale, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Cook', 'help', 'per_month', 'kg', 1000,
     '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'unit on a non-per-unit entity is refused');

select throws_ok(
  $$insert into entity (id, household_id, name, type, billing, unit, unit_scale, prorate, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Milk', 'delivery', 'per_unit', 'litre', 1000, true,
     '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'prorate on a per-unit entity is refused');

select lives_ok(
  $$insert into entity (id, household_id, name, type, billing, unit, unit_scale, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Milk', 'delivery', 'per_unit', 'litre', 1000,
     '11111111-1111-1111-1111-111111111111')$$,
  'a valid per-unit delivery is accepted');

select throws_ok(
  $$insert into account (id, household_id, name, kind, last4, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'HDFC', 'card', '12a4',
     '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'last4 that is not 4 digits is refused');

select throws_ok(
  $$insert into entity_rate (id, household_id, entity_id, rate_paise, effective_from, created_by)
    select gen_random_uuid(), household_id, id, -1, '2026-12-01', created_by from entity limit 1$$,
  '23514', null, 'negative rate is refused');

select throws_ok(
  $$insert into settlement (id, household_id, entity_id, month, created_by)
    select gen_random_uuid(), household_id, id, '2026-12-02', created_by from entity limit 1$$,
  '23514', null, 'settlement month not on the 1st is refused');

select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02', 'refund', 0,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111',
     '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'ledger amount of 0 is refused');

select throws_ok(
  $$insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id, created_by) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02', 'expense', -5000,
     'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111',
     '11111111-1111-1111-1111-111111111111')$$,
  '23514', null, 'expense without a category is refused');

select * from finish();
rollback;
