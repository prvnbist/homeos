-- Phase 01 T07: upserts the way PostgREST sends them (on conflict (id) do update),
-- later-edit-wins, ledger insert-or-ignore, rule violations as errors.
begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

insert into auth.users (id, email, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'alice@homeos.invalid', 'authenticated', 'authenticated'),
  ('22222222-2222-2222-2222-222222222222', 'bob@homeos.invalid', 'authenticated', 'authenticated');
insert into household (id, name) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'A');
insert into member (id, household_id, username, display_name, code_hash) values
  ('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'alice', 'Alice', 'x'),
  ('22222222-2222-2222-2222-222222222222', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'bob', 'Bob', 'x');
insert into account (id, household_id, name, kind, created_by) values
  ('ac000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Cash', 'cash',
   '11111111-1111-1111-1111-111111111111');
insert into entity (id, household_id, name, type, billing, unit, unit_scale, created_by) values
  ('e0000000-0000-0000-0000-00000000000a', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'Milk', 'delivery',
   'per_unit', 'litre', 1000, '11111111-1111-1111-1111-111111111111');

-- The same fixed-id entry, written by alice and then by bob with a later edit.
select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
set local role authenticated;

insert into entry (id, household_id, entity_id, date, slot, status, qty, client_updated_at)
values ('e1000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        'e0000000-0000-0000-0000-00000000000a', '2026-12-02', 'day', 'done', 1000,
        '2026-12-02 07:00+05:30')
on conflict (id) do update
  set qty = excluded.qty, status = excluded.status, client_updated_at = excluded.client_updated_at;

set local role postgres;
select set_config('request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}', true);
set local role authenticated;

insert into entry (id, household_id, entity_id, date, slot, status, qty, client_updated_at)
values ('e1000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        'e0000000-0000-0000-0000-00000000000a', '2026-12-02', 'day', 'done', 2000,
        '2026-12-02 07:05+05:30')
on conflict (id) do update
  set qty = excluded.qty, status = excluded.status, client_updated_at = excluded.client_updated_at;

select is((select count(*)::int from entry where entity_id = 'e0000000-0000-0000-0000-00000000000a'),
  1, 'two upserts of one fixed id give one row');
select is((select qty from entry where id = 'e1000000-0000-0000-0000-000000000001'), 2000::bigint,
  'the later edit wins');
select is((select created_by from entry where id = 'e1000000-0000-0000-0000-000000000001'),
  '11111111-1111-1111-1111-111111111111'::uuid, 'created_by stays with the first writer');
select is((select updated_by from entry where id = 'e1000000-0000-0000-0000-000000000001'),
  '22222222-2222-2222-2222-222222222222'::uuid, 'updated_by is the later writer');

-- Alice's phone sends an older edit late: it is skipped.
set local role postgres;
select set_config('request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
set local role authenticated;

insert into entry (id, household_id, entity_id, date, slot, status, qty, client_updated_at)
values ('e1000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
        'e0000000-0000-0000-0000-00000000000a', '2026-12-02', 'day', 'done', 500,
        '2026-12-02 07:01+05:30')
on conflict (id) do update
  set qty = excluded.qty, status = excluded.status, client_updated_at = excluded.client_updated_at;

select is((select qty from entry where id = 'e1000000-0000-0000-0000-000000000001'), 2000::bigint,
  'an older edit is skipped');

update entry set qty = 700 where id = 'e1000000-0000-0000-0000-000000000001';
select is((select qty from entry where id = 'e1000000-0000-0000-0000-000000000001'), 2000::bigint,
  'an update without a newer client_updated_at is skipped');

-- Soft delete is an update with a newer timestamp.
update entry set deleted_at = now(), client_updated_at = '2026-12-02 08:00+05:30'
where id = 'e1000000-0000-0000-0000-000000000001';
select isnt((select deleted_at from entry where id = 'e1000000-0000-0000-0000-000000000001'),
  null::timestamptz, 'soft delete applies');

select throws_ok(
  $$delete from entry where id = 'e1000000-0000-0000-0000-000000000001'$$,
  '42501', null, 'hard delete is refused');

-- Ledger: a retried insert is ignored, not duplicated.
insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id)
values ('1e000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02',
        'bill_payment', -6000, 'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111')
on conflict do nothing;
insert into ledger (id, household_id, date, kind, amount_paise, account_id, member_id)
values ('1e000000-0000-0000-0000-000000000001', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', '2026-12-02',
        'bill_payment', -6000, 'ac000000-0000-0000-0000-00000000000a', '11111111-1111-1111-1111-111111111111')
on conflict do nothing;
select is((select count(*)::int from ledger), 1, 'a retried ledger insert does not duplicate');

-- A rule violation comes back as an error the app can show.
select throws_ok(
  $$insert into entry (id, household_id, entity_id, date, slot, status, client_updated_at)
    values (gen_random_uuid(), 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
            'e0000000-0000-0000-0000-00000000000a', '2026-12-03', 'day', 'maybe', now())
    on conflict (id) do update set status = excluded.status$$,
  '23514', null, 'a rule violation raises an error');

set local role postgres;

select * from finish();
rollback;
