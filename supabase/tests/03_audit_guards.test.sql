-- Phase 01 T07: set_audit, same_household, ledger append-only, account delete guard.
begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

-- Fixture: household A (alice, bob) with an account; household B (carol) with a category.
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
insert into account (id, household_id, name, kind, created_by) values
  ('ac000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Cash', 'cash',
   '11111111-1111-1111-1111-111111111111'),
  ('ac000000-0000-0000-0000-0000000000a2', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Unused', 'wallet',
   '11111111-1111-1111-1111-111111111111');
insert into category (id, household_id, name, created_by) values
  ('ca000000-0000-0000-0000-00000000000b', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Groceries',
   '33333333-3333-3333-3333-333333333333');

-- ---- set_audit -------------------------------------------------------------

select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
set local role authenticated;

insert into category (id, household_id, name, created_at, created_by, updated_by) values
  ('ca000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Groceries',
   '2000-01-01', '22222222-2222-2222-2222-222222222222', '22222222-2222-2222-2222-222222222222');

select is((select created_by from category where id = 'ca000000-0000-0000-0000-00000000000a'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'insert: client created_by is replaced by auth.uid()');
select is((select created_at from category where id = 'ca000000-0000-0000-0000-00000000000a'),
  now(), 'insert: client created_at is replaced by now()');
select is((select updated_by from category where id = 'ca000000-0000-0000-0000-00000000000a'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'insert: updated_by is the caller');

set local role postgres;
select set_config('request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
set local role authenticated;

update category
set name = 'Groceries & dairy',
    created_at = '2001-01-01',
    created_by = '22222222-2222-2222-2222-222222222222',
    client_updated_at = now() + interval '1 minute'
where id = 'ca000000-0000-0000-0000-00000000000a';

select is((select created_by from category where id = 'ca000000-0000-0000-0000-00000000000a'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'update: created_by is unchanged');
select is((select created_at from category where id = 'ca000000-0000-0000-0000-00000000000a'),
  now(), 'update: created_at is unchanged');
select is((select updated_by from category where id = 'ca000000-0000-0000-0000-00000000000a'),
  '22222222-2222-2222-2222-222222222222'::uuid, 'update: updated_by is the caller');
select is((select name from category where id = 'ca000000-0000-0000-0000-00000000000a'),
  'Groceries & dairy', 'update: the edit itself applied');

-- ---- same_household ---------------------------------------------------------

select throws_ok(
  $$insert into entity (id, household_id, name, type, billing, category_id) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Milk', 'delivery', 'per_month',
     'ca000000-0000-0000-0000-00000000000b')$$,
  '23514', null, 'linking another household''s category is refused');

select throws_ok(
  $$insert into account (id, household_id, name, kind, owner_member_id) values
    (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Carol''s', 'bank',
     '33333333-3333-3333-3333-333333333333')$$,
  '23514', null, 'another household''s member as owner is refused');

-- ---- ledger is append-only --------------------------------------------------

insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id) values
  ('1e000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02',
   'bill_payment', -12000, 'ac000000-0000-0000-0000-00000000000a', '22222222-2222-2222-2222-222222222222');

select is((select created_by from ledger where id = '1e000000-0000-0000-0000-000000000001'),
  '22222222-2222-2222-2222-222222222222'::uuid, 'ledger insert records the caller');

select throws_ok(
  $$update ledger set amount_paise = -1 where id = '1e000000-0000-0000-0000-000000000001'$$,
  '42501', null, 'member cannot update a ledger row');
select throws_ok(
  $$delete from ledger where id = '1e000000-0000-0000-0000-000000000001'$$,
  '42501', null, 'member cannot delete a ledger row');

-- ---- account with payments can be archived, not deleted ----------------------

select throws_ok(
  $$update account set deleted_at = now(), client_updated_at = now() + interval '2 minutes'
    where id = 'ac000000-0000-0000-0000-00000000000a'$$,
  '23514', null, 'soft-deleting an account with ledger rows is refused');

select lives_ok(
  $$update account set archived_at = now(), client_updated_at = now() + interval '2 minutes'
    where id = 'ac000000-0000-0000-0000-00000000000a'$$,
  'archiving an account with ledger rows works');

select lives_ok(
  $$update account set deleted_at = now(), client_updated_at = now() + interval '2 minutes'
    where id = 'ac000000-0000-0000-0000-0000000000a2'$$,
  'soft-deleting an unused account works');

set local role postgres;

select isnt((select archived_at from account where id = 'ac000000-0000-0000-0000-00000000000a'), null,
  'the used account is archived');
select isnt((select deleted_at from account where id = 'ac000000-0000-0000-0000-0000000000a2'), null,
  'the unused account is soft-deleted');

-- Even the table owner can't change ledger rows.
select throws_ok(
  $$update ledger set note = 'x' where id = '1e000000-0000-0000-0000-000000000001'$$,
  '42501', null, 'ledger update is refused for everyone');
select throws_ok(
  $$delete from ledger where id = '1e000000-0000-0000-0000-000000000001'$$,
  '42501', null, 'ledger delete is refused for everyone');

select * from finish();
rollback;
