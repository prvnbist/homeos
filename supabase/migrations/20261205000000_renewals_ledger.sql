-- Phase 06 T01 + T03: subscription renewals on the server, editing a renewal's amount, and
-- the ledger's correction rules (reversals and transfers).
--
-- Per-cycle proration itself lives in cycle_charge / month_bill_lines (Phase 02) and is
-- covered by the per_cycle cases in supabase/tests/fixtures/bills.json.

-- ---------------------------------------------------------------------------
-- create_renewals: one renewal entry + one renewal ledger row per subscription that renews
-- on p_day. Both have fixed ids, so a rerun (or a second cron firing) adds nothing.
--
-- Which subscriptions renew: the same rule month_bill uses to project renewals, so the
-- ledger always matches the bill. A day counts when the schedule version in effect hits it
-- and the day is not past ends_on; an entity that is not active and has no ends_on never
-- renews. (The setup form sets ends_on when pausing or cancelling, so a paused or cancelled
-- subscription stops renewing after its last day.)
--
-- Amount: cycle_charge, the charge the bill projects for that renewal (prorated when the
-- entity prorates). Account: the entity's default account; without one, the entry is still
-- recorded but no ledger row can be (ledger.account_id is required).
--
-- Member: pg_cron has no auth.uid(), so the member is passed explicitly: the owner of the
-- default account, or for a joint account (or none) the member who last updated the
-- subscription. set_audit / set_audit_ledger keep these because auth.uid() is null.
--
-- Settled months are skipped (guard_locked_month would refuse the entry and stop the run).
-- ---------------------------------------------------------------------------

create function public.create_renewals(
  p_day date default (now() at time zone 'Asia/Kolkata')::date
)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  e        record;
  line     public.bill_line;
  v_rate   public.entity_rate;
  v_entry  uuid;
  v_member uuid;
  n        int := 0;
begin
  for e in
    select x.id, x.household_id, x.category_id, x.default_account_id, x.updated_by,
           a.owner_member_id
    from public.entity x
    left join public.account a on a.id = x.default_account_id
    where x.type = 'subscription'
      and x.billing = 'per_cycle'
      and x.deleted_at is null
      and (case when x.ends_on is null then x.status = 'active' else x.ends_on >= p_day end)
    order by x.household_id, x.id
  loop
    continue when not public.is_scheduled(e.id, p_day);
    continue when public.month_settled(e.id, p_day);
    line := public.cycle_charge(e.id, p_day);
    continue when line.kind is null;

    v_member := coalesce(e.owner_member_id, e.updated_by);
    v_rate := public.rate_on(e.id, p_day);
    v_entry := null;

    insert into public.entry as t
      (id, household_id, entity_id, date, slot, status, rate_paise, rate_id, amount_paise,
       client_updated_at, created_by, updated_by)
    values
      (public.fixed_id_entry(e.id, p_day, 'renewal'), e.household_id, e.id, p_day, 'renewal',
       'renewed', line.rate_paise, v_rate.id, line.amount_paise, clock_timestamp(),
       v_member, v_member)
    on conflict do nothing
    returning t.id into v_entry;

    -- Already recorded (or recorded and then removed by a member): leave it alone.
    continue when v_entry is null;
    n := n + 1;

    if e.default_account_id is not null and line.amount_paise <> 0 then
      insert into public.ledger
        (id, household_id, date, kind, amount_paise, account_id, member_id, category_id,
         entity_id, entry_id, created_by)
      values
        (public.fixed_id_ledger_renewal(e.id, p_day), e.household_id, p_day, 'renewal',
         -line.amount_paise, e.default_account_id, v_member, e.category_id, e.id, v_entry,
         v_member)
      on conflict do nothing;
    end if;
  end loop;
  return n;
end;
$$;

-- Server-only: members never call it (pg_cron runs it as the owner).
revoke execute on function public.create_renewals(date) from public, anon, authenticated;

-- 00:10 IST = 18:40 UTC the evening before. cron.schedule replaces a job of the same name.
select cron.schedule('create-renewals', '40 18 * * *', $$select public.create_renewals()$$);

-- ---------------------------------------------------------------------------
-- Ledger corrections
--
-- A reversal undoes exactly one row: same kind, account and transfer group, the opposite
-- amount, and it can't itself be reversed. A row is reversed at most once.
-- A transfer is two rows sharing transfer_group_id, out of one account and into another,
-- netting to zero; its reversals must reverse both legs in the same write.
-- ---------------------------------------------------------------------------

alter table public.ledger
  add constraint ledger_transfer_group_check
    check ((kind = 'transfer') = (transfer_group_id is not null)),
  add constraint ledger_not_self_reversal check (reverses_id <> id);

create unique index ledger_reverses_id_key on public.ledger (reverses_id)
  where reverses_id is not null;
create index ledger_transfer_group_id_idx on public.ledger (transfer_group_id)
  where transfer_group_id is not null;
create index ledger_entry_id_idx on public.ledger (entry_id) where entry_id is not null;

create function public.guard_ledger_reversal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  o public.ledger;
begin
  if new.reverses_id is null then
    return new;
  end if;
  select * into o from public.ledger where id = new.reverses_id;
  if not found then
    return new; -- the foreign key refuses it
  end if;
  if o.reverses_id is not null then
    raise exception 'A reversal can''t be reversed. Add a new row instead.' using errcode = '23514';
  end if;
  if exists (select 1 from public.ledger l where l.reverses_id = o.id) then
    raise exception 'This row is already reversed.' using errcode = '23514';
  end if;
  if new.amount_paise <> -o.amount_paise
     or new.kind <> o.kind
     or new.account_id <> o.account_id
     or new.transfer_group_id is distinct from o.transfer_group_id then
    raise exception 'A reversal must undo its row exactly: same kind and account, opposite amount.'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger t40_guard_ledger_reversal before insert on public.ledger
  for each row execute function public.guard_ledger_reversal();

-- Checked at commit, so both legs (or both reversals) arrive in one write.
create function public.check_transfer_group()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  legs     int;
  accounts int;
  total    bigint;
begin
  select count(*) filter (where l.reverses_id is null),
         count(distinct l.account_id) filter (where l.reverses_id is null),
         coalesce(sum(l.amount_paise), 0)
    into legs, accounts, total
  from public.ledger l
  where l.transfer_group_id = new.transfer_group_id;

  if legs <> 2 or accounts <> 2 then
    raise exception 'A transfer is two rows: out of one account and into another.'
      using errcode = '23514';
  end if;
  if total <> 0 then
    raise exception 'A transfer''s rows must net to zero; reverse both together.'
      using errcode = '23514';
  end if;
  if exists (
    select 1 from public.ledger l
    where l.transfer_group_id = new.transfer_group_id and l.household_id <> new.household_id
  ) then
    raise exception 'Linked ledger belongs to another household' using errcode = '23514';
  end if;
  return null;
end;
$$;

create constraint trigger t60_check_transfer_group after insert on public.ledger
  deferrable initially deferred
  for each row when (new.transfer_group_id is not null)
  execute function public.check_transfer_group();

revoke execute on function public.guard_ledger_reversal(), public.check_transfer_group()
from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- edit_renewal: "the price changed this time". Sets a recorded renewal's amount and fixes
-- the ledger in one transaction: a reversal of the current renewal row plus a new row for
-- the new amount, both on the original's date, account and member. Runs as the caller, so
-- RLS, the locked-month guard and the ledger rules all apply.
-- ---------------------------------------------------------------------------

create function public.edit_renewal(p_entry uuid, p_amount_paise bigint)
returns public.entry
language plpgsql
set search_path = ''
as $$
declare
  x   public.entry;
  cur public.ledger;
  ent public.entity;
  v_member uuid;
begin
  if p_amount_paise is null or p_amount_paise < 0 then
    raise exception 'Enter an amount of zero or more.' using errcode = '22023';
  end if;

  select * into x from public.entry
  where id = p_entry and slot = 'renewal' and deleted_at is null
  for update;
  if not found then
    raise exception 'Renewal not found' using errcode = 'P0002';
  end if;
  select * into ent from public.entity where id = x.entity_id;

  -- The renewal's live ledger row: its latest row that hasn't been reversed.
  select l.* into cur
  from public.ledger l
  where l.entry_id = x.id and l.kind = 'renewal' and l.reverses_id is null
    and not exists (select 1 from public.ledger r where r.reverses_id = l.id)
  order by l.created_at desc
  limit 1;

  update public.entry
  set amount_paise = p_amount_paise,
      rate_paise = p_amount_paise,
      rate_id = null,
      rate_overridden = true,
      client_updated_at = greatest(clock_timestamp(), x.client_updated_at + interval '1 millisecond')
  where id = x.id
  returning * into x;

  if cur.id is not null then
    if -cur.amount_paise = p_amount_paise then
      return x;
    end if;
    insert into public.ledger
      (id, household_id, date, kind, amount_paise, account_id, member_id, category_id,
       entity_id, entry_id, note, reverses_id)
    values
      (gen_random_uuid(), cur.household_id, cur.date, 'renewal', -cur.amount_paise,
       cur.account_id, cur.member_id, cur.category_id, cur.entity_id, cur.entry_id,
       'Amount corrected', cur.id);
  end if;

  if p_amount_paise <> 0 and coalesce(cur.account_id, ent.default_account_id) is not null then
    v_member := coalesce(cur.member_id, auth.uid());
    insert into public.ledger
      (id, household_id, date, kind, amount_paise, account_id, member_id, category_id,
       entity_id, entry_id)
    values
      (gen_random_uuid(), x.household_id, x.date, 'renewal', -p_amount_paise,
       coalesce(cur.account_id, ent.default_account_id), v_member,
       coalesce(cur.category_id, ent.category_id), x.entity_id, x.id);
  end if;
  return x;
end;
$$;

revoke execute on function public.edit_renewal(uuid, bigint) from public, anon;
grant execute on function public.edit_renewal(uuid, bigint) to authenticated;
