-- Phase 01 T03: username + 4-digit code check, used only by the `login` Edge Function.
--
-- Returns the member id on success and null on a wrong username or code. A wrong code
-- is counted (and locks the member for 15 minutes at 5) without raising, because an
-- exception would roll the counter back. A locked member gets the error 'locked' with
-- the seconds left in DETAIL; nothing is written in that case.

create function public.login_check(p_username text, p_code text)
returns uuid
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  m public.member%rowtype;
begin
  select * into m
  from public.member
  where username = lower(trim(p_username))
    and deleted_at is null
  for update;

  if not found then
    -- Spend the same bcrypt time as a real check so timing doesn't reveal usernames.
    perform extensions.crypt(coalesce(p_code, ''), extensions.gen_salt('bf'));
    return null;
  end if;

  if m.locked_until > now() then
    raise exception 'locked'
      using errcode = 'P0001',
            detail = ceil(extract(epoch from m.locked_until - now()))::int::text;
  end if;

  if p_code ~ '^\d{4}$' and m.code_hash = extensions.crypt(p_code, m.code_hash) then
    update public.member
    set failed_attempts = 0, locked_until = null
    where id = m.id;
    return m.id;
  end if;

  -- The 5th wrong code sets the lock and restarts the count, so after the lock expires
  -- the member gets 5 fresh tries rather than being locked again by one mistake.
  if m.failed_attempts + 1 >= 5 then
    update public.member
    set failed_attempts = 0, locked_until = now() + interval '15 minutes'
    where id = m.id;
  else
    update public.member
    set failed_attempts = m.failed_attempts + 1
    where id = m.id;
  end if;

  return null;
end;
$$;

revoke execute on function public.login_check(text, text) from public, anon, authenticated;
grant execute on function public.login_check(text, text) to service_role;
