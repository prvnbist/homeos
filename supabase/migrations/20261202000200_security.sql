-- Phase 01 T02: RLS, grants, audit columns, household and ledger guards.
-- Members see and change only their own household's rows. Hard deletes are refused;
-- soft delete is an update that sets deleted_at.

-- ---------------------------------------------------------------------------
-- is_member
-- ---------------------------------------------------------------------------

create function public.is_member(p_household_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.member m
    where m.id = auth.uid()
      and m.household_id = p_household_id
      and m.deleted_at is null
  );
$$;

revoke execute on function public.is_member(uuid) from public, anon;
grant execute on function public.is_member(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Grants. Supabase grants everything on public tables to anon and authenticated by
-- default, so start from nothing and add back only what the app needs.
-- ---------------------------------------------------------------------------

revoke all on table
  public.household, public.member, public.category, public.account, public.entity,
  public.entity_schedule, public.entity_rate, public.entry, public.settlement, public.ledger
from anon, authenticated;

grant select, insert, update on table
  public.category, public.account, public.entity, public.entity_schedule,
  public.entity_rate, public.entry, public.settlement
to authenticated;

grant select, insert on table public.ledger to authenticated;

grant select on table public.household to authenticated;
grant update (name) on table public.household to authenticated;

-- Private member columns (code_hash, failed_attempts, locked_until) are never granted,
-- so the app must name the columns it selects.
grant select (id, household_id, username, display_name, created_at, updated_at, deleted_at)
  on table public.member to authenticated;
grant update (display_name) on table public.member to authenticated;

-- ---------------------------------------------------------------------------
-- Row-level security. No delete policies anywhere.
-- ---------------------------------------------------------------------------

alter table public.household enable row level security;
alter table public.member enable row level security;
alter table public.category enable row level security;
alter table public.account enable row level security;
alter table public.entity enable row level security;
alter table public.entity_schedule enable row level security;
alter table public.entity_rate enable row level security;
alter table public.entry enable row level security;
alter table public.settlement enable row level security;
alter table public.ledger enable row level security;

create policy household_select on public.household
  for select to authenticated using (public.is_member(id));
create policy household_update on public.household
  for update to authenticated using (public.is_member(id)) with check (public.is_member(id));

create policy member_select on public.member
  for select to authenticated using (public.is_member(household_id));
-- A member edits only their own display name.
create policy member_update on public.member
  for update to authenticated
  using (id = auth.uid() and public.is_member(household_id))
  with check (id = auth.uid() and public.is_member(household_id));

do $$
declare
  t text;
begin
  foreach t in array array[
    'category', 'account', 'entity', 'entity_schedule', 'entity_rate', 'entry', 'settlement'
  ] loop
    execute format(
      'create policy %1$s_select on public.%1$I for select to authenticated
         using (public.is_member(household_id))', t);
    execute format(
      'create policy %1$s_insert on public.%1$I for insert to authenticated
         with check (public.is_member(household_id))', t);
    execute format(
      'create policy %1$s_update on public.%1$I for update to authenticated
         using (public.is_member(household_id)) with check (public.is_member(household_id))', t);
  end loop;
end;
$$;

create policy ledger_select on public.ledger
  for select to authenticated using (public.is_member(household_id));
create policy ledger_insert on public.ledger
  for insert to authenticated with check (public.is_member(household_id));

-- ---------------------------------------------------------------------------
-- Audit triggers.
-- Trigger names carry a number so they fire in a fixed order (Postgres fires BEFORE
-- triggers alphabetically): t10 skip_stale_update (upsert rules), t20 audit,
-- t30 same_household (checks the final created_by/updated_by), t40 guards.
-- Phase 02 triggers slot in after these.
-- ---------------------------------------------------------------------------

-- Tables with the full audit set. created_* come from the server, never the client:
-- auth.uid() wins; server jobs (no auth.uid()) pass the member explicitly.
create function public.set_audit()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := now();
    new.created_by := coalesce(auth.uid(), new.created_by);
    new.updated_by := coalesce(auth.uid(), new.updated_by, new.created_by);
  else
    new.created_at := old.created_at;
    new.created_by := old.created_by;
    new.updated_by := coalesce(auth.uid(), new.updated_by);
    new.client_updated_at := greatest(old.client_updated_at, new.client_updated_at);
  end if;
  new.updated_at := now();
  return new;
end;
$$;

-- household and member: timestamps only.
create function public.set_audit_timestamps()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.created_at := now();
  else
    new.created_at := old.created_at;
  end if;
  new.updated_at := now();
  return new;
end;
$$;

-- ledger: rows never change, so only the insert side.
create function public.set_audit_ledger()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.created_at := now();
  new.created_by := coalesce(auth.uid(), new.created_by);
  return new;
end;
$$;

create trigger t20_set_audit before insert or update on public.household
  for each row execute function public.set_audit_timestamps();
create trigger t20_set_audit before insert or update on public.member
  for each row execute function public.set_audit_timestamps();
create trigger t20_set_audit before insert on public.ledger
  for each row execute function public.set_audit_ledger();

do $$
declare
  t text;
begin
  foreach t in array array[
    'category', 'account', 'entity', 'entity_schedule', 'entity_rate', 'entry', 'settlement'
  ] loop
    execute format(
      'create trigger t20_set_audit before insert or update on public.%I
         for each row execute function public.set_audit()', t);
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- same_household: every linked row belongs to the row's own household.
-- Trigger arguments are 'column:table' pairs. Security definer so the lookup sees the
-- linked row even when RLS would hide it (a hidden row is exactly the case to refuse).
-- ---------------------------------------------------------------------------

create function public.same_household()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  pair     text;
  col      text;
  ref_tab  text;
  ref_id   uuid;
  ref_home uuid;
  row_json jsonb := to_jsonb(new);
begin
  foreach pair in array tg_argv loop
    col := split_part(pair, ':', 1);
    ref_tab := split_part(pair, ':', 2);
    ref_id := (row_json ->> col)::uuid;
    continue when ref_id is null;

    execute format('select household_id from public.%I where id = $1', ref_tab)
      into ref_home
      using ref_id;

    if ref_home is distinct from new.household_id then
      raise exception 'Linked % belongs to another household', ref_tab
        using errcode = '23514', detail = format('%s.%s', tg_table_name, col);
    end if;
  end loop;
  return new;
end;
$$;

create trigger t30_same_household before insert or update on public.category
  for each row execute function public.same_household(
    'created_by:member', 'updated_by:member');
create trigger t30_same_household before insert or update on public.account
  for each row execute function public.same_household(
    'owner_member_id:member', 'created_by:member', 'updated_by:member');
create trigger t30_same_household before insert or update on public.entity
  for each row execute function public.same_household(
    'category_id:category', 'default_account_id:account',
    'created_by:member', 'updated_by:member');
create trigger t30_same_household before insert or update on public.entity_schedule
  for each row execute function public.same_household(
    'entity_id:entity', 'created_by:member', 'updated_by:member');
create trigger t30_same_household before insert or update on public.entity_rate
  for each row execute function public.same_household(
    'entity_id:entity', 'created_by:member', 'updated_by:member');
create trigger t30_same_household before insert or update on public.entry
  for each row execute function public.same_household(
    'entity_id:entity', 'rate_id:entity_rate', 'created_by:member', 'updated_by:member');
create trigger t30_same_household before insert or update on public.settlement
  for each row execute function public.same_household(
    'entity_id:entity', 'settled_by:member', 'created_by:member', 'updated_by:member');
create trigger t30_same_household before insert on public.ledger
  for each row execute function public.same_household(
    'account_id:account', 'member_id:member', 'category_id:category', 'entity_id:entity',
    'settlement_id:settlement', 'entry_id:entry', 'reverses_id:ledger', 'created_by:member');

-- ---------------------------------------------------------------------------
-- Ledger is append-only; accounts with history can only be archived.
-- ---------------------------------------------------------------------------

create function public.ledger_append_only()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'Ledger rows can''t be changed or deleted. Add a reversing row instead.'
    using errcode = '42501';
end;
$$;

create trigger t10_ledger_append_only before update or delete on public.ledger
  for each row execute function public.ledger_append_only();

create function public.guard_account_delete()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.deleted_at is null and new.deleted_at is not null
     and exists (select 1 from public.ledger l where l.account_id = new.id) then
    raise exception 'This account has payments, so it can''t be deleted. Archive it instead.'
      using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger t40_guard_account_delete before update on public.account
  for each row execute function public.guard_account_delete();

-- Trigger functions are not meant to be called through the API.
revoke execute on function
  public.set_audit(), public.set_audit_timestamps(), public.set_audit_ledger(),
  public.same_household(), public.ledger_append_only(), public.guard_account_delete()
from public, anon, authenticated;
