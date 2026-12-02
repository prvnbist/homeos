-- Phase 02 T04: the server prices entries, reprices after rate changes, protects settled
-- months, freezes bills on settle, and exposes monthly spend.
--
-- Trigger order (BEFORE triggers fire alphabetically): t10 skip_stale_update, t20 audit,
-- t30 same_household, t40 guards, t50 price_entry / freeze_settlement.
-- Repricing runs as the function owner, so skip_stale_update never skips it.

-- ---------------------------------------------------------------------------
-- Settled months are locked
-- ---------------------------------------------------------------------------

create function public.month_settled(p_entity uuid, p_date date)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1
    from public.settlement s
    where s.entity_id = p_entity
      and s.month = public.month_start(p_date)
      and s.status = 'settled'
      and s.deleted_at is null
  );
$$;

create function public.guard_locked_month()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and (new.date <> old.date or new.entity_id <> old.entity_id) then
    raise exception 'An entry''s date can''t be changed. Delete it and add a new one.'
      using errcode = '23514';
  end if;
  if tg_op in ('UPDATE', 'DELETE') and public.month_settled(old.entity_id, old.date) then
    raise exception 'This month is settled. Unlock it to change its entries.'
      using errcode = '23514';
  end if;
  if tg_op = 'INSERT' and public.month_settled(new.entity_id, new.date) then
    raise exception 'This month is settled. Unlock it to change its entries.'
      using errcode = '23514';
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create trigger t40_guard_locked_month before insert or update or delete on public.entry
  for each row execute function public.guard_locked_month();

-- ---------------------------------------------------------------------------
-- Pricing per-unit entries from rate history
-- ---------------------------------------------------------------------------

-- Per-unit entries get rate_paise, rate_id and amount_paise from the rate in effect on
-- their date. A hand-set rate (rate_overridden) is kept and only the amount is worked out.
-- Other billing types keep the amount the app sent (jobs, renewals).
create function public.price_entry()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  e record;
  r public.entity_rate;
begin
  select x.billing, x.unit_scale into e from public.entity x where x.id = new.entity_id;
  if e.billing is distinct from 'per_unit' or new.qty < 0 then
    return new; -- a negative qty is left for the CHECK to refuse
  end if;

  if new.rate_overridden then
    new.rate_id := null;
    new.amount_paise := coalesce(
      public.amount_paise(coalesce(new.qty, 0), new.rate_paise, e.unit_scale), 0);
  else
    r := public.rate_on(new.entity_id, new.date);
    new.rate_id := r.id;
    new.rate_paise := r.rate_paise;
    new.amount_paise := coalesce(
      public.amount_paise(coalesce(new.qty, 0), r.rate_paise, e.unit_scale), 0);
  end if;
  return new;
end;
$$;

create trigger t50_price_entry before insert or update on public.entry
  for each row execute function public.price_entry();

-- Re-prices an entity's per-unit entries from p_from (to p_to when given) in open months,
-- skipping hand-set rates. The no-op update fires price_entry, so there is one pricing path.
create function public.reprice_entries(p_entity uuid, p_from date, p_to date default null)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  n int;
begin
  if (select e.billing from public.entity e where e.id = p_entity) is distinct from 'per_unit' then
    return 0;
  end if;
  update public.entry x
  set rate_overridden = x.rate_overridden
  where x.entity_id = p_entity
    and x.date >= p_from
    and (p_to is null or x.date <= p_to)
    and x.deleted_at is null
    and not x.rate_overridden
    and not public.month_settled(x.entity_id, x.date);
  get diagnostics n = row_count;
  return n;
end;
$$;

-- Any change to a rate version (insert, an upserted correction, a soft delete) reprices
-- from the earliest date it affects.
create function public.reprice_after_rate()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE'
     and new.rate_paise = old.rate_paise
     and new.effective_from = old.effective_from
     and new.deleted_at is not distinct from old.deleted_at then
    return null;
  end if;
  perform public.reprice_entries(
    new.entity_id,
    case when tg_op = 'UPDATE' then least(new.effective_from, old.effective_from)
         else new.effective_from end);
  return null;
end;
$$;

create trigger t50_reprice_after_rate after insert or update on public.entity_rate
  for each row execute function public.reprice_after_rate();

-- A monthly salary without proration changes only on the 1st.
create function public.guard_rate_start()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.deleted_at is null
     and extract(day from new.effective_from) <> 1
     and exists (
       select 1 from public.entity e
       where e.id = new.entity_id and e.billing = 'per_month' and not e.prorate
     ) then
    raise exception 'A monthly rate starts on the 1st unless proration is on.'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger t40_guard_rate_start before insert or update on public.entity_rate
  for each row execute function public.guard_rate_start();

-- ---------------------------------------------------------------------------
-- Settling
-- ---------------------------------------------------------------------------

-- open -> settled freezes month_bill into amount_due_paise and stamps who and when;
-- the client's values for those fields are ignored. Staying settled keeps the frozen
-- values. settled -> open (unlock) clears them; it does not reprice.
create function public.freeze_settlement()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.status = 'settled' then
    if tg_op = 'INSERT' or old.status <> 'settled' then
      new.amount_due_paise := public.month_bill(new.entity_id, new.month);
      new.settled_at := now();
      new.settled_by := coalesce(auth.uid(), new.updated_by);
    else
      new.amount_due_paise := old.amount_due_paise;
      new.settled_at := old.settled_at;
      new.settled_by := old.settled_by;
    end if;
  else
    new.amount_due_paise := null;
    new.settled_at := null;
    new.settled_by := null;
  end if;
  return new;
end;
$$;

create trigger t50_freeze_settlement before insert or update on public.settlement
  for each row execute function public.freeze_settlement();

-- Settles one entity's month: upserts its fixed-id settlement as settled, so a direct call
-- and an upserted "settled" row behave the same. Returns the settlement.
create function public.settle_month(p_entity uuid, p_month date)
returns public.settlement
language plpgsql
set search_path = ''
as $$
declare
  hh uuid;
  m  date := public.month_start(p_month);
  s  public.settlement;
begin
  select e.household_id into hh
  from public.entity e
  where e.id = p_entity and e.deleted_at is null;
  if hh is null then
    raise exception 'Entity not found' using errcode = 'P0002';
  end if;

  insert into public.settlement as t
    (id, household_id, entity_id, month, status, client_updated_at, created_by, updated_by)
  values
    (public.fixed_id_settlement(p_entity, m), hh, p_entity, m, 'settled', clock_timestamp(),
     auth.uid(), auth.uid())
  on conflict (id) do update
    set status = 'settled',
        deleted_at = null,
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond')
  returning * into s;
  return s;
end;
$$;

-- The "Recalculate" button: reprices an open month's entries and returns its bill.
create function public.recalculate_month(p_entity uuid, p_month date)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  hh uuid;
  m  date := public.month_start(p_month);
begin
  select e.household_id into hh from public.entity e where e.id = p_entity;
  if hh is null or not public.is_member(hh) then
    raise exception 'Entity not found' using errcode = 'P0002';
  end if;
  if public.month_settled(p_entity, m) then
    raise exception 'This month is settled. Unlock it before recalculating.'
      using errcode = '23514';
  end if;
  perform public.reprice_entries(p_entity, m, m + public.days_in_month(m) - 1);
  return public.month_bill(p_entity, m);
end;
$$;

-- ---------------------------------------------------------------------------
-- monthly_spend: what the household spent, each rupee once, as positive paise.
--   source 'bill':  per-unit, per-visit and per-month entities, one row per month from
--                   their first rate or entry to this month (or ends_on): the frozen
--                   amount if settled, else the live month_bill. Bills have no member;
--                   account is the entity's default account.
--   source = ledger kind: renewal, job_payment, expense, refund, adjustment rows, sign
--                   flipped (money out counts as spend, a refund reduces it).
-- bill_payment and transfer rows are left out: a bill payment pays a bill already counted.
-- ---------------------------------------------------------------------------

create view public.monthly_spend
with (security_invoker = true)
as
with billed as (
  select
    e.id, e.household_id, e.category_id, e.default_account_id, e.ends_on,
    least(
      (select min(r.effective_from) from public.entity_rate r
       where r.entity_id = e.id and r.deleted_at is null),
      (select min(x.date) from public.entry x
       where x.entity_id = e.id and x.deleted_at is null)
    ) as first_day
  from public.entity e
  where e.billing in ('per_unit', 'per_visit', 'per_month') and e.deleted_at is null
),
bills as (
  select
    b.household_id,
    gs::date as month,
    b.id as entity_id,
    b.category_id,
    b.default_account_id as account_id,
    null::uuid as member_id,
    'bill'::text as source,
    coalesce(s.amount_due_paise, public.month_bill(b.id, gs::date)) as spend_paise
  from billed b
  cross join lateral generate_series(
    public.month_start(b.first_day)::timestamp,
    public.month_start(least(b.ends_on, (now() at time zone 'Asia/Kolkata')::date))::timestamp,
    interval '1 month') as gs
  left join public.settlement s
    on s.entity_id = b.id and s.month = gs::date and s.status = 'settled' and s.deleted_at is null
  where b.first_day is not null
)
select household_id, month, entity_id, category_id, account_id, member_id, source, spend_paise
from bills
where spend_paise <> 0
union all
select
  l.household_id,
  public.month_start(l.date),
  l.entity_id,
  coalesce(l.category_id, e.category_id),
  l.account_id,
  l.member_id,
  l.kind,
  -l.amount_paise
from public.ledger l
left join public.entity e on e.id = l.entity_id
where l.kind in ('renewal', 'job_payment', 'expense', 'refund', 'adjustment');

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke all on table public.monthly_spend from anon, authenticated;
grant select on table public.monthly_spend to authenticated;

-- Trigger functions and the definer helper are not callable through the API.
revoke execute on function
  public.guard_locked_month(), public.price_entry(), public.reprice_after_rate(),
  public.guard_rate_start(), public.freeze_settlement(),
  public.reprice_entries(uuid, date, date)
from public, anon, authenticated;

revoke execute on function
  public.month_settled(uuid, date), public.settle_month(uuid, date),
  public.recalculate_month(uuid, date)
from public, anon;

grant execute on function
  public.month_settled(uuid, date), public.settle_month(uuid, date),
  public.recalculate_month(uuid, date)
to authenticated;
