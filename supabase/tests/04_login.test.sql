-- Phase 01 T07: login_check (bcrypt compare, failure count, 15-minute lock).
begin;
-- `supabase test db --remote` connects as a temporary CLI login role; act as postgres.
set local role postgres;
set local search_path = public, extensions;
select no_plan();

insert into auth.users (id, email, aud, role) values
  ('11111111-1111-1111-1111-111111111111', 'alice@homeos.invalid', 'authenticated', 'authenticated');
insert into household (id, name) values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'A');
insert into member (id, household_id, username, display_name, code_hash) values
  ('11111111-1111-1111-1111-111111111111', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'alice', 'Alice',
   crypt('1234', gen_salt('bf', 4)));

select is(login_check('alice', '1234'), '11111111-1111-1111-1111-111111111111'::uuid,
  'right code returns the member id');
select is(login_check('  ALICE ', '1234'), '11111111-1111-1111-1111-111111111111'::uuid,
  'username is trimmed and lower-cased');
select is(login_check('nobody', '1234'), null::uuid, 'unknown username returns null');
select is(login_check('alice', '12345'), null::uuid, 'a code that is not 4 digits fails');

-- That last call counted as one failure; add three more (4 in all).
do $$ begin perform login_check('alice', '0000') from generate_series(1, 3); end $$;
select is((select failed_attempts from member where username = 'alice'), 4, 'failures are counted');
select is((select locked_until from member where username = 'alice'), null::timestamptz,
  'four failures do not lock');

select is(login_check('alice', '1234'), '11111111-1111-1111-1111-111111111111'::uuid,
  'right code still works after four failures');
select is((select failed_attempts from member where username = 'alice'), 0, 'success resets the count');

do $$ begin perform login_check('alice', '0000') from generate_series(1, 5); end $$;
select is((select locked_until from member where username = 'alice'), now() + interval '15 minutes',
  'five failures lock for 15 minutes');

select throws_ok($$select login_check('alice', '1234')$$, 'P0001', 'locked',
  'a locked member is refused even with the right code');

update member set locked_until = now() - interval '1 second' where username = 'alice';
select is(login_check('alice', '1234'), '11111111-1111-1111-1111-111111111111'::uuid,
  'the right code works again once the lock has passed');

-- Only the Edge Function (service_role) may call it.
set local role authenticated;
select throws_ok($$select login_check('alice', '1234')$$, '42501', null,
  'authenticated cannot call login_check');
set local role postgres;
set local role anon;
select throws_ok($$select login_check('alice', '1234')$$, '42501', null,
  'anon cannot call login_check');
set local role postgres;

select * from finish();
rollback;
