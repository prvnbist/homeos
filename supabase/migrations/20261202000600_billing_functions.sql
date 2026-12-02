-- Phase 02 T03: money logic in SQL. The same rules as ios/Packages/HomeOSCore, and both
-- are tested against the shared fixtures in supabase/tests/fixtures (shared/fixtures).
-- When billing behaviour changes: fixtures first, then this file and the Swift package.
--
-- Contents: fixed ids (UUID v5), amount_paise / prorate_paise, the rrule subset,
-- rate and schedule history lookups, cycle_charge, month_bill_lines and month_bill.

-- ---------------------------------------------------------------------------
-- Dates
-- ---------------------------------------------------------------------------

create function public.month_start(p_date date)
returns date
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select make_date(extract(year from p_date)::int, extract(month from p_date)::int, 1);
$$;

create function public.days_in_month(p_date date)
returns int
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select ((public.month_start(p_date) + interval '1 month')::date - public.month_start(p_date));
$$;

-- ---------------------------------------------------------------------------
-- Fixed ids: UUID v5 of a name under one namespace, shared with FixedID.swift.
-- Never change the namespace: every fixed id depends on it.
-- ---------------------------------------------------------------------------

create function public.fixed_id_namespace()
returns uuid
language sql
immutable parallel safe
set search_path = ''
as $$
  select '83328a8d-4e27-4715-927e-9ddf48ef1caf'::uuid;
$$;

create function public.fixed_id(p_name text)
returns uuid
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select extensions.uuid_generate_v5(public.fixed_id_namespace(), p_name);
$$;

-- entry|<entity>|<yyyy-mm-dd>|<slot>  (slot 'day' or 'renewal')
create function public.fixed_id_entry(p_entity uuid, p_date date, p_slot text)
returns uuid
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select public.fixed_id(format('entry|%s|%s|%s', p_entity, to_char(p_date, 'YYYY-MM-DD'), p_slot));
$$;

-- settlement|<entity>|<yyyy-mm-01>
create function public.fixed_id_settlement(p_entity uuid, p_month date)
returns uuid
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select public.fixed_id(
    format('settlement|%s|%s', p_entity, to_char(public.month_start(p_month), 'YYYY-MM-DD')));
$$;

-- rate|<entity>|<effective_from>
create function public.fixed_id_rate(p_entity uuid, p_effective_from date)
returns uuid
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select public.fixed_id(format('rate|%s|%s', p_entity, to_char(p_effective_from, 'YYYY-MM-DD')));
$$;

-- schedule|<entity>|<effective_from>
create function public.fixed_id_schedule(p_entity uuid, p_effective_from date)
returns uuid
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select public.fixed_id(format('schedule|%s|%s', p_entity, to_char(p_effective_from, 'YYYY-MM-DD')));
$$;

-- ledger|renewal|<entity>|<yyyy-mm-dd>
create function public.fixed_id_ledger_renewal(p_entity uuid, p_date date)
returns uuid
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select public.fixed_id(format('ledger|renewal|%s|%s', p_entity, to_char(p_date, 'YYYY-MM-DD')));
$$;

-- ---------------------------------------------------------------------------
-- Money: qty x rate / scale, rounded once, half up, in integer maths.
-- ---------------------------------------------------------------------------

create function public.amount_paise(p_qty bigint, p_rate_paise bigint, p_unit_scale bigint)
returns bigint
language plpgsql
immutable strict parallel safe
set search_path = ''
as $$
begin
  if p_qty < 0 or p_rate_paise < 0 or p_unit_scale <= 0 then
    raise exception 'Money inputs must be non-negative' using errcode = '22023';
  end if;
  return (2 * p_qty * p_rate_paise + p_unit_scale) / (2 * p_unit_scale);
end;
$$;

-- rate x days / days in the cycle, same rounding.
create function public.prorate_paise(p_rate_paise bigint, p_days int, p_cycle_days int)
returns bigint
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select public.amount_paise(p_days, p_rate_paise, p_cycle_days);
$$;

-- ---------------------------------------------------------------------------
-- RRULE subset (see RRule.swift). Two lines joined by a bare newline:
--   DTSTART:yyyymmdd
--   RRULE:FREQ=DAILY|WEEKLY|MONTHLY|YEARLY[;INTERVAL=1-99][;BYDAY=MO,..][;BYMONTHDAY=1,-1,..]
-- DTSTART is the anchor; a schedule version's effective_from never moves it.
-- BYDAY for DAILY/WEEKLY only, BYMONTHDAY for MONTHLY only. Weeks start on Monday.
-- A month day past the end of a month falls on its last day.
-- ---------------------------------------------------------------------------

create type public.rrule_parts as (
  dtstart    date,
  freq       text,
  interval_n int,
  byday      int[], -- ISO weekdays, 1 = Monday
  bymonthday int[]
);

create function public.rrule_parse(p_rrule text)
returns public.rrule_parts
language plpgsql
immutable parallel safe
set search_path = ''
as $$
declare
  weekdays constant text[] := array['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
  lines      text[];
  part       text;
  item       text;
  k          text;
  v          text;
  seen       text[] := '{}';
  v_freq     text;
  v_interval text;
  v_byday    text;
  v_monthday text;
  r          public.rrule_parts;
begin
  if p_rrule is null then
    raise exception 'A schedule needs an rrule' using errcode = '22023';
  end if;

  lines := string_to_array(p_rrule, E'\n');
  if coalesce(cardinality(lines), 0) <> 2 then
    raise exception 'Expected a DTSTART line and an RRULE line' using errcode = '22023';
  end if;
  if lines[1] !~ '^DTSTART:[0-9]{8}$' then
    raise exception 'DTSTART must be a date written yyyymmdd' using errcode = '22023';
  end if;
  begin
    r.dtstart := make_date(substr(lines[1], 9, 4)::int, substr(lines[1], 13, 2)::int,
                           substr(lines[1], 15, 2)::int);
  exception when others then
    raise exception 'DTSTART must be a real date' using errcode = '22023';
  end;
  if left(lines[2], 6) <> 'RRULE:' then
    raise exception 'The second line must start with RRULE:' using errcode = '22023';
  end if;

  foreach part in array string_to_array(substr(lines[2], 7), ';') loop
    if position('=' in part) = 0 then
      raise exception 'Each rule part is KEY=VALUE' using errcode = '22023';
    end if;
    k := split_part(part, '=', 1);
    v := substr(part, length(k) + 2);
    if k not in ('FREQ', 'INTERVAL', 'BYDAY', 'BYMONTHDAY') then
      raise exception '% is not supported', k using errcode = '22023';
    end if;
    if k = any(seen) then
      raise exception '% appears twice', k using errcode = '22023';
    end if;
    seen := seen || k;
    case k
      when 'FREQ' then v_freq := v;
      when 'INTERVAL' then v_interval := v;
      when 'BYDAY' then v_byday := v;
      else v_monthday := v;
    end case;
  end loop;

  if v_freq is null then
    raise exception 'FREQ is required' using errcode = '22023';
  end if;
  if v_freq not in ('DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY') then
    raise exception 'FREQ=% is not supported', v_freq using errcode = '22023';
  end if;
  r.freq := v_freq;

  r.interval_n := 1;
  if v_interval is not null then
    if v_interval !~ '^[0-9]{1,2}$' then
      raise exception 'INTERVAL must be 1 to 99' using errcode = '22023';
    end if;
    r.interval_n := v_interval::int;
    if r.interval_n < 1 then
      raise exception 'INTERVAL must be 1 to 99' using errcode = '22023';
    end if;
  end if;

  r.byday := '{}';
  if v_byday is not null then
    if v_freq not in ('DAILY', 'WEEKLY') then
      raise exception 'BYDAY is only supported with DAILY or WEEKLY' using errcode = '22023';
    end if;
    if v_byday = '' then
      raise exception 'BYDAY needs at least one weekday' using errcode = '22023';
    end if;
    foreach item in array string_to_array(v_byday, ',') loop
      if not item = any(weekdays) then
        raise exception 'Unknown weekday %', item using errcode = '22023';
      end if;
      r.byday := r.byday || array_position(weekdays, item);
    end loop;
  end if;

  r.bymonthday := '{}';
  if v_monthday is not null then
    if v_freq <> 'MONTHLY' then
      raise exception 'BYMONTHDAY is only supported with MONTHLY' using errcode = '22023';
    end if;
    if v_monthday = '' then
      raise exception 'BYMONTHDAY needs at least one day' using errcode = '22023';
    end if;
    foreach item in array string_to_array(v_monthday, ',') loop
      if item !~ '^-?[0-9]{1,2}$' then
        raise exception 'BYMONTHDAY values are 1 to 31 or -31 to -1' using errcode = '22023';
      end if;
      if item::int = 0 or item::int not between -31 and 31 then
        raise exception 'BYMONTHDAY values are 1 to 31 or -31 to -1' using errcode = '22023';
      end if;
      r.bymonthday := r.bymonthday || item::int;
    end loop;
  end if;

  return r;
end;
$$;

create function public.rrule_valid(p_rrule text)
returns boolean
language plpgsql
immutable parallel safe
set search_path = ''
as $$
begin
  perform public.rrule_parse(p_rrule);
  return true;
exception when others then
  return false;
end;
$$;

create function public.rrule_occurs(p_rule public.rrule_parts, p_date date)
returns boolean
language plpgsql
immutable strict parallel safe
set search_path = ''
as $$
declare
  s      date := p_rule.dtstart;
  d_dow  int := extract(isodow from p_date)::int;
  s_dow  int := extract(isodow from s)::int;
  months int;
  len    int;
begin
  if p_date < s then
    return false;
  end if;

  case p_rule.freq
    when 'DAILY' then
      return (p_date - s) % p_rule.interval_n = 0
        and (cardinality(p_rule.byday) = 0 or d_dow = any(p_rule.byday));

    when 'WEEKLY' then
      return d_dow = any(case when cardinality(p_rule.byday) = 0 then array[s_dow] else p_rule.byday end)
        and (((p_date - (d_dow - 1)) - (s - (s_dow - 1))) / 7) % p_rule.interval_n = 0;

    when 'MONTHLY' then
      months := (extract(year from p_date)::int * 12 + extract(month from p_date)::int)
              - (extract(year from s)::int * 12 + extract(month from s)::int);
      if months % p_rule.interval_n <> 0 then
        return false;
      end if;
      len := public.days_in_month(p_date);
      return exists (
        select 1
        from unnest(case when cardinality(p_rule.bymonthday) = 0
                         then array[extract(day from s)::int] else p_rule.bymonthday end) as wanted(day)
        where case when wanted.day > 0 then least(wanted.day, len)
                   else greatest(len + 1 + wanted.day, 1) end = extract(day from p_date)::int
      );

    else -- YEARLY
      return (extract(year from p_date)::int - extract(year from s)::int) % p_rule.interval_n = 0
        and extract(month from p_date) = extract(month from s)
        and extract(day from p_date)::int = least(
          extract(day from s)::int,
          public.days_in_month(make_date(extract(year from p_date)::int, extract(month from s)::int, 1)));
  end case;
end;
$$;

create function public.rrule_occurs(p_rrule text, p_date date)
returns boolean
language sql
immutable strict parallel safe
set search_path = ''
as $$
  select public.rrule_occurs(public.rrule_parse(p_rrule), p_date);
$$;

-- Occurrences in p_month's calendar month.
create function public.rrule_dates(p_rrule text, p_month date)
returns setof date
language plpgsql
immutable strict parallel safe
set search_path = ''
as $$
declare
  r public.rrule_parts := public.rrule_parse(p_rrule);
  m date := public.month_start(p_month);
begin
  for i in 0 .. public.days_in_month(m) - 1 loop
    if public.rrule_occurs(r, m + i) then
      return next m + i;
    end if;
  end loop;
end;
$$;

-- The first occurrence after p_after: the end of a cycle that starts on p_after.
create function public.rrule_next(p_rule public.rrule_parts, p_after date)
returns date
language plpgsql
immutable strict parallel safe
set search_path = ''
as $$
begin
  -- The longest gap is under a year per interval step.
  for i in 1 .. 400 * p_rule.interval_n loop
    if public.rrule_occurs(p_rule, p_after + i) then
      return p_after + i;
    end if;
  end loop;
  return null;
end;
$$;

alter table public.entity_schedule
  add constraint entity_schedule_rrule_check check (public.rrule_valid(rrule));

-- ---------------------------------------------------------------------------
-- Version history lookups. Deleted versions are ignored.
-- ---------------------------------------------------------------------------

create function public.rate_on(p_entity uuid, p_date date)
returns public.entity_rate
language sql
stable
set search_path = ''
as $$
  select r.*
  from public.entity_rate r
  where r.entity_id = p_entity and r.deleted_at is null and r.effective_from <= p_date
  order by r.effective_from desc
  limit 1;
$$;

create function public.schedule_on(p_entity uuid, p_date date)
returns public.entity_schedule
language sql
stable
set search_path = ''
as $$
  select s.*
  from public.entity_schedule s
  where s.entity_id = p_entity and s.deleted_at is null and s.effective_from <= p_date
  order by s.effective_from desc
  limit 1;
$$;

-- Whether the schedule version in effect on p_date expects the entity that day.
create function public.is_scheduled(p_entity uuid, p_date date)
returns boolean
language sql
stable
set search_path = ''
as $$
  select coalesce(public.rrule_occurs((public.schedule_on(p_entity, p_date)).rrule, p_date), false);
$$;

-- Runs of days in p_from..p_through under one rate version; days before the first rate
-- are left out.
create function public.rate_segments(p_entity uuid, p_from date, p_through date)
returns table (seg_rate_id uuid, seg_rate_paise bigint, seg_from date, seg_to date, seg_days int)
language plpgsql
stable
set search_path = ''
as $$
declare
  d date := p_from;
  r public.entity_rate;
begin
  while d <= p_through loop
    r := public.rate_on(p_entity, d);
    if r.id is not null then
      if seg_rate_id = r.id and seg_to + 1 = d then
        seg_to := d;
      else
        if seg_rate_id is not null then
          seg_days := seg_to - seg_from + 1;
          return next;
        end if;
        seg_rate_id := r.id;
        seg_rate_paise := r.rate_paise;
        seg_from := d;
        seg_to := d;
      end if;
    end if;
    d := d + 1;
  end loop;
  if seg_rate_id is not null then
    seg_days := seg_to - seg_from + 1;
    return next;
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- Bills
-- ---------------------------------------------------------------------------

-- One line of "how it was worked out" (BillLine in Swift).
--   entries: per-unit entries at one rate; quantity = total in smallest units
--   visits:  per-visit visits at one rate; quantity = visits
--   month:   a whole month's salary; quantity = cycle_days = days in the month
--   days:    part of a prorated month; quantity = days, cycle_days = days in the month
--   renewal: a recorded or projected renewal; quantity = active days when prorated
--   job:     a one-off job
create type public.bill_line as (
  kind         text,
  from_date    date,
  to_date      date,
  quantity     bigint,
  rate_paise   bigint,
  cycle_days   int,
  amount_paise bigint
);

-- The charge for the cycle that starts on renewal date p_start. Without proration: the
-- rate on p_start. With proration: the cycle (to the day before the next renewal) split by
-- rate version and cut at ends_on; each part rate x days / cycle days. Null without a rate.
create function public.cycle_charge(p_entity uuid, p_start date)
returns public.bill_line
language plpgsql
stable
set search_path = ''
as $$
declare
  e           record;
  s           public.entity_schedule;
  r           public.entity_rate;
  seg         record;
  nxt         date;
  cycle_end   date;
  cycle_days  int;
  last_active date;
  amount      bigint := 0;
  active      int := 0;
  first_rate  bigint;
begin
  select x.prorate, x.ends_on into e from public.entity x where x.id = p_entity;
  s := public.schedule_on(p_entity, p_start);
  if s.id is not null then
    nxt := public.rrule_next(public.rrule_parse(s.rrule), p_start);
  end if;
  cycle_end := coalesce(nxt - 1, p_start);

  if not coalesce(e.prorate, false) or nxt is null then
    r := public.rate_on(p_entity, p_start);
    if r.id is null then
      return null;
    end if;
    return row('renewal', p_start, cycle_end, null, r.rate_paise, null, r.rate_paise)::public.bill_line;
  end if;

  cycle_days := nxt - p_start;
  last_active := least(cycle_end, coalesce(e.ends_on, cycle_end));
  for seg in select * from public.rate_segments(p_entity, p_start, last_active) loop
    first_rate := coalesce(first_rate, seg.seg_rate_paise);
    amount := amount + public.prorate_paise(seg.seg_rate_paise, seg.seg_days, cycle_days);
    active := active + seg.seg_days;
  end loop;
  if first_rate is null then
    return null;
  end if;
  return row('renewal', p_start, cycle_end, active, first_rate, cycle_days, amount)::public.bill_line;
end;
$$;

-- The month's bill as lines. Rules per billing type: see BillCalculator.swift and
-- supabase/tests/fixtures/bills.json.
create function public.month_bill_lines(p_entity uuid, p_month date)
returns setof public.bill_line
language plpgsql
stable
set search_path = ''
as $$
declare
  e       public.entity;
  m       date := public.month_start(p_month);
  len     int := public.days_in_month(p_month);
  m_end   date;
  d       date;
  r       public.entity_rate;
  cur     uuid;
  st      text;
  visited boolean;
  line    public.bill_line;
  rec     record;
begin
  select * into e from public.entity where id = p_entity;
  if not found then
    return;
  end if;
  m_end := m + len - 1;

  if e.billing = 'per_unit' then
    -- Sum of the entries' stored amounts, one line per rate used.
    return query
      select 'entries'::text, min(x.date), max(x.date), sum(coalesce(x.qty, 0))::bigint,
             x.rate_paise, null::int, sum(x.amount_paise)::bigint
      from public.entry x
      where x.entity_id = p_entity and x.deleted_at is null and x.date between m and m_end
      group by x.rate_paise
      order by min(x.date);

  elsif e.billing = 'per_job' then
    return query
      select 'job'::text, x.date, x.date, null::bigint, null::bigint, null::int, x.amount_paise
      from public.entry x
      where x.entity_id = p_entity and x.deleted_at is null and x.status = 'job'
        and x.date between m and m_end
      order by x.date, x.created_at;

  elsif e.billing = 'per_visit' then
    -- A scheduled day is a visit unless absent/skipped; an unscheduled day is one only
    -- with an extra visit (or done). Days after ends_on or before the first rate don't count.
    for i in 0 .. len - 1 loop
      d := m + i;
      exit when e.ends_on is not null and d > e.ends_on;
      r := public.rate_on(p_entity, d);
      continue when r.id is null;
      select x.status into st
      from public.entry x
      where x.entity_id = p_entity and x.date = d and x.slot = 'day' and x.deleted_at is null;
      if public.is_scheduled(p_entity, d) then
        visited := st is null or st not in ('absent', 'skipped');
      else
        visited := coalesce(st in ('extra_visit', 'done'), false);
      end if;
      continue when not visited;

      if line.kind is not null and cur = r.id then
        line.to_date := d;
        line.quantity := line.quantity + 1;
        line.amount_paise := line.amount_paise + r.rate_paise;
      else
        if line.kind is not null then
          return next line;
        end if;
        line := row('visits', d, d, 1, r.rate_paise, null, r.rate_paise)::public.bill_line;
        cur := r.id;
      end if;
    end loop;
    if line.kind is not null then
      return next line;
    end if;

  elsif e.billing = 'per_month' then
    if not e.prorate then
      -- The rate on the 1st, for any month that has started and not ended before the 1st.
      r := public.rate_on(p_entity, m);
      if r.id is not null and (e.ends_on is null or e.ends_on >= m) then
        return next row('month', m, m_end, len, r.rate_paise, len, r.rate_paise)::public.bill_line;
      end if;
    else
      for rec in
        select * from public.rate_segments(p_entity, m, least(m_end, coalesce(e.ends_on, m_end)))
      loop
        return next row('days', rec.seg_from, rec.seg_to, rec.seg_days, rec.seg_rate_paise, len,
                         public.prorate_paise(rec.seg_rate_paise, rec.seg_days, len))::public.bill_line;
      end loop;
    end if;

  else -- per_cycle
    -- A recorded renewal counts as recorded; otherwise a scheduled renewal up to ends_on
    -- is projected.
    for i in 0 .. len - 1 loop
      d := m + i;
      select x.rate_paise, x.amount_paise into rec
      from public.entry x
      where x.entity_id = p_entity and x.date = d and x.slot = 'renewal' and x.deleted_at is null;
      if found then
        return next row('renewal', d, d, null, rec.rate_paise, null, rec.amount_paise)::public.bill_line;
        continue;
      end if;
      continue when e.ends_on is not null and d > e.ends_on;
      continue when not public.is_scheduled(p_entity, d);
      line := public.cycle_charge(p_entity, d);
      if line.kind is not null then
        return next line;
      end if;
    end loop;
  end if;
end;
$$;

create function public.month_bill(p_entity uuid, p_month date)
returns bigint
language sql
stable
set search_path = ''
as $$
  select coalesce(sum(l.amount_paise), 0)::bigint from public.month_bill_lines(p_entity, p_month) l;
$$;

-- ---------------------------------------------------------------------------
-- Grants: callable by members (RLS still limits what the lookups see), not by anon.
-- ---------------------------------------------------------------------------

revoke execute on function
  public.month_start(date), public.days_in_month(date),
  public.fixed_id_namespace(), public.fixed_id(text), public.fixed_id_entry(uuid, date, text),
  public.fixed_id_settlement(uuid, date), public.fixed_id_rate(uuid, date),
  public.fixed_id_schedule(uuid, date), public.fixed_id_ledger_renewal(uuid, date),
  public.amount_paise(bigint, bigint, bigint), public.prorate_paise(bigint, int, int),
  public.rrule_parse(text), public.rrule_valid(text), public.rrule_occurs(public.rrule_parts, date),
  public.rrule_occurs(text, date), public.rrule_dates(text, date),
  public.rrule_next(public.rrule_parts, date),
  public.rate_on(uuid, date), public.schedule_on(uuid, date), public.is_scheduled(uuid, date),
  public.rate_segments(uuid, date, date), public.cycle_charge(uuid, date),
  public.month_bill_lines(uuid, date), public.month_bill(uuid, date)
from public, anon;

grant execute on function
  public.month_start(date), public.days_in_month(date),
  public.fixed_id_namespace(), public.fixed_id(text), public.fixed_id_entry(uuid, date, text),
  public.fixed_id_settlement(uuid, date), public.fixed_id_rate(uuid, date),
  public.fixed_id_schedule(uuid, date), public.fixed_id_ledger_renewal(uuid, date),
  public.amount_paise(bigint, bigint, bigint), public.prorate_paise(bigint, int, int),
  public.rrule_parse(text), public.rrule_valid(text), public.rrule_occurs(public.rrule_parts, date),
  public.rrule_occurs(text, date), public.rrule_dates(text, date),
  public.rrule_next(public.rrule_parts, date),
  public.rate_on(uuid, date), public.schedule_on(uuid, date), public.is_scheduled(uuid, date),
  public.rate_segments(uuid, date, date), public.cycle_charge(uuid, date),
  public.month_bill_lines(uuid, date), public.month_bill(uuid, date)
to authenticated;
