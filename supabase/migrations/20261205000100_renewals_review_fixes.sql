-- Phase 06 review fixes: renewals survive a missed cron run, and an account a subscription
-- (or any entity) is charged to can't be deleted.

-- ---------------------------------------------------------------------------
-- create_recent_renewals: runs create_renewals for each of the last p_days days and today,
-- oldest first. create_renewals uses fixed ids and leaves recorded (or removed) renewals
-- alone, so days already done add nothing; a day the job missed (project paused, a failed
-- run) is recorded on the next run, as month_bill already projects it.
-- ---------------------------------------------------------------------------

create function public.create_recent_renewals(
  p_through date default (now() at time zone 'Asia/Kolkata')::date,
  p_days int default 7
)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  d date;
  n int := 0;
begin
  if p_days is null or p_days < 0 then
    raise exception 'p_days must be zero or more' using errcode = '22023';
  end if;
  for d in
    select gs::date
    from generate_series(p_through - p_days, p_through, interval '1 day') as gs
  loop
    n := n + public.create_renewals(d);
  end loop;
  return n;
end;
$$;

-- Server-only, like create_renewals.
revoke execute on function public.create_recent_renewals(date, int) from public, anon, authenticated;

-- cron.schedule replaces the job of the same name.
select cron.schedule('create-renewals', '40 18 * * *', $$select public.create_recent_renewals()$$);

-- ---------------------------------------------------------------------------
-- guard_account_delete: also refuse while a live entity uses the account as its default,
-- so renewals are never charged to a deleted account.
-- ---------------------------------------------------------------------------

create or replace function public.guard_account_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_name text;
begin
  if old.deleted_at is null and new.deleted_at is not null then
    if exists (select 1 from public.ledger l where l.account_id = new.id) then
      raise exception 'This account has payments, so it can''t be deleted. Archive it instead.'
        using errcode = '23514';
    end if;
    select e.name into v_name
    from public.entity e
    where e.default_account_id = new.id and e.deleted_at is null
    order by e.name
    limit 1;
    if v_name is not null then
      raise exception '% is charged to this account. Pick another account for it, or archive this one.', v_name
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;
