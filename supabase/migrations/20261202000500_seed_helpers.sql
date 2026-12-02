-- Phase 01 T05: server-side half of the household seed (supabase/seed/create_household.mjs).
-- The script creates the auth.users rows through the admin API, then calls this function
-- with their ids. service_role only. Safe to re-run: it reuses the household of any
-- existing member, updates names, and re-hashes the codes (so it also resets a code).
--
-- p_members: [{ "id": uuid, "username": text, "display_name": text, "code": "1234" }, ...]

create function public.seed_household(p_name text, p_members jsonb)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  hid      uuid;
  m        jsonb;
  first_id uuid;
  cat      text;
begin
  if jsonb_typeof(p_members) <> 'array' or jsonb_array_length(p_members) = 0 then
    raise exception 'p_members must be a non-empty array';
  end if;

  for m in select * from jsonb_array_elements(p_members) loop
    if coalesce(m ->> 'code', '') !~ '^\d{4}$' then
      raise exception 'Code for % must be 4 digits', m ->> 'username';
    end if;
  end loop;

  select mem.household_id into hid
  from public.member mem
  where mem.username in (
    select lower(e ->> 'username') from jsonb_array_elements(p_members) e
  )
  limit 1;

  if hid is null then
    hid := gen_random_uuid();
    insert into public.household (id, name) values (hid, p_name);
  else
    update public.household set name = p_name where id = hid and name <> p_name;
  end if;

  for m in select * from jsonb_array_elements(p_members) loop
    insert into public.member (id, household_id, username, display_name, code_hash)
    values (
      (m ->> 'id')::uuid,
      hid,
      lower(m ->> 'username'),
      m ->> 'display_name',
      extensions.crypt(m ->> 'code', extensions.gen_salt('bf'))
    )
    on conflict (id) do update
      set household_id    = excluded.household_id,
          username        = excluded.username,
          display_name    = excluded.display_name,
          code_hash       = excluded.code_hash,
          failed_attempts = 0,
          locked_until    = null,
          deleted_at      = null;
  end loop;

  -- Default rows are recorded as created by the first member.
  first_id := (p_members -> 0 ->> 'id')::uuid;

  foreach cat in array array[
    'Groceries & dairy', 'Household help', 'Subscriptions', 'Utilities', 'Other'
  ] loop
    insert into public.category (id, household_id, name, created_by)
    values (gen_random_uuid(), hid, cat, first_id)
    on conflict (household_id, name) do nothing;
  end loop;

  -- A joint cash account (owner_member_id null = joint).
  insert into public.account (id, household_id, name, kind, created_by)
  values (gen_random_uuid(), hid, 'Cash', 'cash', first_id)
  on conflict (household_id, name) do nothing;

  return hid;
end;
$$;

revoke execute on function public.seed_household(text, jsonb) from public, anon, authenticated;
grant execute on function public.seed_household(text, jsonb) to service_role;
