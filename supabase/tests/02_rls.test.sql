-- Phase 01 T07: row-level security and private member columns.
begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

-- Fixture: household A (alice, bob) and household B (carol), one category each.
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
  ('ca000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Groceries',
   '11111111-1111-1111-1111-111111111111'),
  ('ca000000-0000-0000-0000-00000000000b', 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Groceries',
   '33333333-3333-3333-3333-333333333333');

-- Act as alice.
select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
set local role authenticated;

select is((select count(*)::int from household), 1, 'alice sees only her household');
select is((select count(*)::int from category), 1, 'alice sees only her household''s categories');
select is((select count(*)::int from member where id is not null), 2,
  'alice sees the two members of her household');
select is((select household_id from category limit 1), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'::uuid,
  'the visible category is household A''s');

-- BEFORE triggers run before the RLS WITH CHECK, and set_audit makes created_by alice,
-- so same_household refuses this first (alice belongs to A). RLS would refuse it next.
select throws_ok(
  $$insert into category (id, household_id, name) values
    (gen_random_uuid(), 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'Sneaky')$$,
  '23514', 'Linked member belongs to another household', 'alice cannot insert into household B');

select lives_ok(
  $$update category set name = 'Hacked', client_updated_at = now() + interval '1 minute'
    where id = 'ca000000-0000-0000-0000-00000000000b'$$,
  'updating household B''s row runs but matches nothing');

select throws_ok($$select code_hash from member$$, '42501', null, 'code_hash is not readable');
select throws_ok($$select failed_attempts from member$$, '42501', null, 'failed_attempts is not readable');
select throws_ok($$select locked_until from member$$, '42501', null, 'locked_until is not readable');
select throws_ok($$select * from member$$, '42501', null, 'select * on member is refused');

select throws_ok($$update member set code_hash = 'y' where id = auth.uid()$$, '42501', null,
  'alice cannot change her code hash');

select throws_ok(
  $$delete from category where id = 'ca000000-0000-0000-0000-00000000000a'$$,
  '42501', null, 'hard delete is refused');

set local role postgres;

select is((select name from category where id = 'ca000000-0000-0000-0000-00000000000b'), 'Groceries',
  'household B''s category is unchanged');

-- Act as carol: she cannot see household A.
select set_config('request.jwt.claims',
  '{"sub":"33333333-3333-3333-3333-333333333333","role":"authenticated"}', true);
set local role authenticated;

select is((select count(*)::int from category where household_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  0, 'carol sees nothing from household A');

set local role postgres;

-- No session at all (anon) sees nothing and can't write.
set local role anon;
select throws_ok($$select id from category$$, '42501', null, 'anon has no access');
set local role postgres;

select * from finish();
rollback;
